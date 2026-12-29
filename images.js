import {clean,check} from './catalog.js'
const key=b=>[b.brand,b.name,b.variant].map(v=>String(v||'').trim().toLowerCase()).join('|')
export async function remember(db,p){
 if(!p.image)return
 const record={image:p.image,label:[p.brand,p.name,p.variant].join(' · '),identity:key(p),barcode:p.barcode||''}
 await db.put('photos',{...record,_id:'variant:'+key(p)})
 if(p.barcode)await db.put('photos',{...record,_id:'code:'+p.barcode})
}
export async function localPhoto(db,b){
 const code=typeof b.barcode==='string'?b.barcode.trim():''
 if(code){
  const match=await db.get('photos','code:'+code)
  if(match)return match
 }
 if(!b.name||!b.brand||!b.variant)return null
 const match=await db.get('photos','variant:'+key(b))
 return match&&(!code||!match.barcode||code===match.barcode)?match:null
}
export async function suggest(tx,b){
 const match=await tx(db=>localPhoto(db,b))
 if(match)return {...match,source:'Store catalogue'}
 if(!process.env.BEAUTY_FACTS_CONTACT||!/^\d{8,14}$/.test(b.barcode))return null
 const url='https://world.openbeautyfacts.org/api/v2/product/'+b.barcode+'.json?fields=code,product_name,brands,quantity,image_front_url'
 const result=await fetch(url,{signal:AbortSignal.timeout(4500),headers:{'User-Agent':'COSMOS/1.0 ('+process.env.BEAUTY_FACTS_CONTACT+')'}})
 if(!result.ok)return null
 const {product:p}=await result.json()
 if(!p||String(p.code)!==b.barcode||!/^https:\/\/images\.open(?:beauty|food)facts\.org\//.test(p.image_front_url))return null
 return {image:p.image_front_url,label:[p.brands,p.product_name,p.quantity].filter(Boolean).join(' · '),source:'Open Beauty Facts · verify rights and attribution before use'}
}
export async function importPhotos(db,rows){
 check(Array.isArray(rows)&&rows.length>0&&rows.length<=100,'Use batches of 1–100 photos')
 for(const b of rows){
  const image=clean(b.image,1000)
  check(/^https:\/\//.test(image),'HTTPS image required')
  await remember(db,{brand:clean(b.brand),name:clean(b.name,400),variant:clean(b.variant),barcode:b.barcode?clean(b.barcode,64):'',image})
 }
 return {count:rows.length}
}