import {randomUUID} from 'node:crypto'
export function check(ok,message='Invalid request',code=400){
 if(!ok)throw Object.assign(new Error(message),{codeHTTP:code})
}
export const today=()=>new Date(Date.now()+19800000).toISOString().slice(0,10)
// Uncounted catalogue items stay available until staff pause sales.
// The numeric stock field also acts as the purchase limit for older clients.
export const available=p=>p.soldOut?0:!p.lots.length?1:p.lots.reduce((n,b)=>n+(b.expiry>=today()?b.qty-b.held:0),0)
export const clean=(s,max=90)=>{check(typeof s==='string'&&s.trim()&&s.length<=max,'Missing or invalid text');return s.trim()}
export const number=(n,min=0,max=10000000)=>{check(Number.isSafeInteger(n)&&n>=min&&n<=max,'Invalid amount or quantity');return n}
export async function saveItem(db,input,actor){
 const sku=clean(input.sku,48).toUpperCase()
 check(/^[A-Z0-9_-]+$/.test(sku),'Invalid SKU')
 const prior=await db.get('items',sku)
 const {name,brand,category,variant,price,stock,expiry,batch,image,barcode,active}=input
 const row={_id:sku,name:clean(name,400),brand:clean(brand),category:clean(category),variant:clean(variant),price:number(price,1),active:active??prior?.active??true,soldOut:prior?.soldOut??false,lots:prior?.lots||[],image:image||prior?.image||''}
 check(typeof row.active==='boolean'&&(!row.image||/^https:\/\//.test(clean(row.image,1000))),'Invalid image URL or availability')
 if(barcode||prior?.barcode){
  row.barcode=clean(barcode||prior.barcode,64)
  const [found]=await db.list('items',{barcode:row.barcode},1)
  check(!found||found._id===sku,'Duplicate barcode')
 }
 if(stock!==undefined){
  check(/^\d{4}-\d\d-\d\d$/.test(expiry)&&Number.isFinite(Date.parse(expiry))&&new Date(expiry).toISOString().startsWith(expiry),'Invalid expiry date')
  const id=clean(batch,48), lot=row.lots.find(b=>b.id===id)
  check(number(stock)>=(lot?.held||0),'Stock already reserved')
  check(!lot?.held||lot.expiry===expiry,'Reserved batch cannot change expiry')
  row.lots=row.lots.filter(b=>b.id!==id).concat({id,qty:stock,held:lot?.held||0,expiry}).sort((a,b)=>a.expiry.localeCompare(b.expiry))
  await movement(db,sku,stock-(lot?.qty||0),actor,'adjust '+id)
 }
 row.search=[sku,brand,name,category,variant,barcode].join(' ').toLowerCase()
 await db.put('items',row)
 return sku
}
export async function movement(db,sku,delta,actor,reason){
 await db.put('movements',{_id:randomUUID(),at:Date.now(),sku,delta,actor,reason})
}
export function allocate(item,qty,offline=false){
 check(item?.active&&available(item)>=number(qty,1,999),'Insufficient stock',409)
 const parts=[]
 for(const b of item.lots){
  if(b.expiry<today())continue
  const n=Math.min(qty,b.qty-b.held)
  if(n){if(offline)b.qty-=n;else b.held+=n;parts.push({id:b.id,n});qty-=n}
  if(!qty)break
 }
 return parts
}
const labels={bodywash:'Body Wash',perfume:'Perfume',sunscreen:'Sunscreen',moisturizer:'Moisturizer'}
export async function categories(db,admin){
 const choices=new Map()
 for(const {category,variant} of await db.categories(admin)){
  const label=category.replace(/\b\w/g,c=>c.toUpperCase())
  choices.set(category,{category,label})
  const sub=variant.toLowerCase()
  if(Object.hasOwn(labels,sub)&&sub!==category.toLowerCase()){
   choices.set(category+'\0'+sub,{category,sub,label:label+' / '+labels[sub]})
  }
 }
 return [...choices.values()].sort((a,b)=>a.label.localeCompare(b.label))
}
export async function catalogue(db,q,admin){
 const filter=admin?{}:{active:true}
 if(q.category)filter.category=clean(q.category)
 if(q.sub){
  check(typeof q.sub==='string'&&Object.hasOwn(labels,q.sub),'Invalid subcategory')
  filter.variant=new RegExp('^'+q.sub+'( · |$)','i')
 }
 if(q.barcode)filter.barcode=clean(q.barcode)
 if(q.q)filter.search=new RegExp(clean(q.q,50).toLowerCase().replace(/[^a-z0-9 ]/g,'\\$&'))
 const order=q.sort==='low'?1:q.sort==='high'?-1:0
 const rows=await db.list('items',filter,admin&&q.export==='1'?500:32,number(Number(q.page||0))*(admin&&q.export==='1'?500:32),order)
 return rows.map(({lots,search,...item})=>({...item,stock:available({...item,lots}),manualStock:!lots.length,...(admin?{lots}:{})}))
}
