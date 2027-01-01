import {gzipSync} from 'node:zlib'
import {offerRoutes} from './offers.js'
import {shopRoutes} from './shop-routes.js'
import {resolvePhotos} from './retailer.js'
import {customerRoutes} from './customer-google.js'
import {notificationRoutes,notify} from './notify.js'
import {suggest,importPhotos,remember,localPhoto} from './images.js'
import {staffRoutes} from './staff.js'
import express from 'express'
import cors from 'cors'
import helmet from 'helmet'
import {rateLimit} from 'express-rate-limit'
import {createServer} from 'node:http'
import {Server} from 'socket.io'
import {pathToFileURL} from 'node:url'
import {atlas,memory} from './storage.js'
import {check,clean,number,saveItem,categories,catalogue,allocate,movement} from './catalog.js'
import {checkout,settings,transition,visible} from './orders.js'
import {register,login,session,logout,profile} from './auth.js'
import {seed} from './demo.js'

export function api(tx){
 const app=express(),server=createServer(app)
 const origin=process.env.CLIENT_URL||process.env.RENDER_EXTERNAL_URL||'http://localhost:5173'
 const io=new Server(server,{cors:{origin}})
 io.use(async(socket,next)=>{
  try{const u=await session(tx,socket.handshake.auth.token)
   socket.join(u._id);if(['admin','owner'].includes(u.role))socket.join('staff');next()
  }catch{next(new Error('Please sign in'))}
 })
 app.set('trust proxy',1)
 app.use(helmet({crossOriginOpenerPolicy:{policy:'same-origin-allow-popups'},contentSecurityPolicy:{directives:{scriptSrc:["'self'",'https://accounts.google.com'],frameSrc:["'self'",'https://accounts.google.com'],connectSrc:['https://nominatim.openstreetmap.org',"'self'",'https://accounts.google.com'],imgSrc:["'self'",'data:','https:']}}}),cors({origin}),express.json({limit:'1mb'}))
 app.use('/api/photos/match',rateLimit({windowMs:60000,limit:40}))
 app.use('/api',rateLimit({windowMs:60000,limit:240}))
 app.use('/api/auth',rateLimit({windowMs:60000,limit:15}))
 app.use(express.static('web/dist'))
 // Cache only anonymous catalogue responses. Share concurrent misses.
 const publicPages=new Map()
 async function cached(key,read){
  const prior=publicPages.get(key)
  if(prior && prior.until>Date.now())return prior.value
  if(publicPages.size>=48)publicPages.delete(publicPages.keys().next().value)
  const entry={until:Date.now()+30000,value:Promise.resolve().then(read)}
  publicPages.set(key,entry)
  try{return await entry.value}
  catch(error){
   if(publicPages.get(key)===entry)publicPages.delete(key)
   throw error
  }
 }
 const route=(method,path,roles,fn)=>app[method](path,async(req,res,next)=>{
  try{
   const browser=req.get('X-Cosmos-Shop')==='1'&&(!req.get('Origin')||req.get('Origin')===origin||req.get('Sec-Fetch-Site')==='same-origin')
   const cookie=browser&&req.headers.cookie?.match(/(?:^|; *)cosmosShop=([a-f0-9]{64})(?:;|$)/)?.[1]
   const token=req.headers.authorization?.replace(/^Bearer /,'')||cookie||undefined
   const options={httpOnly:true,sameSite:'lax',secure:process.env.NODE_ENV==='production'||!!process.env.RENDER,path:'/api'}
   if(browser&&path==='/api/logout')res.clearCookie('cosmosShop',options)
   const u=roles?await session(tx,token):null
   if(roles&&roles!=='*')check(roles===u.role||(roles==='store'&&['owner','admin'].includes(u.role)),'Forbidden',403)
   const execute=()=>fn(req.body||{},u,req.query,req.params.id,token)
   const shared=method==='get'&&!roles&&['/api/products','/api/store','/api/categories','/api/offers'].includes(path)
   const data=shared&&req.originalUrl.length<=512?await cached(req.originalUrl,execute):await execute()
   if(method!=='get'&&path!=='/api/selection')publicPages.clear()
   if(shared){
    res.vary('Accept-Encoding').set('Cache-Control','no-store')
    const body=JSON.stringify(data)
    if(body.length>1024&&req.acceptsEncodings('gzip')) {
     res.type('json').set('Content-Encoding','gzip').send(gzipSync(body,{level:1}))
    }else res.type('json').send(body)
    return
   }
   if(browser&&data?.token&&data.user?.role==='customer'){
    res.cookie('cosmosShop',data.token,{...options,maxAge:34560000000})
    delete data.token
   }else if(browser&&path==='/api/me'&&u?.role==='customer'&&cookie===token&&cookie){
    res.cookie('cosmosShop',cookie,{...options,maxAge:34560000000})
   }
   res.set('Cache-Control','no-store').json(data)
  }catch(e){next(e)}
 })
 offerRoutes(route,tx)
 customerRoutes(route,tx)
 shopRoutes(app,route,tx)
 staffRoutes(route,tx,io)
 notificationRoutes(route,tx)
 app.get('/live',(_,res)=>res.json({running:true}))
 route('get','/health',null,()=>tx(async db=>({ready:!!await settings(db)})))
 route('post','/api/auth/signup',null,b=>register(tx,b))
 route('post','/api/auth/login',null,b=>login(tx,b))
 route('post','/api/logout','*',async(b,u,q,id,t)=>{await logout(tx,t);return {ok:true}})
 route('get','/api/me','*',(_,u)=>u)
 route('put','/api/me','customer',(b,u)=>tx(async db=>{
  const row=await db.get('users',u._id)
  if(b.name)row.name=clean(b.name)
  if(Array.isArray(b.saved))row.saved=b.saved.slice(0,200).map(x=>clean(x,48))
  if(Array.isArray(b.addresses))row.addresses=b.addresses.slice(0,12).map(a=>({street:clean(a.street,250),pin:clean(a.pin,6)}))
  await db.put('users',row);return profile(row)
 }))
 route('get','/api/store',null,()=>tx(settings))
 route('put','/api/store','store',b=>tx(async db=>{
  check(Array.isArray(b.areas)&&b.areas.every(x=>typeof x==='string'&&/^\d{6}$/.test(x)),'Invalid PIN list')
  const row={_id:'store',open:b.open===true,areas:b.areas,fee:number(b.fee),minimum:number(b.minimum),minutes:number(b.minutes,1,1440),phone:clean(b.phone,15)}
  await db.put('settings',row);return row
 }))
 route('get','/api/categories',null,()=>tx(db=>categories(db,false)))
 route('get','/api/stock/categories','store',()=>tx(db=>categories(db,true)))
 route('get','/api/products',null,(_,u,q)=>tx(db=>catalogue(db,q,false)))
 route('get','/api/stock','store',(_,u,q)=>tx(db=>catalogue(db,q,true)))
 route('post','/api/photos/match','store',b=>suggest(tx,b))
 route('post','/api/photos/import','store',b=>tx(db=>importPhotos(db,b.rows)))
 route('post','/api/stock','store',async(b,u)=>{
  const images=b.autoPhotos?await resolvePhotos(tx,b.rows):[]
  return tx(async db=>{
  check(Array.isArray(b.rows)&&b.rows.length>0&&b.rows.length<=200,'Send 1–200 rows')
  const saved=new Set()
  let missing=0
  for(const [index,row] of b.rows.entries()){
   if(!row.image&&row.sku){
    const old=await db.get('items',clean(row.sku,48).toUpperCase())
    const match=old?.image?null:await localPhoto(db,row)
    if(match&&match.identity===[row.brand,row.name,row.variant].map(v=>String(v).trim().toLowerCase()).join('|'))row.image=match.image
    if(!old?.image&&!row.image)row.image=images[index]||""
    if(!old?.image&&!row.image)missing++
   }
   const sku=await saveItem(db,row,u._id)
   if(row.image)await remember(db,row)
   check(!saved.has(sku),'Duplicate SKU '+sku);saved.add(sku)
  }
  return {count:saved.size,missing}
  })
 })
 route('post','/api/stock/availability','store',(b,u)=>tx(async db=>{
  const item=await db.get('items',clean(b.sku,48))
  check(item,'Product not found',404)
  check(typeof b.soldOut==='boolean','Invalid availability')
  item.soldOut=b.soldOut
  await db.put('items',item)
  await movement(db,item._id,0,u._id,b.soldOut?'Marked out of stock':'Resumed sales')
  return {soldOut:item.soldOut}
 }))
 route('post','/api/offline','store',(b,u)=>tx(async db=>{
  const row=await db.get('items',clean(b.sku))
  allocate(row,b.qty,true)
  await movement(db,row._id,-b.qty,u._id,'Offline sale')
  await db.put('items',row)
  return {amount:row.price*b.qty}
 }))
 route('get','/api/drivers','store',()=>tx(async db=>(await db.list('users',{role:'driver',active:true},200)).map(profile)))
 route('get','/api/orders','*',(_,u,q)=>tx(async db=>{
  const filter=['admin','owner'].includes(u.role)?{}:u.role==='driver'?{driver:u._id}:{owner:u._id}
  if(q.delivery==='active')filter.status=/^(Placed|Accepted|Packed|Assigned|On the way|Arriving soon)$/
  if(q.cash)filter.cash=clean(q.cash)
  return (await db.list('orders',filter,50,50*number(Number(q.page||0)))).sort((a,b)=>a._id.localeCompare(b._id)).map(o=>visible(o,u))
 }))
 function changed(o,u){
  check(!o.incorrect,'Incorrect delivery code')
  notify(tx,o).catch(()=>console.error('Order notification failed'))
  if(o.status==='Placed')io.to('staff').emit('incoming',o._id)
  io.to('staff').to(o.owner).to(o.driver||'staff').emit('orders')
  return visible(o,u)
 }
 route('post','/api/orders','customer',async(b,u)=>changed(await tx(db=>checkout(db,u,b)),u))
 route('post','/api/orders/:id','*',async(b,u,q,id)=>changed(await tx(db=>transition(db,u,id,b)),u))
 app.use((err,req,res,next)=>{
  const code=err.codeHTTP||(err.code===11000?409:err.status||500)
  if(code>=500)console.error(err.name,err.code)
  res.status(code).json({message:err.codeHTTP?err.message:code===409?'Duplicate record. Refresh and retry.':'Request failed'})
 })
 return server
}
if(import.meta.url===pathToFileURL(process.argv[1]).href){
 const demo=process.argv.includes('--demo')
 check(!demo||process.env.NODE_ENV!=='production','Demo is local only')
 const googleAdmin=process.env.ADMIN_GOOGLE_EMAIL
 const configured=process.env.MONGODB_URI&&(googleAdmin?process.env.GOOGLE_CLIENT_ID:process.env.ADMIN_PHONE&&process.env.ADMIN_PASSWORD)
 if(!demo&&!configured){
  const pending=express()
  pending.use(helmet())
  pending.get('/live',(_,res)=>res.json({running:true,ready:false}))
  pending.get('/health',(_,res)=>res.status(503).json({ready:false}))
  pending.use('/api',(_,res)=>res.status(503).json({message:'COSMOS is awaiting configuration'}))
  pending.get('/',(_,res)=>res.status(200).send('<!doctype html><title>COSMOS</title><main><h1>COSMOS</h1><p>The store is not open yet. Ordering is unavailable.</p></main>'))
  pending.listen(Number(process.env.PORT||5000),'0.0.0.0')
  console.warn('Setup required. Ordering disabled until database and administrator settings are provided.')
 }else{
 const tx=demo?memory():await atlas(process.env.MONGODB_URI)
 if(demo)await seed(tx)
 else if(!googleAdmin&&!await tx(db=>db.get('users',process.env.ADMIN_PHONE)))
  await register(tx,{phone:process.env.ADMIN_PHONE,password:process.env.ADMIN_PASSWORD,name:'COSMOS'},'admin')
 const port=Number(process.env.PORT||5000)
 const server=api(tx).listen(port,demo?'127.0.0.1':'0.0.0.0',()=>console.log('COSMOS listening on '+port))
 process.on('SIGTERM',()=>{server.close(()=>process.exit());setTimeout(()=>process.exit(),8000).unref()})
}
}
