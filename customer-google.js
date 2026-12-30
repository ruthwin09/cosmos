import {OAuth2Client} from 'google-auth-library'
import {createHash,randomBytes} from 'node:crypto'
import {check,clean} from './catalog.js'
import {issue} from './auth.js'

const google=new OAuth2Client()
const digest=s=>createHash('sha256').update(s).digest('hex')

// Single Render instance. Restarting it invalidates outstanding two-minute codes.
export function customerGoogle(tx){
 const pending=new Map()
 function grant(claims,challenge){
  check(/^[0-9a-f]{64}$/.test(challenge)&&claims?.nonce===challenge,'Invalid sign-in request',401)
  check(claims.email_verified===true&&claims.email&&claims.sub,'Verified Google account required',401)
  const now=Date.now()
  for(const [id,item] of pending)if(item.until<=now)pending.delete(id)
  check(pending.size<2000,'Try again shortly',429)
  const code=randomBytes(32).toString('hex')
  pending.set(digest(code),{challenge,until:now+120000,id:'customer-google:'+clean(claims.sub,255),
    subject:clean(claims.sub,255),email:clean(claims.email,254),name:String(claims.name||claims.email).trim().slice(0,60)||'Customer'})
  return {code}
 }
 async function exchange({code,verifier,mobileRoles,ownerDesk}){
  const key=digest(clean(code,64)),item=pending.get(key)
  check(item?.until>Date.now()&&digest(clean(verifier,64))===item.challenge,'Sign-in expired. Please try again.',401)
  pending.delete(key)
  const user=await tx(async db=>{
   // Older customer-only apps cannot display staff sessions.
   if(mobileRoles===true){
    const staffMember=await db.get('users','google:'+item.email.toLowerCase())
    if(staffMember?.active&&staffMember.managed&&(staffMember.role==='driver'||(ownerDesk===true&&staffMember.role==='owner'))){
     check(!staffMember.subject||staffMember.subject===item.subject,'Google account mismatch. Contact your administrator.',403)
     if(!staffMember.subject){
      staffMember.subject=item.subject
      await db.put('users',staffMember)
     }
     return staffMember
    }
   }
   const existing=await db.get('users',item.id)
   if(existing){
    check(existing.active&&existing.role==='customer','Account inactive',403)
    return existing
   }
   const row={_id:item.id,email:item.email,name:item.name,active:true,role:'customer'}
   await db.put('users',row)
   return row
  })
  return issue(tx,user)
 }
 return {grant,exchange}
}
export function customerRoutes(route,tx){
 const {grant,exchange}=customerGoogle(tx)
 route('post','/api/auth/customer/google',null,async b=>{
  const audience=process.env.GOOGLE_CLIENT_ID
  check(audience,'Google sign-in unavailable',503)
  const ticket=await google.verifyIdToken({idToken:clean(b.credential,8192),audience}).catch(()=>null)
  return grant(ticket?.getPayload(),clean(b.challenge,64))
 })
 route('post','/api/auth/customer/exchange',null,exchange)
}
