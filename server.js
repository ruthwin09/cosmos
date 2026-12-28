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
import {check,clean,number,saveItem,catalogue,allocate,movement} from './catalog.js'
import {checkout,settings,transition,visible} from './orders.js'
import {register,login,session,logout,profile} from './auth.js'
import {seed} from './demo.js'

export function api(tx){
 const app=express(),server=createServer(app)
 const origin=process.env.CLIENT_URL||'http://localhost:5173'
 const io=new Server(server,{cors:{origin}})
 io.use(async(socket,next)=>{
  try{const u=await session(tx,socket.handshake.auth.token)
   socket.join(u._id);if(['admin','owner'].includes(u.role))socket.join('staff');next()
  }catch{next(new Error('Please sign in'))}
 })
 app.set('trust proxy',1)
 app.use(helmet({crossOriginOpenerPolicy:{policy:'same-origin-allow-popups'},contentSecurityPolicy:{directives:{scriptSrc:["'self'",'https://accounts.google.com'],frameSrc:["'self'",'https://accounts.google.com'],connectSrc:["'self'",'https://accounts.google.com'],imgSrc:["'self'",'data:','https:']}}}),cors({origin}),express.json({limit:'1mb'}))
 app.use('/api',rateLimit({windowMs:60000,limit:240}))
 app.use('/api/auth',rateLimit({windowMs:60000,limit:15}))
 app.use(express.static('web/dist'))
 const route=(method,path,roles,fn)=>app[method](path,async(req,res,next)=>{
  try{
   const token=req.headers.authorization?.replace(/^Bearer /,'')
   const u=roles?await session(tx,token):null
   if(roles&&roles!=='*')check(roles===u.role||(roles==='admin'&&u.role==='owner'&&path!=='/api/access'),'Forbidden',403)
   res.set('Cache-Control','no-store').json(await fn(req.body||{},u,req.query,req.params.id,token))
  }catch(e){next(e)}
 })
 staffRoutes(route,tx,io)
 notificationRoutes(route,tx)
 route('get','/health',null,()=>tx(async db=>({ready:!!await settings(db)})))
 route('post','/api/auth/signup',null,b=>register(tx,b))
 route('post','/api/auth/login',null,async b=>{const result=await login(tx,b);check(!result.user.email,'Use Google',403);return result})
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
 route('put','/api/store','admin',b=>tx(async db=>{
  check(Array.isArray(b.areas)&&b.areas.every(x=>typeof x==='string'&&/^\d{6}$/.test(x)),'Invalid PIN list')
  const row={_id:'store',open:b.open===true,areas:b.areas,fee:number(b.fee),minimum:number(b.minimum),minutes:number(b.minutes,1,1440),phone:clean(b.phone,15)}
  await db.put('settings',row);return row
 }))
 route('get','/api/products',null,(_,u,q)=>tx(db=>catalogue(db,q,false)))
 route('get','/api/stock','admin',(_,u,q)=>tx(db=>catalogue(db,q,true)))
 route('post','/api/photos/match','admin',b=>suggest(tx,b))
 route('post','/api/photos/import','admin',b=>tx(db=>importPhotos(db,b.rows)))
 route('post','/api/stock','admin',(b,u)=>tx(async db=>{
  check(Array.isArray(b.rows)&&b.rows.length>0&&b.rows.length<=200,'Send 1–200 rows')
  const saved=new Set()
  for(const row of b.rows){
   if(!row.image&&row.sku){
    const old=await db.get('items',clean(row.sku,48).toUpperCase())
    const match=old?.image?null:await localPhoto(db,row)
    if(match&&match.identity===[row.brand,row.name,row.variant].map(v=>String(v).trim().toLowerCase()).join('|'))row.image=match.image
   }
   const sku=await saveItem(db,row,u._id)
   if(row.image)await remember(db,row)
   check(!saved.has(sku),'Duplicate SKU '+sku);saved.add(sku)
  }
  return {count:saved.size}
 }))
 route('post','/api/offline','admin',(b,u)=>tx(async db=>{
  const row=await db.get('items',clean(b.sku))
  allocate(row,b.qty,true)
  await movement(db,row._id,-b.qty,u._id,'Offline sale')
  await db.put('items',row)
  return {amount:row.price*b.qty}
 }))
 route('get','/api/drivers','admin',()=>tx(async db=>(await db.list('users',{role:'driver',active:true},200)).map(profile)))
 route('get','/api/orders','*',(_,u,q)=>tx(async db=>{
  const filter=['admin','owner'].includes(u.role)?{}:u.role==='driver'?{driver:u._id}:{owner:u._id}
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
 if(!demo)check(process.env.MONGODB_URI&&process.env.ADMIN_PHONE&&process.env.ADMIN_PASSWORD,'Missing Atlas or admin settings')
 const tx=demo?memory():await atlas(process.env.MONGODB_URI)
 if(demo)await seed(tx)
 else if(!await tx(db=>db.get('users',process.env.ADMIN_PHONE)))
  await register(tx,{phone:process.env.ADMIN_PHONE,password:process.env.ADMIN_PASSWORD,name:'COSMOS'},'admin')
 const port=Number(process.env.PORT||5000)
 const server=api(tx).listen(port,demo?'127.0.0.1':'0.0.0.0',()=>console.log('COSMOS listening on '+port))
 process.on('SIGTERM',()=>{server.close(()=>process.exit());setTimeout(()=>process.exit(),8000).unref()})
}
