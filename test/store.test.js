import {notify} from '../notify.js'
import {authorize} from '../staff.js'
import test from 'node:test'
import assert from 'node:assert/strict'
import {api} from '../server.js'
import {memory} from '../storage.js'
import {seed} from '../demo.js'
import {allocate,catalogue,saveItem} from '../catalog.js'

test('COD from shelf to cash desk',async t=>{
 const tx=memory()
 await seed(tx)
 const server=api(tx)
 await new Promise(r=>server.listen(0,'127.0.0.1',r))
 t.after(()=>server.close())
 async function call(path,token,body,expected=200){
  const response=await fetch('http://127.0.0.1:'+server.address().port+'/api/'+path,{method:body?'POST':'GET',headers:{'Content-Type':'application/json',authorization:'Bearer '+token},body:body?JSON.stringify(body):undefined})
  const data=await response.json()
  assert.equal(response.status,expected,path+JSON.stringify(data))
  return data
 }
 const [admin,driver,buyer]=await Promise.all([1,2,3].map(async n=>(await call('auth/login',null,{phone:'900000000'+n,password:'cosmos-demo'})).token))
 const grant={name:'Shop',email:'shop@example.org',phone:'9111111111',role:'owner'}
 const claims={email:grant.email,email_verified:true,sub:'subject'}
 await assert.rejects(authorize(tx,claims))
 await call('access',admin,grant)
 await assert.rejects(authorize(tx,{...claims,email_verified:false}))
 const {token:owner}=await authorize(tx,claims)
 await assert.rejects(authorize(tx,{...claims,sub:'other'}))
 await call('access',owner,grant,403)
 await call('access',driver,null,403)
 await call('access',owner,null,403)
 await call('drivers',owner)
 await call('stock',driver,null,403)
 await call('stock',owner)
 const photo={brand:'Test',name:'Blush',category:'Face',variant:'Rose',barcode:'8901234567890',image:'https://example.org/rose.jpg'}
 await call('photos/import',owner,{rows:[photo]})
 await call('photos/match',buyer,photo,403)
 assert.equal((await call('photos/match',owner,{barcode:photo.barcode})).image,photo.image)
 assert.equal(await call('photos/match',owner,{...photo,barcode:'',variant:'Coral'}),null)
 await call('stock',owner,{rows:[{...photo,sku:'ZZZ',stock:2,batch:'A',expiry:'2035-12-01',price:100,image:''}]})
 assert.equal((await call('products?barcode='+photo.barcode))[0].image,photo.image)
 await call('stock',buyer,null,403)
 const [p]=await call('products')
 const token='device-registration-token-for-test'
 await call('devices',buyer,{token})
 const basket={items:[{sku:p._id,price:p.price,qty:2}],key:'order-a',fee:2500,address:{name:'Anu',phone:'9000000003',street:'Market Road',pin:'577002'}}
 const uncounted={sku:'CAT-TEST',name:'Cream',brand:'X',variant:'Small',category:'Face',price:50000}
 const upload=()=>call('stock',owner,{autoPhotos:true,rows:[uncounted]})
 const status=async()=> (await call('products?q=CAT-TEST'))[0].stock
 const availability={sku:'CAT-TEST',soldOut:true}
 const cart={...basket,key:'manual-order',items:[{sku:'CAT-TEST',price:50000,qty:1}]}
 await upload()
 assert.equal(await status(),1)
 await call('stock/availability',buyer,availability,403)
 await call('stock/availability',owner,availability)
 await upload()
 assert.equal(await status(),0)
 await call('orders',buyer,cart,409)
 await call('stock/availability',owner,{...availability,soldOut:false})
 const manual=await call('orders',buyer,cart)
 assert.equal(await status(),1)
 await call('orders/'+manual._id,buyer,{status:'Cancelled'})
 assert.equal(await status(),1)
 const [a,b]=await Promise.all([1,2].map(()=>call('orders',buyer,basket)))
 assert.equal(a._id,b._id)
 const sent=[]
 await notify(tx,a,async(device,status)=>sent.push([device,status]))
 assert.deepEqual(sent,[[token,'Placed']])
 assert.equal(a.total,2500+p.price*2)
 const stock=async()=> (await call('products'))[0].stock
 assert.equal(await stock(),18)
 await call('offline',admin,{sku:p._id,qty:19},409)
 const driverGrant={...grant,email:'rider@example.org',role:'driver',phone:'9222222222'}
 await call('access',admin,driverGrant)
 const {token:rider}=await authorize(tx,{...claims,email:driverGrant.email,sub:'driver-subject'})
 const path='orders/'+a._id
 const step=(status,role,extra={},code=200)=>call(path,role,{status,...extra},code)
 assert.deepEqual((await call('orders?delivery=active',buyer)).map(o=>o._id),[a._id])
 assert.deepEqual(await call('orders?delivery=active',driver),[])
 await step('Delivered',admin,{},409)
 await step('Accepted',owner)
 await step('Packed',owner)
 await step('Assigned',owner,{driver:'google:'+driverGrant.email})
 await step('On the way',driver,{},403)
 assert.equal((await call('orders?delivery=active',rider)).length,1)
 assert.equal((await call('orders',buyer))[0].driver,undefined)
 await step('Assigned',owner,{driver:'9000000002'})
 assert.equal((await call('orders',rider)).length,0)
 await call('access',admin,{email:grant.email,revoke:true})
 await call('orders',owner,null,401)
 await call('access',admin,grant)
 await call('orders',owner,null,401)
 await step('On the way',driver)
 assert.equal((await call('orders',driver))[0].otp,undefined)
 const {otp}= (await call('orders',buyer))[0]
 assert.match(otp,/^\d{6}$/)
 await step('Arriving soon',driver)
 assert.equal((await call('orders',buyer))[0].otp,otp)
 await step('Delivered',driver,{otp:'invalid',collected:true},400)
 await step('Delivered',driver,{otp},400)
 await step('Delivered',driver,{otp,collected:true})
 await step('Delivered',driver,{otp,collected:true},409)
 assert.equal(await stock(),18)
 const [completed]=await call('orders',driver)
 assert.equal(completed.address,undefined)
 assert.equal(completed.owner,undefined)
 assert.equal((await step('Settled',admin)).cash,'Settled')
 await step('Settled',admin,{},409)
 for(const status of ['Cancelled','Rejected','Failed']){
  const o=await call('orders',buyer,{...basket,key:status})
  const route='orders/'+o._id
  if(status==='Failed'){
   for(const s of ['Accepted','Packed','Assigned'])await call(route,admin,{status:s,driver:'9000000002'})
  }
  await call(route,status==='Cancelled'?buyer:status==='Failed'?driver:admin,{status})
  assert.equal(await stock(),18)
 }
 await call('orders',buyer,{...basket,key:'partial',items:[...basket.items,{sku:'missing',qty:1}]},409)
 assert.equal(await stock(),18)
})
test('10,000 SKUs with paged and exact barcode lookup',async()=>{
 const tx=memory()
 const start=performance.now()
 await tx(async db=>{
  for(let i=0;i<10000;i++)await saveItem(db,{name:'Rose '+i,brand:'COSMOS',category:'Lips',variant:'Berry',sku:'SKU'+i,price:19900},'bench')
  await saveItem(db,{sku:'SKU9999',name:'Rose 9999',category:'Lips',variant:'Coral',brand:'COSMOS',barcode:'900',price:19900},'bench')
 })
 const loaded=performance.now()
 assert.equal((await tx(db=>catalogue(db,{page:312}))).length,16)
 assert.equal((await tx(db=>catalogue(db,{barcode:'900'})))[0]._id,'SKU9999')
 assert.equal((await tx(db=>catalogue(db,{q:'rose 9999'}))).length,1)
 console.log('Memory adapter ms, load then three reads',Math.round(loaded-start),Math.round(performance.now()-loaded))
})
test('skip expired stock and reserve earliest valid batch',()=>{
 const p={active:true,lots:['2000','2098','2099'].map(id=>({id,expiry:id+'-01-01',qty:3,held:0}))}
 assert.deepEqual(allocate(p,4),[{id:'2098',n:3},{id:'2099',n:1}])
})



test('Google administrator is pinned to the configured email and provider identity',async()=>{
 const previous=process.env.ADMIN_GOOGLE_EMAIL
 try{
  process.env.ADMIN_GOOGLE_EMAIL='test.admin@gmail.com'
  const tx=memory(),claims={sub:'123',email:'test.admin@gmail.com',email_verified:true}
  assert.equal((await authorize(tx,claims)).user.role,'admin')
  await assert.rejects(authorize(tx,{...claims,sub:'999'}))
  await assert.rejects(authorize(tx,{...claims,email:'other@gmail.com'}))
 }finally{if(previous===undefined)delete process.env.ADMIN_GOOGLE_EMAIL;else process.env.ADMIN_GOOGLE_EMAIL=previous}
})

import {customerGoogle} from '../customer-google.js'
import {createHash} from 'node:crypto'
test('Google customers are isolated from staff, with one-use device-bound codes',async()=>{
 const tx=memory(),{grant,exchange}=customerGoogle(tx)
 const verifier='a'.repeat(64),nonce=createHash('sha256').update(verifier).digest('hex')
 const claims={sub:'123',email:'owner@example.org',email_verified:true,nonce}
 await tx(db=>db.put('users',{_id:'google:'+claims.email,role:'owner',active:true}))
 assert.throws(()=>grant({...claims,email_verified:false},nonce))
 assert.throws(()=>grant({...claims,nonce:'wrong'},nonce))
 const {code}=grant(claims,nonce)
 await assert.rejects(exchange({code,verifier:'wrong'}))
 const {user}=await exchange({code,verifier})
 assert.equal(user.role,'customer')
 assert.equal(user._id,'customer-google:123')
 await assert.rejects(exchange({code,verifier}))
 const again=await exchange({...grant(claims,nonce),verifier})
 assert.equal(again.user._id,user._id)
})

test('single-file product photos use exact retailer identifiers and tolerate missing results',async()=>{
 const {retailerImage,resolvePhotos}=await import('../retailer.js')
 const tx=memory()
 const image='https://m.media-amazon.com/images/I/test.jpg'
 const photo=await retailerImage('AMZ-IN-B09N3DHTZ1',async url=>{
  assert.equal(url,'https://www.amazon.in/dp/B09N3DHTZ1')
  return new Response('<img id="landingImage" data-old-hires="'+image+'">')
 })
 assert.equal(photo,image)
 assert.equal(await retailerImage('AMZ-IN-B09N3DHTZ1',async()=>new Response('',{status:503})),'')
 assert.equal(await retailerImage('ULTA-2228207'),'https://media.ulta.com/i/ulta/2228207?w=640&h=640&fmt=jpg')
 assert.equal(await retailerImage('AMZ-IN-B09N3DHTZ1/../other'),'')
 await tx(db=>db.put('items',{_id:'ULTA-2228207',image}))
 assert.deepEqual(await resolvePhotos(tx,[{sku:'ULTA-2228207'},{sku:'ULTA-2228208',image}]),['',''])
})

test('categories span pages and omit hidden items from customer filters', async()=>{
 const {categories}=await import('../catalog.js')
 const tx=memory()
 await tx(async db=>{
  for(let i=0;i<35;i++)await saveItem(db,{sku:'TEST'+i,name:'Item',variant:i===33?'perfume · 50':'bodywash · 100',brand:'Brand',price:100,category:i===34?'Hidden':'body',active:i!==34},'admin')
  assert.equal((await categories(db,false)).length,3)
  assert.ok((await categories(db,true)).some(c=>c.category==='Hidden'))
  assert.equal((await catalogue(db,{category:'body',sub:'perfume'},false))[0]._id,'TEST33')
 })
})

test('global price sort is stable across category pages',async()=>{
 const tx=memory()
 await tx(async db=>{
  for(let i=0;i<36;i++)await saveItem(db,{sku:'B'+i,name:'Oil',variant:'Small',brand:'Cosmos',category:i?'Face':'Hair',price:100-i},'admin')
  assert.equal((await catalogue(db,{category:'Face',sort:'low'},false))[0].price,65)
  assert.deepEqual((await catalogue(db,{category:'Face',sort:'low',page:1},false)).map(p=>p.price),[97,98,99])
  assert.equal((await catalogue(db,{category:'Face',sort:'high'},false))[0].price,99)
 })
})

test('mobile Google routing checks managed rider grant, subject, role and revocation',async()=>{
 const {session}=await import('../auth.js')
 const tx=memory(),{grant,exchange}=customerGoogle(tx)
 const verifier='b'.repeat(64),nonce=createHash('sha256').update(verifier).digest('hex')
 const claims={sub:'abc',email:'Rider@gmail.com',email_verified:true,nonce}
 const login=(extra={},mobileRoles=true)=>exchange({...grant({...claims,...extra},nonce),verifier,mobileRoles,role:'driver'})
 const id='google:rider@gmail.com'
 assert.equal((await login()).user.role,'customer')
 await tx(db=>db.put('users',{_id:id,role:'driver',managed:true,active:true,version:1,name:'Rider'}))
 assert.equal((await login({},false)).user.role,'customer')
 const r=await login()
 assert.equal(r.user.role,'driver')
 assert.equal((await session(tx,r.token))._id,id)
 await assert.rejects(login({sub:'other'}))
 await tx(async db=>db.put('users',{...await db.get('users',id),active:false,version:2}))
 await assert.rejects(session(tx,r.token))
 assert.equal((await login()).user.role,'customer')
 await tx(async db=>db.put('users',{...await db.get('users',id),active:true,role:'owner'}))
 assert.equal((await login()).user.role,'customer')
 const owner=await exchange({...grant(claims,nonce),verifier,mobileRoles:true,ownerDesk:true})
 assert.equal(owner.user.role,'owner')
 await assert.rejects(exchange({...grant({...claims,sub:'other'},nonce),verifier,mobileRoles:true,ownerDesk:true}))
 await tx(async db=>db.put('users',{...await db.get('users',id),active:false,version:3}))
 await assert.rejects(session(tx,owner.token))
})

test('public product links respect exact SKUs, visibility and private stock fields',async t=>{
 const tx=memory()
 await seed(tx)
 const server=api(tx)
 await new Promise(r=>server.listen(0,'127.0.0.1',r))
 t.after(()=>server.close())
 const base='http://127.0.0.1:'+server.address().port
 const path='/api/products/CS-VEL-ROS'
 const product=await (await fetch(base+path)).json()
 assert.equal(product.variant,'Rosewood')
 assert.equal(product.lots,undefined)
 assert.equal(product.search,undefined)
 const res=await fetch(base+'/api/selection',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({ids:['CS-VEL-ROS','CS-VEL-CHE','MISSING']})})
 assert.deepEqual((await res.json()).map(i=>i.variant),['Rosewood','Cherry'])
 await tx(async db=>{
  const item=await db.get('items',product._id)
  await db.put('items',{...item,active:false})
 })
 assert.equal((await fetch(base+path)).status,404)
 assert.equal((await fetch(base+'/api/products/UNKNOWN')).status,404)
})

test('customer sessions survive the old cutoff and can be revoked, staff sessions expire',async()=>{
 const {issue,session,logout}=await import('../auth.js')
 const tx=memory()
 await seed(tx)
 for(const id of ['9000000003','9000000004']){
  const u=await tx(db=>db.get('users',id))
  const {token}=await issue(tx,u)
  const key=createHash('sha256').update(token).digest('hex')
  const row=await tx(db=>db.get('sessions',key))
  if(u.role==='customer')assert.equal(row.until,null)
  else assert.ok(row.until>Date.now()&&row.until<=Date.now()+7*86400000)
  await logout(tx,token)
  await assert.rejects(session(tx,token))
 }
})
test('browser customer session requires the shop header and logout invalidates it',async t=>{
 const tx=memory();await seed(tx)
 const server=api(tx)
 await new Promise(r=>server.listen(0,'127.0.0.1',r))
 t.after(()=>server.close())
 const base='http://127.0.0.1:'+server.address().port+'/api/'
 const headers={'Content-Type':'application/json','X-Cosmos-Shop':'1'}
 const res=await fetch(base+'auth/login',{method:'POST',headers,body:JSON.stringify({phone:'9000000003',password:'cosmos-demo'})})
 assert.equal((await res.json()).token,undefined)
 const cookie=res.headers.get('set-cookie')
 assert.match(cookie,/HttpOnly/)
 headers.Cookie=cookie.split(';')[0]
 assert.equal((await fetch(base+'me',{headers:{Cookie:headers.Cookie}})).status,401)
 assert.equal((await fetch(base+'me',{headers})).status,200)
 assert.equal((await fetch(base+'logout',{headers,method:'POST',body:'{}'})).status,200)
 assert.equal((await fetch(base+'me',{headers})).status,401)
})

test('UPI requires matched owner review, GPS pin survives assignment, prepaid delivery skips cash',async()=>{
 const {checkout,transition,visible}=await import('../orders.js')
 const tx=memory()
 await seed(tx)
 const user={_id:'c',role:'customer'},owner={_id:'o',role:'owner'},driver={_id:'d',name:'Rider',role:'driver',active:true}
 const gps={lat:14.466,lng:75.923,accuracy:9}
 const make=key=>tx(async db=>{
  await db.put('users',driver)
  const p=await db.get('items','CS-VEL-ROS')
  return checkout(db,user,{method:'UPI',key,fee:2500,address:{name:'A',street:'Street',phone:'9000000003',pin:'577002',gps},items:[{sku:p._id,price:p.price,qty:1}]})
 })
 const one=await make('a'),two=await make('b')
 const step=(status,who=owner,data={},o=one)=>tx(db=>transition(db,who,o._id,{status,...data}))
 const ref={utr:'123456789012'}
 assert.equal(visible(one,user).qr,undefined)
 assert.match(visible(await step('Accepted'),user).qr,/^data:image/)
 await assert.rejects(step('Packed'))
 await assert.rejects(step('Submit UTR',user,{utr:'123'}))
 await step('Submit UTR',user,ref)
 await assert.rejects(step('Verify UPI',user,ref))
 await step('Accepted',owner,{},two)
 await assert.rejects(step('Submit UTR',user,ref,two))
 await step('Dispute UTR',owner,ref)
 const fixed={utr:'234567890123'}
 await step('Submit UTR',user,fixed)
 await assert.rejects(step('Verify UPI',owner,ref))
 await step('Verify UPI',owner,fixed)
 await step('Packed')
 const route=visible(await step('Assigned',owner,{driver:'d'}),driver)
 assert.deepEqual(route.address.gps,gps)
 assert.equal(route.utr,undefined)
 const {otp}=await step('On the way',driver)
 assert.equal((await step('Delivered',driver,{otp})).cash,'Not applicable')
})
