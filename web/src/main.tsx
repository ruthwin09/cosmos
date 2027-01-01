import {Delivered} from './Delivered'
import {Offers} from './Offers'
import {Access,GoogleLogin} from './Access'
import campaign from '../../mobile/assets/campaign.jpg'
import {Stock,Settings} from './Stock'
import {useState,useEffect} from 'react'
import {createRoot} from 'react-dom/client'
import {io} from 'socket.io-client'
import {api,money,host,form,embedded} from './client'
import './style.css'

type User={_id:string,phone:string,name:string,role:string}
type Order={discount?:number,bundles?:{name:string,qty:number}[],payment?:string,utr?:string,_id:string,status:string,cash:string,total:number,driverName?:string,address?:{gps?:{lat:number,lng:number},name:string,street:string,pin:string,note:string,phone:string},items:{sku:string,name:string,variant:string,qty:number}[]}
function Desk(){
 const [verified,confirmDelivery]=useState(0)
 const [user,setUser]=useState<User|null>(null),[error,fail]=useState(''),[busy,lock]=useState(false)
 const [orders,setOrders]=useState<Order[]>([]),[drivers,setDrivers]=useState<User[]>([])
 const [tab,select]=useState('Orders'),[page,go]=useState(0),[revision,bump]=useState(0)
 const [incoming,alertOrder]=useState('')
 const admin=user?.role==='admin'||user?.role==='owner'
 async function run(fn:()=>Promise<void>){
  if(busy)return
  lock(true);fail('')
  try{await fn();bump(v=>v+1)}catch(e){fail((e as Error).message)}finally{lock(false)}
 }
 useEffect(()=>{
 const restore=()=>{if(sessionStorage.token)api('me').then(u=>{if(u.role==='customer'){sessionStorage.removeItem('token');return}if(embedded&&u.role!=='owner'){fail('Owner access is required');return}
 setUser(u)}).catch(e=>fail(e.message))}
 window.addEventListener('owner-ready',restore)
 restore()
 return ()=>window.removeEventListener('owner-ready',restore)
 },[])
 useEffect(()=>{
  if(!user)return
  let active=true,seq=0
  const load=async()=>{
   const id=++seq
   try{
    const rows=await api('orders?page='+page+(tab==='Cash'?'&cash=Collected':tab==='Deliveries'?'&delivery=active':''))
    if(active&&seq===id)setOrders(rows)
   }catch(e){if(active)fail((e as Error).message)}
  }
  if(admin)api('drivers').then(d=>{if(active)setDrivers(d)}).catch(e=>fail(e.message))
  void load()
  const socket=io(host||location.origin,{auth:{token:sessionStorage.token}})
  socket.on('incoming',(id:string)=>{
   alertOrder(id)
   if('Notification' in window&&Notification.permission==='granted'){
    try{new Notification('COSMOS · New order',{body:id,tag:id})}catch{}
   }
  })
  socket.on('orders',load).on('reconnect',load)
  const timer=setInterval(load,45000)
  return ()=>{active=false;socket.disconnect();clearInterval(timer)}
 },[user,page,tab,admin,revision])
 const brand=<strong className="brand">COSMOS</strong>
 if(embedded&&!user)return <main role="status">{error||'Opening your store…'}</main>
 if(!user)return <main className="login">
 <figure><img src={campaign} alt="COSMOS lipstick, petal mist and blush on burgundy satin"/><figcaption>{brand}<span>Beauty boutique</span></figcaption></figure>
 <section><div className="eyebrow">COSMOS  /  Staff portal</div>
 <h1>Welcome back</h1><p>Sign in to manage your store or deliveries.</p>
 <GoogleLogin/><form onSubmit={e=>{const b=form(e);void run(async()=>{const r=await api('auth/login',b)
 if(r.user.role==='customer')throw Error('Use the COSMOS customer app')
 sessionStorage.token=r.token;setUser(r.user)})}}>
 <label>Mobile number<input required autoComplete="username" placeholder="10-digit number" name="phone" inputMode="tel" pattern="[0-9]{10}"/></label>
 <label>Password<input required type="password" name="password" autoComplete="current-password" placeholder="Your password"/></label>
 <button disabled={busy}>{busy?"Signing in…":"Sign in   →"}</button></form><p role="alert">{error}</p></section></main>
 const update=(o:Order,status:string,data={})=>run(async()=>{const result=await api('orders/'+o._id,{status,...data});if(status==='Delivered'&&result.status==='Delivered')confirmDelivery(n=>n+1)})
 return <>{verified>0&&<Delivered key={verified} rider/>}{!embedded&&<header>{brand}<span className="identity">{user.name} · {user.role}</span><button className="light" onClick={()=>run(async()=>{try{await api('logout',{})}finally{sessionStorage.removeItem("token");location.reload()}})}>Sign out</button></header>}
 <main><nav>{(admin?['Orders','Deliveries','Cash','Inventory','Offers','Settings',...(user.role==='admin'?['Access']:[])]:['Orders','Deliveries','Cash']).map(t=><button key={t} className={tab===t?'':'light'} onClick={()=>{if(tab!==t||page!==0)setOrders([]);select(t);go(0);fail('')}}>{t}</button>)}</nav>
 {!embedded&&admin&&'Notification' in window&&Notification.permission==='default'&&<button className="light" onClick={()=>Notification.requestPermission().then(p=>fail(p==='granted'?'Order alerts enabled':'Enable notifications in browser settings'))}>Enable order alerts</button>}
 {incoming&&<aside>New order · {incoming}<button onClick={()=>{select('Orders');go(0);alertOrder('')}}>View orders</button></aside>}
 {error&&<p role="alert">{error}</p>}
 <div className="eyebrow">{admin?"Store management":"Delivery partner"}</div><h1>{tab==='Orders'?(admin?'Order desk':'My deliveries'):tab}</h1>
 {tab==='Offers'?<Offers/>:tab==='Inventory'?<Stock/>:tab==='Settings'?<Settings/>:tab==='Access'?<Access/>:<>
 {tab==='Deliveries'?<aside>{[['Preparing','Placed','Accepted'],['Ready for pickup','Packed'],['Assigned','Assigned'],['In transit','On the way','Arriving soon']].map(([label,...states])=><div key={label}>{label}<b>{orders.filter(o=>states.includes(o.status)).length}</b></div>)}<small>Current page</small></aside>:<aside><div>Orders on page<b>{orders.length}</b></div><div>Pending handover on page<b>{money(orders.reduce((s,o)=>s+(o.cash==='Collected'?o.total:0),0))}</b></div></aside>}
 {!orders.length&&<section className="empty"><img src={campaign} alt=""/><div><h2>{tab==='Cash'?'No pending collections':tab==='Deliveries'?'No active deliveries':'No orders here yet'}</h2><p>{tab==='Cash'?'Collected cash awaiting handover will appear here.':'New orders will appear here automatically.'}</p></div></section>}
 <div className="grid orders">{orders.map(o=>{
 const a=o.address,s=o.status,active=!['Delivered','Failed','Cancelled','Rejected'].includes(s)
 const btn=(name:string)=><button disabled={busy} onClick={()=>update(o,name)}>{{Accepted:'Accept',Packed:'Mark packed',Rejected:'Reject',Cancelled:'Cancel', 'Arriving soon':'Mark arriving soon'}[name]||name}</button>
 return <section key={o._id}><div className="row"><small>{o._id}</small><em>{s}</em></div>
 <h2>{a?.name||'Completed delivery'} · {money(o.total)}</h2>
 {a&&<><p>{a.street} · {a.pin}</p><p>{a.note}</p>{active&&<div className="row"><a href={'tel:'+a.phone}>Call {a.phone}</a>
 {!admin&&<a target="_blank" rel="noreferrer" href={'https://www.google.com/maps/dir/?api=1&travelmode=driving&destination='+encodeURIComponent(a.gps?a.gps.lat+','+a.gps.lng:a.street+', Davangere, Karnataka '+a.pin+', India')}>{a.gps?'Navigate to GPS pin':'Approximate address'} ↗</a>}</div>}</>}
 <hr/>{o.bundles?.map((b,i)=><p key={'bundle'+i}><b>{b.qty} × {b.name} combo</b></p>)}{o.discount?<p>Combo savings · {money(o.discount)}</p>:null}{o.items.map((i,k)=><p key={k}>{i.qty} × {i.name} · {i.variant} <small>{i.sku}</small></p>)}<hr/>
 <p>{o.payment?'UPI · '+o.payment:'Cash · '+o.cash} {o.driverName&&' / '+o.driverName}</p>
 {admin&&o.utr&&<p>UTR <b>{o.utr}</b></p>}
 {admin&&o.payment==='Pending verification'&&<div>
 <p>Check the exact amount and UTR in the receiving bank account before confirming.</p>
 <button disabled={busy} onClick={()=>confirm('Confirmed credit of '+money(o.total)+' for UTR '+o.utr+' in your bank?')&&update(o,'Verify UPI',{utr:o.utr})}>Verify payment</button>
 <button disabled={busy} onClick={()=>confirm('Ask for a corrected UTR?')&&update(o,'Dispute UTR',{utr:o.utr})}>Request correction</button></div>}
 {admin?<><div className="row">
 {s==='Placed'&&<>{btn('Accepted')}{btn('Rejected')}</>}
 {s==='Accepted'&&(!o.payment||o.payment==='Paid')&&btn('Packed')}
 {['Packed','Assigned','Accepted'].includes(s)&&o.payment!=='Pending verification'&&btn('Cancelled')}
 {o.cash==='Collected'&&<button disabled={busy} onClick={()=>confirm('Received '+money(o.total)+' from driver?')&&update(o,'Settled')}>Confirm handover</button>}</div>
 {['Packed','Assigned'].includes(s)&&<form onSubmit={e=>update(o,'Assigned',form(e))}><select name="driver" required defaultValue=""><option value="">Choose driver</option>{drivers.map(d=><option value={d._id} key={d._id}>{d.name}</option>)}</select><button disabled={busy}>{s==='Assigned'?'Reassign':'Assign'}</button></form>}</>:<>
 {s==='Assigned'&&<button disabled={busy} onClick={()=>update(o,'On the way')}>Picked up · start delivery</button>}
 {s==='On the way'&&btn('Arriving soon')}
 {['On the way','Arriving soon'].includes(s)&&<form onSubmit={e=>update(o,'Delivered',{otp:form(e).otp,collected:true})}>
 {o.payment?<p>Prepaid · Do not collect cash</p>:<label><input type="checkbox" required/> Collected {money(o.total)} in cash</label>}
 <input name="otp" inputMode="numeric" required pattern="[0-9]{6}" placeholder="Customer delivery code"/>
 <button disabled={busy}>Verify & complete</button></form>}
 {active&&<button className="light" onClick={()=>{const note=prompt('Confirm products returned to store. Reason?');if(note)void update(o,'Failed',{note})}}>Report failed delivery</button>}</>}
 </section>})}</div>
 <nav><button disabled={!page} onClick={()=>go(page-1)}>Previous</button><button disabled={orders.length<50} onClick={()=>go(page+1)}>Next</button></nav></>}</main></>
}
createRoot(document.getElementById('root')!).render(<Desk/>)