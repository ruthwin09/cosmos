import {scrypt,randomBytes,timingSafeEqual,createHash} from 'node:crypto'
import {promisify} from 'node:util'
import {check,clean} from './catalog.js'
const derive=promisify(scrypt)
const random=()=>randomBytes(32).toString('hex')
const digest=s=>createHash('sha256').update(s).digest('hex')
export const profile=({_id,email,phone,name,role,active,addresses=[],saved=[]})=>({_id,email,phone,name,role,active,addresses,saved})
export async function register(tx,b,role='customer'){
 const phone=clean(b.phone,10),name=clean(b.name,60),salt=random()
 check(/^\d{10}$/.test(phone)&&typeof b.password==='string'&&b.password.trim().length>=8&&b.password.length<=100,'Use 10 digits and an 8–100 character password')
 const hash=(await derive(clean(b.password,100),salt,64)).toString('hex')
 return tx(async db=>{
  check(!await db.get('users',phone),'Phone already registered',409)
  const user={_id:phone,name,phone,salt,hash,role,active:true}
  await db.put('users',user)
  return profile(user)
 })
}
export async function login(tx,b){
 const user=await tx(db=>db.get('users',clean(b.phone,10)))
 check(!user?.managed&&!(process.env.NODE_ENV==='production'&&['owner','driver'].includes(user?.role)),'Use an authorised Google account',403)
 const hash=await derive(clean(b.password,100),user?.salt||random(),64)
 check(user?.active&&timingSafeEqual(hash,Buffer.from(user.hash,'hex')),'Incorrect sign-in details',401)
 return issue(tx,user)
}
export async function issue(tx,user){
 const token=random()
 await tx(db=>db.put('sessions',{_id:digest(token),user:user._id,version:user.version||0,until:user.role==='customer'?null:Date.now()+86400000*7}))
 return {token,user:profile(user)}
}
export async function session(tx,token){
 check(typeof token==='string'&&token.length===64,'Please sign in',401)
 return tx(async db=>{
  const s=await db.get('sessions',digest(token))
  check(s&&(s.until===null||s.until>Date.now()),'Please sign in again',401)
  const user=await db.get('users',s.user)
  check(!(process.env.NODE_ENV==='production'&&['owner','driver'].includes(user?.role)&&!user.managed)&&user?.active&&(s.version||0)===(user.version||0),'Account inactive',401)
  if(user.role==='admin'&&process.env.ADMIN_GOOGLE_EMAIL)check(user.email===process.env.ADMIN_GOOGLE_EMAIL.trim().toLowerCase(),'Admin account disabled',401)
  // Migrate still-valid phone and Google customer sessions, never staff sessions.
  if(user.role==='customer'&&s.until!==null)await db.put('sessions',{...s,until:null})
  check(user.role==='customer'||s.until!==null,'Please sign in again',401)
  return profile(user)
 })
}
export const logout=(tx,token)=>tx(db=>db.put('sessions',{_id:digest(token),until:0}))
