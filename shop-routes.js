import {comboId,offers} from './offers.js'
import {readFile} from 'node:fs/promises'
import {available,check} from './catalog.js'

const escape=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
const valid=id=>typeof id==='string'&&/^[A-Z0-9_-]{1,48}$/.test(id)
function publicItem(p){
 const {_id,name,brand,category,variant,price,image}=p
 return {_id,name,brand,category,variant,price,image,stock:available(p)}
}
export function shopRoutes(app,route,tx){
 const find=async id=>valid(id)?tx(db=>db.get('items',id)):null
 route('get','/api/products/:id',null,async(_,u,q,id)=>{
  const p=await find(id)
  check(p?.active,'This product is no longer listed.',404)
  return publicItem(p)
 })
 route('post','/api/selection',null,async({ids})=>{
  check(Array.isArray(ids)&&ids.length<=200&&ids.every(id=>valid(id)||comboId(id)),'Invalid product selection')
  return tx(async db=>{
   const items=[]
   const deals=ids.some(comboId)?await offers(db):[]
   for(const id of new Set(ids)){
    if(comboId(id)){
     const p=deals.find(x=>x._id===id)
     if(p)items.push(p)
     continue
    }
    const item=await db.get('items',id)
    if(item?.active)items.push(publicItem(item))
   }
   return items
  })
 })
 app.get(['/admin','/delivery'],(req,res)=>res.sendFile('index.html',{root:'web/dist'}))
 app.get('/p/:sku',async(req,res,next)=>{
  try{
   const p=await find(req.params.sku)
   const html=await readFile('web/dist/index.html','utf8')
   res.set('Cache-Control','no-store')
   if(!p?.active)return res.status(404).type('html').send(html)
   const url='https://cosmos-store.onrender.com/p/'+p._id
   const title=escape([p.brand,p.name,p.variant].join(' · ').replaceAll('�','·'))
   const description=escape('₹'+(p.price/100).toLocaleString('en-IN')+' · '+(available(p)?'Cash on delivery in Davangere':'Currently sold out'))
   const meta=[
    '<title>'+title+' | COSMOS</title>',
    '<link rel="canonical" href="'+url+'">',
    '<meta property="og:title" content="'+title+'">',
    '<meta property="og:description" content="'+description+'">',
    '<meta property="og:url" content="'+url+'">',
    '<meta property="og:type" content="product">',
    p.image?'<meta property="og:image" content="'+escape(p.image)+'">':''
   ].join('')
   res.type('html').send(html.replace(/<title>.*?<\/title>/,()=>meta))
  }catch(e){next(e)}
 })
}
