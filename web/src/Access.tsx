import {useState,useEffect,useRef} from 'react'
import {api,form} from './client'
export function GoogleLogin(){
 const target=useRef<HTMLDivElement>(null)
 const [error,set]=useState('')
 useEffect(()=>{
  let active=true
  api('google-config').then(({clientId})=>{
   if(!active||!clientId)return
   function start(){
    if(!active||!target.current)return
    const id=(window as any).google.accounts.id
    id.initialize({client_id:clientId,callback:async({credential}:{credential:string})=>{
     try{const r=await api('auth/google',{credential});sessionStorage.token=r.token;location.reload()}
     catch(e){set((e as Error).message)}
    }})
    id.renderButton(target.current,{theme:'outline',size:'large'})
   }
   if((window as any).google?.accounts)return start()
   const script=document.createElement('script')
   script.src='https://accounts.google.com/gsi/client'
   script.onload=start
   script.onerror=()=>set('Google sign-in unavailable')
   document.head.append(script)
  }).catch(e=>set(e.message))
  return ()=>{active=false}
 },[])
 return <><div ref={target}/><p role="alert">{error}</p></>
}
type Member={name:string,email:string,role:string,active:boolean}
export function Access(){
 const [rows,set]=useState<Member[]>([]),[message,say]=useState('')
 async function refresh(){try{set(await api('access'))}catch(e){say((e as Error).message)}}
 useEffect(()=>{void refresh()},[])
 async function change(data:object){
  try{await api('access',data);say('Access updated');await refresh()}
  catch(e){say((e as Error).message)}
 }
 return <section><h2>Authorise a Google account</h2>
 <form onSubmit={e=>void change(form(e))}>
 <label>Name<input required name="name"/></label>
 <label>Google email<input type="email" required name="email"/></label>
 <label>Contact number<input required name="phone" pattern="[0-9]{10}"/></label>
 <select name="role" aria-label="Role"><option value="driver">Delivery partner</option><option value="owner">Shop owner</option></select>
 <button>Grant access</button></form><p role="status">{message}</p>
 {rows.map(m=><div key={m.email} className="row"><p>{m.name} · {m.email} · {m.role}</p>
 {m.active?<button onClick={()=>confirm('Revoke '+m.email+'?')&&change({email:m.email,revoke:true})}>Revoke</button>:<em>Revoked</em>}</div>)}</section>
}