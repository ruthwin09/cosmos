import {check,clean} from './catalog.js'
import {createHash} from 'node:crypto'
const id=value=>createHash('sha256').update(value).digest('hex')
let service
async function deliver(token,status){
 if(!service){
  const {initializeApp,cert}=await import('firebase-admin/app')
  const {getMessaging}=await import('firebase-admin/messaging')
  service=getMessaging(initializeApp({credential:cert(JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT))}))
 }
 return service.send({token,notification:{title:'COSMOS',body:'Order update · '+status}})
}
export function notificationRoutes(route,tx){
 route('post','/api/devices','customer',async(b,u,q,i,token)=>{
  const device=clean(b.token,4096)
  check(device.length>=24,'Invalid push token')
  await tx(db=>db.put('devices',{_id:id(device),owner:u._id,sessionId:id(token),device}))
  return {ok:true}
 })
}
export async function notify(tx,order,send=deliver){
 if(order.cash==='Settled'||(send===deliver&&!process.env.FIREBASE_SERVICE_ACCOUNT))return
 const devices=await tx(async db=>{
  const result=[]
  for(const d of await db.list('devices',{owner:order.owner},30)){
   const s=await db.get('sessions',d.sessionId)
   if(s?.user===order.owner&&(s.until===null||s.until>Date.now()))result.push(d.device)
  }
  return result
 })
 await Promise.all(devices.map(token=>send(token,order.status)))
}