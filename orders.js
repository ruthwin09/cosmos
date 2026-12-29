import {randomInt,randomUUID} from 'node:crypto'
import {allocate,check,clean,number,movement,today} from './catalog.js'
export const settings=async db=>(await db.get('settings','store'))||{_id:'store',open:false,areas:[],minimum:0,fee:0,minutes:30,phone:''}
export function visible(o,user){
 const {otp,tries,expiry,key,...out}=o
 if(user.role==='customer'&&user._id===o.owner&&['On the way','Arriving soon'].includes(o.status)&&Date.now()<expiry)out.otp=otp
 if(user.role==='driver'){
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
 const a=b.address||{}
 const address={name:clean(a.name),phone:clean(a.phone,10),street:clean(a.street,250),pin:clean(a.pin,6),note:String(a.note||'').slice(0,200)}
 check(/^\d{10}$/.test(address.phone)&&store.areas.includes(address.pin),'Check phone and delivery PIN')
 check(Array.isArray(b.items)&&b.items.length&&b.items.length<=60,'Invalid basket')
 const seen=new Set()
 const items=[]
 let subtotal=0
 for(const line of b.items){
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
 const order={_id:id,owner:u._id,items,address,fee:store.fee,total:subtotal+store.fee,minutes:store.minutes,
  status:'Placed',cash:'Pending',history:[{status:'Placed',at:now,actor:u._id}]}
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
   check(b.collected===true,'Confirm cash collection')
   check(o.tries<5&&Date.now()<o.expiry,'Code locked or expired. Report failed delivery.')
   if(!o.otp||o.otp!==b.otp){
    o.tries++
    await db.put('orders',o)
    return {incorrect:true}
   }
   o.cash='Collected'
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
