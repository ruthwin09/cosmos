import {comboId,offers} from './offers.js'
import QRCode from 'qrcode'
import {randomInt,randomUUID} from 'node:crypto'
import {allocate,check,clean,number,movement,today} from './catalog.js'
export const settings=async db=>(await db.get('settings','store'))||{_id:'store',open:false,areas:[],minimum:0,fee:0,minutes:30,phone:''}
export function visible(o,user){
 const {otp,tries,expiry,key,...out}=o
 if(user.role==='customer'&&user._id===o.owner&&['On the way','Arriving soon'].includes(o.status)&&Date.now()<expiry)out.otp=otp
 if(user.role!=='customer'||o.status!=='Accepted'||!['Awaiting payment','Check UTR'].includes(o.payment))delete out.qr
 if(user.role==='driver'){
  delete out.utr
  delete out.owner
  out.history=o.history.map(({status,at})=>({status,at}))
  if(['Delivered','Failed','Cancelled'].includes(o.status))delete out.address
 }
 if(user.role==='customer'){delete out.driver;out.history=o.history.map(({status,at})=>({status,at}))}
 return out
}
export async function checkout(db,u,b){
 const key=u._id+':'+clean(b.key,100)
 const prior=await db.get('requests',key)
 if(prior)return db.get('orders',prior.order)
 const store=await settings(db)
 check(store.open,'Store is closed')
 check(['UPI','COD'].includes(b.method??'COD'),'Invalid payment method')
 const a=b.address||{}
 const address={name:clean(a.name),phone:clean(a.phone,10),street:clean(a.street,250),pin:clean(a.pin,6),note:String(a.note||'').slice(0,200)}
 if(a.gps){
  const {lat,lng,accuracy}=a.gps
  check([lat,lng,accuracy].every(Number.isFinite)&&lat>=14.3&&lat<=14.65&&lng>=75.75&&lng<=76.15&&accuracy>0&&accuracy<=50,'Check your Davangere location or remove the pin')
  address.gps={lat,lng,accuracy}
 }
 check(/^\d{10}$/.test(address.phone)&&store.areas.includes(address.pin),'Check phone and delivery PIN')
 check(Array.isArray(b.items)&&b.items.length&&b.items.length<=60,'Invalid basket')
 const deals=b.items.some(l=>comboId(l.sku))?await offers(db):[]
 const expanded=new Map(),bundles=[]
 let discount=0
 const ids=new Set()
 for(const line of b.items){
  const sku=clean(line.sku),qty=number(line.qty,1,999)
  check(!ids.has(sku),'Use one line per SKU')
  ids.add(sku)
  const add=(id,n,price)=>{
   const old=expanded.get(id)
   check(!old||old.price===price,'Price changed. Refresh your basket.',409)
   expanded.set(id,{sku:id,qty:n+(old?.qty||0),price})
  }
  if(!comboId(sku)){add(sku,qty,line.price);continue}
  const deal=deals.find(d=>d._id===sku)
  check(deal&&deal.price===line.price&&deal.stock>=qty,'Combo changed or unavailable. Remove it and refresh.',409)
  for(const p of deal.products)add(p.sku,p.qty*qty,p.price)
  discount+=(deal.regular-deal.price)*qty
  bundles.push({sku,name:deal.name,qty,price:deal.price})
 }
 check(expanded.size<=60,'Too many products')
 const seen=new Set()
 const items=[]
 let subtotal=-discount
 for(const line of expanded.values()){
  const p=await db.get('items',clean(line.sku))
  check(!seen.has(p?._id),'Use one line per SKU')
  seen.add(p?._id)
  const parts=allocate(p,line.qty)
  check(line.price===p.price,'Price changed. Refresh your basket.',409)
  items.push({sku:p._id,image:p.image||"",brand:p.brand,name:p.name,variant:p.variant,price:p.price,qty:line.qty,parts})
  subtotal+=line.qty*p.price
  await db.put('items',p)
 }
 check(subtotal>=store.minimum,'Below store minimum')
 check(b.fee===store.fee,'Delivery fee changed. Refresh checkout.',409)
 const now=Date.now(),id='COS-'+(9999999999999-now)+'-'+randomUUID().slice(0,8)
 const order={_id:id,owner:u._id,items,...(discount?{discount,bundles}:{}),address,fee:store.fee,total:subtotal+store.fee,minutes:store.minutes,
  status:'Placed',cash:'Pending',history:[{status:'Placed',at:now,actor:u._id}]}
 if(b.method==='UPI'){
  const uri='upi://pay?pa=kompannavar@nyes&pn=SHILPA%20RUDRAPPA%20KOMPANNAVAR&cu=INR&am='+(order.total/100).toFixed(2)+'&tn='+id
  order.payment='Awaiting approval'
  order.cash='Not applicable'
  order.qr=await QRCode.toDataURL(uri,{width:320,margin:4})
 }
 await db.put('requests',{_id:key,order:id})
 await db.put('orders',order)
 return order
}
const actions={
 admin:{Placed:['Accepted','Rejected'],Accepted:['Packed','Cancelled'],Packed:['Assigned','Cancelled'],Assigned:['Assigned','Cancelled']},
 driver:{Assigned:['On the way','Failed'],'On the way':['Arriving soon','Delivered','Failed'],'Arriving soon':['Delivered','Failed']},
 customer:{Placed:['Cancelled']}
}
export async function transition(db,u,id,b){
 if(u.role==='owner')u={...u,role:'admin'}
 const o=await db.get('orders',id),next=b.status
 check(o&&(u.role==='admin'||(u.role==='customer'?o.owner===u._id:o.driver===u._id)),'Order unavailable',403)
 if(['Submit UTR','Verify UPI','Dispute UTR'].includes(next)){
  check(o.status==='Accepted'&&o.payment,'Payment unavailable',409)
  const utr=String(b.utr??'').trim()
  if(next==='Submit UTR'){
   check(u.role==='customer'&&['Awaiting payment','Check UTR'].includes(o.payment),'Cannot submit a reference',403)
   check(/^\d{12}$/.test(utr),'Enter the 12-digit UTR')
   const ref='upi:'+utr
   check(!await db.get('requests',ref),'Reference already submitted. Contact the store.',409)
   await db.put('requests',{_id:ref,order:id})
   o.utr=utr
   o.payment='Pending verification'
  }else{
   check(u.role==='admin'&&o.payment==='Pending verification'&&utr===o.utr,'Refresh before verifying',403)
   o.payment=next==='Verify UPI'?'Paid':'Check UTR'
  }
  o.history.push({status:o.payment,at:Date.now(),actor:u._id,utr})
  await db.put('orders',o)
  return o
 }
 if(o.payment){
  if(next==='Accepted')o.payment='Awaiting payment'
  if(['Packed','Assigned','On the way','Arriving soon','Delivered'].includes(next))check(o.payment==='Paid','Verify UPI before packing',409)
  if(['Cancelled','Rejected','Failed'].includes(next)){
   check(o.payment!=='Pending verification','Review the UTR first',409)
   o.payment=o.payment==='Paid'?'Manual refund required':o.status==='Accepted'?'Closed - check bank for late payment':'Closed'
  }
 }
 if(next==='Settled'){
  check(u.role==='admin'&&o.cash==='Collected','Cash is not outstanding',409)
  o.cash='Settled'
 }else{
  check(actions[u.role]?.[o.status]?.includes(next),'Invalid order change',409)
  if(next==='Assigned'){
   const driver=await db.get('users',clean(b.driver,220))
   check(driver?.role==='driver'&&driver.active,'Choose an active driver')
   o.driver=driver._id
   o.driverName=driver.name
   o.driverPhone=driver.phone
  }
  if(next==='On the way'){
   o.otp=String(randomInt(100000,1000000))
   o.expiry=Date.now()+4*3600000
   o.tries=0
  }
  if(next==='Delivered'){
   if(!o.payment)check(b.collected===true,'Confirm cash collection')
   check(o.tries<5&&Date.now()<o.expiry,'Code locked or expired. Report failed delivery.')
   if(!o.otp||o.otp!==b.otp){
    o.tries++
    await db.put('orders',o)
    return {incorrect:true}
   }
   if(!o.payment)o.cash='Collected'
  }
  if(['Cancelled','Failed','Rejected','Delivered'].includes(next)){
   for(const line of o.items){
    const item=await db.get('items',line.sku)
    for(const part of line.parts){
     const lot=item.lots.find(x=>x.id===part.id)
     check(lot&&lot.held>=part.n,'Reservation mismatch',409)
     lot.held-=part.n
     if(next==='Delivered'){
      check(lot.expiry>=today(),'Batch expired. Return order.')
      lot.qty-=part.n
     }
    }
    if(next==='Delivered')await movement(db,item._id,-line.qty,u._id,id)
    await db.put('items',item)
   }
   delete o.otp
  }
  o.status=next
 }
 o.history.push({status:next,actor:u._id,at:Date.now(),note:String(b.note||'').slice(0,160)})
 await db.put('orders',o)
 return o
}
