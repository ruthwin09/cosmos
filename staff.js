import {OAuth2Client} from 'google-auth-library'
import {check,clean} from './catalog.js'
import {issue,profile} from './auth.js'
const google=new OAuth2Client()
const emailOf=v=>clean(v,200).toLowerCase()
export async function signIn(tx,credential){
 const audience=process.env.GOOGLE_CLIENT_ID
 check(audience,'Google sign-in is not configured',503)
 const ticket=await google.verifyIdToken({idToken:clean(credential,8192),audience}).catch(()=>null)
 return authorize(tx,ticket?.getPayload())
}
export async function authorize(tx,claims){
 check(claims?.email_verified===true&&claims.sub&&claims.email,'Verified Google account required',401)
 const email=emailOf(claims.email)
 const primary=process.env.ADMIN_GOOGLE_EMAIL?.trim().toLowerCase()
 if(primary===email)check(email.endsWith('@gmail.com')||claims.hd,'Use a Gmail or Workspace account for administration',403)
 const user=await tx(async db=>{
  let u=await db.get('users','google:'+email)
  if(primary===email&&!u){
   u={_id:'google:'+email,email,name:'COSMOS Admin',role:'admin',active:true,version:1}
  }
  if(u?.role==='admin')check(primary===email,'Admin account disabled',403)
  check(u?.active&&(!u.subject||u.subject===claims.sub),'Ask your administrator for access',403)
  if(!u.subject){u.subject=claims.sub;await db.put('users',u)}
  return u
 })
 return issue(tx,user)
}
export function staffRoutes(route,tx,io){
 route('get','/api/google-config',null,()=>({clientId:process.env.GOOGLE_CLIENT_ID||''}))
 route('post','/api/auth/google',null,b=>signIn(tx,b.credential))
 route('get','/api/access','admin',()=>tx(async db=>(await db.list('users',{managed:true},500)).map(profile)))
 route('post','/api/access','admin',async b=>{
  const email=emailOf(b.email),id='google:'+email
  check(/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email),'Invalid email')
  const result=await tx(async db=>{
   const old=await db.get('users',id)
   check(old?.role!=='admin'&&email!==process.env.ADMIN_GOOGLE_EMAIL?.trim().toLowerCase(),'Admin account is protected',403)
   if(b.revoke){
    check(old,'Unknown account',404)
    if(old.role==='driver'){
     for(const status of ['Assigned','On the way','Arriving soon']){
      check(!(await db.list('orders',{status,driver:id},1)).length,'Resolve active deliveries before revoking access',409)
     }
    }
    old.active=false;old.version++
    await db.put('users',old)
    return profile(old)
   }
   check(!old?.active,'This account already has access',409)
   check(['owner','driver'].includes(b.role)&&typeof b.phone==='string'&&/^\d{10}$/.test(b.phone),'Check role and phone')
   const u={_id:id,email,role:b.role,name:clean(b.name),phone:b.phone,managed:true,active:true,version:(old?.version||0)+1,subject:old?.subject}
   await db.put('users',u)
   return profile(u)
  })
  io.in(id).disconnectSockets(true)
  return result
 })
}