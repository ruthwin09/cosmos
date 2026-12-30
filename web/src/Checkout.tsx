import {useEffect,useState} from 'react'
import {Bike,LocateFixed,Phone} from 'lucide-react'
import {api,money,clean,type User,type Product,type Store} from './shop-api'

export function Checkout({user,store,items,total,done,update}:{user:User,store:Store,items:{sku:string,price:number,qty:number}[],total:number,done:()=>void,update:(u:User)=>void}){
 const [street,address]=useState(user.addresses[0]?.street||''),[pin,setPin]=useState(user.addresses[0]?.pin||'')
 const [error,fail]=useState(''),[busy,lock]=useState(false)
 async function locate(){
  if(!confirm('Share your approximate position with OpenStreetMap to fill in your address? Check the result and add your door number.'))return
  lock(true);fail('')
  try{
   const pos=await new Promise<GeolocationPosition>((ok,bad)=>navigator.geolocation.getCurrentPosition(ok,bad,{timeout:9000}))
   const res=await fetch('https://nominatim.openstreetmap.org/reverse?format=jsonv2&zoom=17&lat='+pos.coords.latitude.toFixed(4)+'&lon='+pos.coords.longitude.toFixed(4),{referrerPolicy:'origin'})
   const a=(await res.json()).address
   address([a.road,a.neighbourhood,a.suburb,a.city||a.town].filter(Boolean).join(', '))
   setPin(a.postcode||'')
  }catch{fail('Location unavailable. Enter the address manually.')}finally{lock(false)}
 }
 return <form onSubmit={async e=>{
  e.preventDefault()
  if(busy)return
  const {name,phone,note,save}=Object.fromEntries(new FormData(e.currentTarget))
  const delivery={name,phone,note,pin,street}
  const signature=JSON.stringify([user._id,items,delivery,store.fee])
  lock(true);fail('')
  try{
   const fingerprint=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(signature)))).join('-')
   if(sessionStorage.basketId!==fingerprint){sessionStorage.orderKey=crypto.randomUUID();sessionStorage.basketId=fingerprint}
   await api('orders',{items,address:delivery,fee:store.fee,key:sessionStorage.orderKey})
   sessionStorage.removeItem('basketId')
   if(save)try{update(await api('me',{addresses:[{street,pin},...user.addresses.filter(a=>a.street!==street||a.pin!==pin)]},'PUT'))}catch{window.alert('Order placed. Address could not be saved.')}
   done()
  }catch(e){fail((e as Error).message)}finally{lock(false)}
 }}>
 <label>Recipient<input required name="name" defaultValue={user.name} autoComplete="name" maxLength={90}/></label>
 <label>Mobile number<input required name="phone" defaultValue={user.phone} type="tel" pattern="[0-9]{10}" maxLength={10} placeholder="10 digits"/></label>
 {user.addresses.length>0&&<label>Saved addresses<select onChange={e=>{const a=user.addresses[Number(e.target.value)];address(a?.street||'');setPin(a?.pin||'')}}>{user.addresses.map((a,i)=><option key={i} value={i}>{a.street}</option>)}<option value="-1">New address</option></select></label>}
 <button type="button" onClick={locate} disabled={busy}><LocateFixed/> Use current location</button>
 <small>Address lookup by <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer">© OpenStreetMap contributors</a></small>
 <label>House number, street & area<textarea name="street" required maxLength={250} value={street} onChange={e=>address(e.target.value)}/></label>
 <label>Davangere PIN code<input required value={pin} pattern="[0-9]{6}" inputMode="numeric" maxLength={6} onChange={e=>setPin(e.target.value)}/></label>
 {pin.length===6&&!store.areas.includes(pin)&&<span role="alert">Outside the delivery area. We serve {store.areas.join(', ')}.</span>}
 <label>Delivery instructions (optional)<input name="note" maxLength={200}/></label>
 <label className="row"><input type="checkbox" name="save"/> Save this address</label>
 {error&&<span role="alert">{error}</span>}
 <strong>Cash on delivery · {money(total)} including delivery</strong>
 <button disabled={busy||!store.open||!store.areas.includes(pin)} className="primary">{busy?'Please wait…':'Place COD order'}</button>
 </form>
}

type Order={_id:string,status:string,items:(Product&{qty:number})[],total:number,driverPhone?:string,driverName?:string,otp?:string,history:{at:number,status:string}[]}
export function Orders(){
 const [orders,set]=useState<Order[]>(),[error,fail]=useState(''),[page,go]=useState(0),[revision,bump]=useState(0)
 useEffect(()=>{
  let active=true
  const load=()=>api('orders?page='+page).then(rows=>{if(active){set(rows);fail('')}}).catch(e=>{if(active)fail(e.message)})
  void load()
  const timer=setInterval(()=>{if(!document.hidden)void load()},12000)
  return ()=>{active=false;clearInterval(timer)}
 },[page,revision])
 return <>{error&&<p role="alert">{error}</p>}{!orders?'Loading orders…':!orders.length?'No orders here yet.':orders.map(o=><article key={o._id} className="receipt">
 <small>{o._id}</small><h3>{o.status} · {money(o.total)}</h3>
 {o.items.map((i,n)=><p key={n}>{i.qty} × {clean(i.name)} · {clean(i.variant)}</p>)}
 {['On the way','Arriving soon'].includes(o.status)&&<div className="road"><Bike/></div>}
 {o.history.map((h,i)=><div className="between" key={i}><span>{h.status}</span><small>{new Date(h.at).toLocaleString('en-IN',{timeZone:'Asia/Kolkata',day:'2-digit',month:'short',year:'numeric',hour:'numeric',minute:'2-digit',hour12:true})}</small></div>)}
 {o.otp&&<p>Delivery code <b>{o.otp}</b> · Share only when receiving your order.</p>}
 {o.driverPhone&&o.otp&&<a href={'tel:'+o.driverPhone}><Phone/> Call {o.driverName}</a>}
 {o.status==='Placed'&&<button onClick={async()=>{if(confirm('Cancel this order?'))try{await api('orders/'+o._id,{status:'Cancelled'});bump(x=>x+1)}catch(e){fail((e as Error).message)}}}>Cancel order</button>}
 </article>)}<div className="between">{page>0&&<button onClick={()=>go(page-1)}>Previous</button>}{orders?.length===50&&<button onClick={()=>go(page+1)}>Next</button>}</div></>
}
