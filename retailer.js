import {check} from './catalog.js'

// Only request a fixed retailer endpoint. Never fetch the URL supplied in a sheet.
export async function retailerImage(sku, request=fetch){
 const ulta=/^ULTA-(\d{6,9})$/.exec(sku)
 if(ulta)return 'https://media.ulta.com/i/ulta/'+ulta[1]+'?w=640&h=640&fmt=jpg'
 const amazon=/^AMZ-IN-([A-Z0-9]{10})$/.exec(sku)
 if(!amazon)return ''
 try{
  const page=await request('https://www.amazon.in/dp/'+amazon[1],{redirect:'error',signal:AbortSignal.timeout(5000)})
  if(!page.ok)return ''
  let html=''
  const decoder=new TextDecoder()
  for await(const chunk of page.body){
   html+=decoder.decode(chunk,{stream:true})
   if(html.length>2000000||html.includes('id="landingImage"')&&html.split('id="landingImage"')[1].includes('>'))break
  }
  const tag=html.match(/<img\b[^>]*\bid=["']landingImage["'][^>]*>/i)?.[0]||''
  return tag.match(/\s(?:data-old-hires|src)=["'](https:\/\/(?:m\.media-amazon\.com|images-(?:na|eu)\.ssl-images-amazon\.com)\/images\/I\/[\w.%+-]+\.(?:jpg|png))["']/i)?.[1]||''
 }catch{return ''}
}

export async function resolvePhotos(tx,rows){
 check(Array.isArray(rows)&&rows.length>0&&rows.length<=6,'Send 1-6 products')
 const ids=rows.map(r=>String(r.sku||'').toUpperCase())
 const existing=await tx(async db=>{
  const photos=[]
  for(const id of ids)photos.push((await db.get('items',id))?.image)
  return photos
 })
 return Promise.all(rows.map(async(r,i)=>r.image||existing[i]?'':retailerImage(ids[i])))
}
