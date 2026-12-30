import {useEffect,useRef,useState} from 'react'
import {api,type User} from './shop-api'

export default function SignIn({done}:{done:(u:User)=>void}){
 const google=useRef<HTMLDivElement>(null)
 const [signup,setSignup]=useState(false),[error,setError]=useState(''),[busy,lock]=useState(false)
 async function authenticate(login:()=>Promise<{token:string,user:User}>){
  lock(true);setError('')
  try{
   const r=await login()
   if(r.user.role!=='customer') throw Error('Please use Staff access.')
   if(r.token)sessionStorage.customerToken=r.token;else sessionStorage.removeItem('customerToken')
   localStorage.shopSignedIn='1'
   done(r.user)
  }catch(e){setError((e as Error).message)}finally{lock(false)}
 }
 useEffect(()=>{
  let alive=true
  async function start(){
   const {clientId}=await api('google-config')
   if(!clientId||!alive)return
   if(!(window as any).google?.accounts)await new Promise<void>((resolve,reject)=>{
    const script=document.createElement('script')
    script.src='https://accounts.google.com/gsi/client'
    script.onload=()=>resolve();script.onerror=reject
    document.head.append(script)
   })
   const hex=(v:Uint8Array)=>Array.from(v,n=>n.toString(16).padStart(2,'0')).join('')
   const verifier=hex(crypto.getRandomValues(new Uint8Array(32)))
   const challenge=hex(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(verifier))))
   if(!alive||!google.current)return
   const id=(window as any).google.accounts.id
   id.initialize({client_id:clientId,nonce:challenge,callback:({credential}:{credential:string})=>{
    if(alive)void authenticate(async()=>{
     const {code}=await api('auth/customer/google',{credential,challenge})
     return api('auth/customer/exchange',{code,verifier})
    })
   }})
   id.renderButton(google.current,{size:'large',shape:'pill',text:'continue_with'})
  }
  start().catch(()=>{if(alive)setError('Google unavailable. Please use your phone number.')})
  return ()=>{alive=false}
 },[])
 return <><div ref={google} className="google"/><form onSubmit={e=>{
  e.preventDefault()
  const data=Object.fromEntries(new FormData(e.currentTarget))
  void authenticate(async()=>{if(signup)await api('auth/signup',data);return api('auth/login',data)})
 }}>
 {signup&&<label>Full name<input required name="name" maxLength={60} autoComplete="name"/></label>}
 <label>Mobile number<input required name="phone" type="tel" autoComplete="tel-national" pattern="[0-9]{10}" maxLength={10} placeholder="10 digits"/></label>
 <label>Password<input required name="password" type="password" placeholder="At least 8 characters" minLength={8} maxLength={100} autoComplete={signup?'new-password':'current-password'}/></label>
 {error&&<p role="alert">{error}</p>}
 <button className="primary" disabled={busy}>{signup?'Register':'Sign in'}</button>
 <button type="button" onClick={()=>{setSignup(!signup);setError('')}}>{signup?'Already registered? Sign in':'Create a phone account'}</button>
 </form><p className="muted">Use the same sign-in method as the app to see your saved products and orders.</p></>
}
