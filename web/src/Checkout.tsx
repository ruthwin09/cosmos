import {Delivered} from './Delivered'
import {useEffect,useState,useRef} from 'react'
import {Bike,LocateFixed,Phone} from 'lucide-react'
import {api,money,clean,type User,type Product,type Store} from './shop-api'

export function Checkout({user,store,items,total,done,update}:{user:User,store:Store,items:{sku:string,price:number,qty:number}[],total:number,done:()=>void,update:(u:User)=>void}){
 const [street,address]=useState(user.addresses[0]?.street||''),[pin,setPin]=useState(user.addresses[0]?.pin||'')
 const [error,fail]=useState(''),[busy,lock]=useState(false)
 const [method,pay]=useState('COD')
 const [gps,point]=useState<{lat:number,lng:number,accuracy:number}>()
 const [confirmed,confirmPin]=useState(false)
 async function locate(){
  if(!confirm('Share your approximate position with OpenStreetMap to fill in your address? Check the result and add your door number.'))return
  lock(true);fail('');point(undefined);confirmPin(false)
  try{
   const pos=await new Promise<GeolocationPosition>((ok,bad)=>navigator.geolocation.getCurrentPosition(ok,bad,{enableHighAccuracy:true,maximumAge:0,timeout:20000}))
   const {latitude:lat,longitude:lng,accuracy}=pos.coords
   if(accuracy>0&&accuracy<=50)point({lat,lng,accuracy})
   else fail('GPS accuracy is low. Retry outside or use the street address.')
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
  const delivery={name,phone,note,pin,street,gps:confirmed?gps:undefined}
  const signature=JSON.stringify([user._id,method,items,delivery,store.fee])
  lock(true);fail('')
  try{
   const fingerprint=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(signature)))).join('-')
   if(sessionStorage.basketId!==fingerprint){sessionStorage.orderKey=crypto.randomUUID();sessionStorage.basketId=fingerprint}
   await api('orders',{method,items,address:delivery,fee:store.fee,key:sessionStorage.orderKey})
   sessionStorage.removeItem('basketId')
   if(save)try{update(await api('me',{addresses:[{street,pin},...user.addresses.filter(a=>a.street!==street||a.pin!==pin)]},'PUT'))}catch{window.alert('Order placed. Address could not be saved.')}
   done()
  }catch(e){fail((e as Error).message)}finally{lock(false)}
 }}>
 <label>Recipient<input required name="name" defaultValue={user.name} autoComplete="name" maxLength={90}/></label>
 <label>Mobile number<input required name="phone" defaultValue={user.phone} type="tel" pattern="[0-9]{10}" maxLength={10} placeholder="10 digits"/></label>
 {user.addresses.length>0&&<label>Saved addresses<select onChange={e=>{const a=user.addresses[Number(e.target.value)];point(undefined);confirmPin(false);address(a?.street||'');setPin(a?.pin||'')}}>{user.addresses.map((a,i)=><option key={i} value={i}>{a.street}</option>)}<option value="-1">New address</option></select></label>}
 <button type="button" onClick={locate} disabled={busy}><LocateFixed/> Use current location</button>
 <small>Address lookup by <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer">© OpenStreetMap contributors</a></small>
 {gps&&<label className="row"><input type="checkbox" checked={confirmed} onChange={e=>confirmPin(e.target.checked)}/> I am at the delivery address. Send this GPS pin to the rider (within about {Math.ceil(gps.accuracy)} m).</label>}
 <label>House number, street & area<textarea name="street" required maxLength={250} value={street} onChange={e=>{address(e.target.value);confirmPin(false)}}/></label>
 <label>Davangere PIN code<input required value={pin} pattern="[0-9]{6}" inputMode="numeric" maxLength={6} onChange={e=>{setPin(e.target.value);confirmPin(false)}}/></label>
 {pin.length===6&&!store.areas.includes(pin)&&<span role="alert">Outside the delivery area. We serve {store.areas.join(', ')}.</span>}
 <label>Delivery instructions (optional)<input name="note" maxLength={200}/></label>
 <label className="row"><input type="checkbox" name="save"/> Save this address</label>
 {error&&<span role="alert">{error}</span>}
 <label>Payment · {money(total)} including delivery<select value={method} onChange={e=>pay(e.target.value)}><option value="COD">Cash on delivery</option><option value="UPI">UPI QR after store approval</option></select></label>
 <button disabled={busy||!store.open||!store.areas.includes(pin)} className="primary">{busy?'Please wait…':method==='COD'?'Place COD order':'Place UPI order'}</button>
 </form>
}

type Order={discount?:number,bundles?:{name:string,qty:number}[],payment?:string,qr?:string,utr?:string,_id:string,status:string,items:(Product&{qty:number})[],total:number,driverPhone?:string,driverName?:string,otp?:string,history:{at:number,status:string}[]}
export function Orders(){
 const previous=useRef(new Map<string,string>())
 const [confirmation,celebrate]=useState(0)
 const [orders,set]=useState<Order[]>(),[error,fail]=useState(''),[page,go]=useState(0),[revision,bump]=useState(0)
 useEffect(()=>{
  let active=true
  const load=()=>api('orders?page='+page).then(rows=>{if(active){
    let received=false
    for(const o of rows as Order[]){
      const before=previous.current.get(o._id)
      if(before&&before!=='Delivered'&&o.status==='Delivered')received=true
      previous.current.set(o._id,o.status)
    }
    if(received)celebrate(n=>n+1)
    set(rows);fail('')
  }}).catch(e=>{if(active)fail(e.message)})
  void load()
  const timer=setInterval(()=>{if(!document.hidden)void load()},12000)
  return ()=>{active=false;clearInterval(timer)}
 },[page,revision])
 return <>{confirmation>0&&<Delivered key={confirmation}/>}{error&&<p role="alert">{error}</p>}{!orders?'Loading orders…':!orders.length?'No orders here yet.':orders.map(o=><details key={o._id} className="receipt" open={!!(o.otp||o.qr||o.status==='Placed')}>
 <summary>{o.items[0]?.image&&<img src={o.items[0].image} alt=""/>}
 <span><b>{o.status}</b> · {new Date(o.history[o.history.length-1].at).toLocaleDateString('en-IN',{day:'numeric',month:'short',year:'numeric',timeZone:'Asia/Kolkata'})}
 <small>{o.items[0]?.name} {o.items.length>1?' + '+(o.items.length-1)+' more':''}</small>{money(o.total)}</span></summary>
 <small>{o._id}</small>
 {o.payment&&<p>UPI · {o.payment} {o.utr&&' · UTR '+o.utr}</p>}
 {o.qr&&<form onSubmit={async e=>{
  e.preventDefault()
  const utr=new FormData(e.currentTarget).get('utr')
  try{await api('orders/'+o._id,{status:'Submit UTR',utr});bump(x=>x+1)}catch(e){alert((e as Error).message)}
 }}>
 {o.payment==='Check UTR'?<strong>Check the reference. Do not pay twice.</strong>:<>
 <img src={o.qr} alt="UPI payment QR" style={{width:260,maxWidth:'100%',height:'auto'}}/>
 <a href={o.qr} download={o._id+'.png'}>Save QR</a>
 <p>Pay {money(o.total)} to SHILPA RUDRAPPA KOMPANNAVAR · kompannavar@nyes</p></>}
 <label>UPI reference (UTR)<input required inputMode="numeric" name="utr" pattern="[0-9]{12}" maxLength={12} placeholder="12 digits"/></label>
 <button className="primary">Submit for owner verification</button></form>}
 {o.bundles?.map((b,i)=><p key={'bundle'+i}><b>{b.qty} × {b.name} combo</b></p>)}{o.discount?<p>Combo savings · {money(o.discount)}</p>:null}{o.items.map((i,n)=><p key={n}>{i.qty} × {clean(i.name)} · {clean(i.variant)}</p>)}
 {['On the way','Arriving soon'].includes(o.status)&&<div className="road"><Bike/></div>}
 {o.history.map((h,i)=><div className="between" key={i}><span>{h.status}</span><small>{new Date(h.at).toLocaleString('en-IN',{timeZone:'Asia/Kolkata',day:'2-digit',month:'short',year:'numeric',hour:'numeric',minute:'2-digit',hour12:true})}</small></div>)}
 {o.otp&&<p>Delivery code <b>{o.otp}</b> · Share only when receiving your order.</p>}
 {o.driverPhone&&o.otp&&<a href={'tel:'+o.driverPhone}><Phone/> Call {o.driverName}</a>}
 {o.status==='Placed'&&<button onClick={async()=>{if(confirm('Cancel this order?'))try{await api('orders/'+o._id,{status:'Cancelled'});bump(x=>x+1)}catch(e){fail((e as Error).message)}}}>Cancel order</button>}
 </details>)}<div className="between">{page>0&&<button onClick={()=>go(page-1)}>Previous</button>}{orders?.length===50&&<button onClick={()=>go(page+1)}>Next</button>}</div></>
}
