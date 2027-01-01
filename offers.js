import {randomUUID} from 'node:crypto'
import {check,clean,number,available} from './catalog.js'

export const comboId=id=>typeof id==='string'&&/^combo:[a-f0-9-]{36}$/.test(id)
const list=async db=>(await db.get('settings','offers'))?.rows||[]
async function hydrate(db,row,cache){
 let regular=0,stock=999
 const products=[]
 for(const {sku,qty} of row.lines){
  if(!cache.has(sku))cache.set(sku,await db.get('items',sku))
  const p=cache.get(sku)
  if(!p?.active)return null
  regular+=qty*p.price
  stock=Math.min(stock,Math.floor(available(p)/qty))
  products.push({sku,qty,name:p.name,variant:p.variant,image:p.image,price:p.price})
 }
 const variant=products.map(p=>p.qty+' × '+p.name+' · '+p.variant).join(' + ')
 return {...row,products,regular,stock:regular>row.price?stock:0,variant,category:'Offers',brand:'COSMOS',image:products[0].image}
}
export async function offers(db,staff=false){
 const result=[],cache=new Map()
 for(const row of await list(db)){
  if(!staff&&!row.active)continue
  const p=await hydrate(db,row,cache)
  if(p?.stock)result.push(p)
  else if(staff)result.push(p||{...row,stock:0})
 }
 return result
}
export function offerRoutes(route,tx){
 route('get','/api/offers',null,()=>tx(db=>offers(db)))
 route('get','/api/manage-offers','store',()=>tx(db=>offers(db,true)))
 route('post','/api/manage-offers','store',b=>tx(async db=>{
  const rows=await list(db)
  const i=rows.findIndex(x=>x._id===b.id)
  check(!b.id||i>=0,'Offer changed. Refresh and try again.',409)
  if(b.remove===true){
   check(i>=0)
   rows.splice(i,1)
  }else if(b.toggle===true){
   check(i>=0)
   rows[i].active=!rows[i].active
  }else{
   check(i>=0||rows.length<12,'Remove an offer first (12 maximum)')
   check(Array.isArray(b.lines)&&b.lines.length>=2&&b.lines.length<=6,'Choose 2–6 products')
   const lines=b.lines.map(l=>({sku:clean(l.sku,48),qty:number(l.qty,1,10)}))
   check(new Set(lines.map(l=>l.sku)).size===lines.length,'Choose different products')
   const row={_id:'combo:'+randomUUID(),name:clean(b.name,55),caption:String(b.caption||'').trim().slice(0,100),theme:['berry','forest','plum'].includes(b.theme)?b.theme:'berry',price:number(b.price,1),active:b.active===true,lines}
   const p=await hydrate(db,row,new Map())
   check(p&&p.regular>row.price,'Use active products and a price below their combined value')
   if(i>=0)rows.splice(i,1)
   rows.unshift(row)
  }
  await db.put('settings',{_id:'offers',rows})
  return {ok:true}
 }))
}
