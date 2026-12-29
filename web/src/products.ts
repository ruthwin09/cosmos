export function products(table:string[][]){
 const [header,...lines]=table
 if(!header||!lines.length)throw Error('No products in file')
 const keys=header.map(h=>h.trim().toLowerCase().replace(/[ -]/g,'_'))
 const seen=new Set<string>()
 return lines.map((values,i)=>{
  const b:Record<string,string>=Object.fromEntries(keys.map((k,j)=>[k,(values[j]||'').trim()]))
  const name=b.product_name||b.name,brand=b.brand,category=b.category||b.subcategory
  const variant=b.variant||[b.subcategory,b.size].filter(Boolean).join(' · ')||'Standard'
  const price=Math.round(Number((b.rupees||b.price||'').replace(/[₹,]/g,''))*100)
  const fail=(message:string)=>new Error('Row '+(i+2)+': '+message)
  let sku=b.sku?.toUpperCase()
  if(!sku){
   const link=URL.parse(b.title_href||b.product_url||'')
   const id=link?.searchParams.get('sku')
   const asin=link?.pathname.match(/\/dp\/([A-Z0-9]{10})(?:\/|$)/i)?.[1]
   if(link&&/^(www\.)?ulta\.com$/.test(link.hostname)&&id&&/^\d{6,9}$/.test(id))sku='ULTA-'+id
   else if(link&&/^(www\.)?amazon\.in$/.test(link.hostname)&&asin)sku='AMZ-IN-'+asin.toUpperCase()
   else{
    const identity=JSON.stringify([name,brand,variant,b.barcode]).toLowerCase()
    let hash=14695981039346656037n
    for(const ch of identity)hash=BigInt.asUintN(64,(hash^BigInt(ch.codePointAt(0)!))*1099511628211n)
    sku='CAT-'+hash.toString(16).toUpperCase()
   }
  }
  if(!/^[A-Z0-9_-]{1,48}$/.test(sku)||seen.has(sku))throw fail('Invalid or duplicate SKU '+sku)
  seen.add(sku)
  if(!name||name.length>400||!brand||brand.length>90||!category||category.length>90||variant.length>90||!Number.isSafeInteger(price)||price<1||price>10000000)throw fail('Check name, brand, category and price in rupees')
  const image=b.image||b.image_url||''
  if(image&&!/^https:\/\//.test(image))throw fail('Use HTTPS for images')
  const inventory=!!(b.stock||b.batch||b.expiry)
  if(inventory&&(!b.batch||!/^\d+$/.test(b.stock)||!/^\d{4}-\d\d-\d\d$/.test(b.expiry)))throw fail('Provide batch, stock and YYYY-MM-DD expiry together')
  return {sku,name,brand,variant,category,price,image,barcode:b.barcode||'',...(inventory?{stock:Number(b.stock),batch:b.batch,expiry:b.expiry}:{})}
 })
}
