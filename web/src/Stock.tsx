import {ownerBridge} from './client'
import {products} from './products'
import {useEffect,useState} from 'react'
import {api,form,money} from './client'
type Lot={id:string,expiry:string,qty:number,held:number}
type Item={_id:string,name:string,brand:string,variant:string,category:string,price:number,stock:number,soldOut:boolean,active:boolean,barcode?:string,lots:Lot[],image:string}
const shots=import.meta.glob('../../mobile/assets/*.jpg',{import:'default',eager:true}) as Record<string,string>
const files:Record<string,string>={'Velvet Lip Colour':'lip','Dew Serum':'serum','Satin Blush':'blush','Soft Kohl':'kohl','Petal Mist':'mist','Milk Cleanser':'cleanser','Gloss Lacquer':'lacquer','Silk Shampoo':'shampoo'}
function Thumbnail({item}:{item:Item}){
 const url=item.image||(item.brand==='COSMOS'&&shots['../../mobile/assets/'+files[item.name]+'.jpg'])
 const [failed,setFailed]=useState('')
 return url&&url!==failed?<img className="thumb" loading="lazy" src={url} alt={item.name} onError={()=>setFailed(url)}/>:<span className="thumb">{item.name.slice(0,1)}</span>
}
const columns=['sku','name','brand','variant','category','rupees','barcode','batch','stock','expiry','image']
function row(b:Record<string,string>){
 if(!b.batch&&!b.stock&&!b.expiry)return products([columns,columns.map(k=>b[k]||'')])[0]
 if(!b.sku||!b.name||!b.brand||!b.variant||!b.category||!(+b.rupees>0)||!b.batch||!/^\d+$/.test(b.stock)||!/^\d{4}-\d\d-\d\d$/.test(b.expiry))throw Error('Check SKU, product, price, batch, stock and YYYY-MM-DD expiry')
 return {...b,price:Math.round(+b.rupees*100),stock:Number(b.stock)}
}
async function preview(file:File){
 if(file.size>8000000)throw Error('Use files under 8 MB')
 let table:string[][]=[]
 if(file.name.toLowerCase().endsWith('.xlsx')){
  const {Workbook}=await import('exceljs')
  const book=new Workbook()
  const {readableWorkbook}=await import('./workbook')
  await book.xlsx.load(await readableWorkbook(await file.arrayBuffer()))
  book.worksheets[0].eachRow(r=>table.push(Array.from({length:book.worksheets[0].getRow(1).cellCount},(_,i)=>{
   const cell=r.getCell(i+1)
   return cell.value instanceof Date?cell.value.toISOString().slice(0,10):cell.text.trim()
  })))
 }else{
  const {default:csv}=await import('papaparse')
  const parsed=csv.parse<string[]>(await file.text(),{skipEmptyLines:'greedy',delimiter:','})
  if(parsed.errors.length)throw Error(parsed.errors[0].message)
  table=parsed.data
 }
 return products(table)
}
function ImageFields({item}:{item:Record<string,string>}){
 const [draft,set]=useState(item),[match,show]=useState<{image:string,label:string,source:string}|null>(null)
 const [hint,say]=useState('')
 useEffect(()=>{
  let current=true
  show(null);say('')
  if(draft.image||(!draft.barcode&&!(draft.brand&&draft.name&&draft.variant)))return
  const timer=setTimeout(async()=>{
   say('Looking for a matching image…')
   try{
    const result=await api('photos/match',{name:draft.name,variant:draft.variant,barcode:draft.barcode,brand:draft.brand})
    if(current){show(result);say(result?'Check packaging, shade and size before using this image.':'No image found. Enter a supplier image URL.')}
   }catch{if(current)say('Lookup unavailable. Enter an image URL.')}
  },450)
  return ()=>{current=false;clearTimeout(timer)}
 },[draft])
 return <><div className="grid">{columns.map(c=><label key={c}>{c} <input name={c} value={draft[c]||''} onChange={e=>{show(null);set({...draft,[c]:e.target.value})}} required={!['image','barcode','batch','stock','expiry'].includes(c)} type={c==='expiry'?'date':'text'}/></label>)}</div>
 {hint&&<p role="status">{hint}</p>}
 {(draft.image||match)&&<div className="product"><img className="thumb" referrerPolicy="no-referrer" src={draft.image||match?.image} alt="Check product"/>
 {match&&!draft.image&&<div><p>{match.label} · {match.source}</p><button type="button" onClick={()=>set({...draft,image:match.image})}>Use approved image</button></div>}</div>}</>
}
export function Stock(){
 const [options,setOptions]=useState<{category:string,sub?:string,label:string}[]>([]),[filter,select]=useState('')
 const [exact,scan]=useState(false)
 const [rows,setRows]=useState<Item[]>([]),[query,search]=useState(''),[page,go]=useState(0)
 const [message,say]=useState(''),[busy,lock]=useState(false),[version,reload]=useState(0)
 useEffect(()=>{api('stock/categories').then(setOptions).catch(e=>say(e.message))},[version])
 const [editing,edit]=useState<Record<string,string>|null>(null)
 useEffect(()=>{
  let active=true
  const timer=setTimeout(()=>api('stock?page='+page+'&'+filter+(exact?'&barcode=':'&q=')+encodeURIComponent(query.trim())).then(r=>{if(active)setRows(r)}).catch(e=>say(e.message)),250)
  return ()=>{active=false;clearTimeout(timer)}
 },[query,page,version,exact,filter])
 async function run(fn:()=>Promise<string>){
  lock(true);say('')
  try{say(await fn())}catch(e){say((e as Error).message)}finally{lock(false);reload(v=>v+1)}
 }
 return <><section><div className="row"><button onClick={()=>edit({})}>+ New SKU</button>
 <a onClick={e=>{if(ownerBridge()){e.preventDefault();ownerBridge().postMessage('csv:'+columns.join(',')+'\n')}}} download="cosmos.csv" href={'data:text/csv;charset=utf-8,'+encodeURIComponent(columns.join(',')+'\n')}>CSV template</a>

 <button disabled={busy} className="light" onClick={()=>run(async()=>{
  const {default:csv}=await import('papaparse')
  const records=[]
  for(let i=0;;i++){
   const batch:Item[]=await api('stock?export=1&page='+i)
   for(const p of batch)for(const lot of p.lots.length?p.lots:[{id:"",qty:"",expiry:"",held:""}])records.push([p._id,p.name,p.brand,p.variant,p.category,p.price/100,p.barcode||'',lot.id,lot.qty,lot.expiry,p.image,lot.held,p.active])
   say('Exporting '+records.length+' batches')
   if(batch.length<500)break
  }
  const result=csv.unparse([[...columns,'reserved','active'],...records],{escapeFormulae:true})
  if(ownerBridge()){ownerBridge().postMessage('csv:'+result);return 'Choose where to save your spreadsheet'}
  const link=document.createElement('a')
  link.href=URL.createObjectURL(new Blob([result],{type:'text/csv;charset=utf-8'}))
  link.download='cosmos-inventory.csv';link.click()
  setTimeout(()=>URL.revokeObjectURL(link.href),30000)
  return records.length+' batches exported'
 })}>Export stock</button>
 <label>Import products and photos (.csv or .xlsx)<input type="file" accept=".csv,.xlsx" disabled={busy} onChange={e=>{
  const file=e.target.files?.[0];e.target.value=''
  if(file)void run(async()=>{
   const list=await preview(file)
   const batches=list.filter(p=>p.stock!==undefined).length
   if(!confirm('Import '+list.length+' products with automatic photos? Prices are in INR. '+batches+' batch counts will be updated. Products without batches are in stock by default. Manual stock settings are kept. Confirm you can use the retailer photos.'))return 'Cancelled'
   let missing=0
   for(let i=0;i<list.length;i+=6){
    say('Matching photos and saving products · '+i+' of '+list.length)
    try{missing+=(await api('stock',{autoPhotos:true,rows:list.slice(i,i+6)})).missing}
    catch(e){throw Error(i+' rows confirmed. Check next batch. '+(e as Error).message)}
   }
   search('');go(0)
   return list.length+' products saved · '+missing+' without image URLs. Check thumbnails for unavailable photos.'
  })
 }}/></label></div>
 <p>Upload one file with product_name, brand, category and price in INR. Include title-href for Ulta or Amazon India photos, or an image URL. Without batch counts, products stay in stock until marked out of stock. Customers can order one per product per order.</p>
 {editing&&<form key={JSON.stringify(editing)} onSubmit={e=>{const data=form(e);void run(async()=>{await api('stock',{rows:[row(data)]});edit(null);return 'Saved'})}}>
 <ImageFields item={editing}/>
 <button disabled={busy}>Save product</button><button type="button" className="light" onClick={()=>edit(null)}>Close</button></form>}
 <p role="status">{message}</p>
 <label>Category<select value={filter} onChange={e=>{select(e.target.value);go(0)}}>
 <option value="">All categories</option>
 {options.map(o=>{const key=new URLSearchParams({category:o.category,sub:o.sub||''}).toString();return <option key={key} value={key}>{o.label}</option>})}
 </select></label>
 <label><input type="checkbox" checked={exact} onChange={e=>{scan(e.target.checked);go(0)}}/> Exact barcode lookup</label>
 <input placeholder="Scan barcode or search name, brand, shade, SKU" value={query} onChange={e=>{search(e.target.value);go(0)}}/></section>
 <nav><button disabled={!page} onClick={()=>go(page-1)}>Previous</button>{page+1}<button disabled={rows.length<32} onClick={()=>go(page+1)}>Next</button></nav>
 <div className="grid">{rows.map(p=><section key={p._id}>
 <div className="product"><Thumbnail item={p}/><div><small>{p.brand} / {p._id} {p.barcode&&'· '+p.barcode}</small><h2>{p.name}</h2><span>{p.variant} · {p.category}</span></div></div>
 <div className="row"><b>{money(p.price)}</b><em className={!p.stock||(p.lots.length>0&&p.stock<=5)?'low':''}>{!p.active?'Hidden':p.stock===0?'Out of stock':!p.lots.length?'In stock':(p.stock<=5?'Low · ':'')+p.stock+' available'}</em></div>
 <button disabled={busy||(!p.soldOut&&!p.stock)} className="light" onClick={()=>run(async()=>{
  const result=await api('stock/availability',{sku:p._id,soldOut:!p.soldOut})
  return p.name+(result.soldOut?' marked out of stock':' returned to normal availability')
 })}>{p.soldOut?(p.lots.length?'Resume stock tracking':'Mark in stock'):'Mark out of stock'}</button>
 {!p.lots.length&&<button className="light" onClick={()=>{edit({sku:p._id,name:p.name,brand:p.brand,category:p.category,variant:p.variant,rupees:String(p.price/100),barcode:p.barcode||"",image:p.image});window.scrollTo(0,0)}}>Add batch details</button>}
 {p.lots.map(l=><p key={l.id}>{l.id} · {l.qty} units · {l.held} held · {Math.ceil((Date.parse(l.expiry)-Date.now())/86400000)<=30?'⚠ ':''}{l.expiry} <button className="light" onClick={()=>{edit({sku:p._id,name:p.name,brand:p.brand,category:p.category,variant:p.variant,rupees:String(p.price/100),barcode:p.barcode||'',batch:l.id,stock:String(l.qty),expiry:l.expiry,image:p.image});window.scrollTo(0,0)}}>Edit</button></p>)}
 <div className="row"><button disabled={busy||!p.active||!p.stock||!p.lots.length} onClick={()=>{const qty=Number(prompt('Quantity sold at counter','1'));if(qty)void run(async()=>{const r=await api('offline',{sku:p._id,qty});return 'Stock reduced · '+money(r.amount)})}}>Counter sale</button>
 <button className="light" disabled={busy} onClick={()=>run(async()=>{await api('stock',{rows:[{...p,sku:p._id,active:!p.active,stock:undefined}]});return 'Availability updated'})}>{p.active?'Hide':'Publish'}</button></div></section>)}</div></>
}
export function Settings(){
 const [data,set]=useState<Record<string,any>>(),[message,say]=useState('')
 useEffect(()=>{api('store').then(set).catch(e=>say(e.message))},[])
 return <section>{message}{data&&<form onSubmit={e=>{const b=form(e);api('store',{open:!!b.open,phone:b.phone,areas:b.areas.split(',').map(v=>v.trim()),minimum:Math.round(+b.minimum*100),fee:Math.round(+b.fee*100),minutes:Number(b.minutes)},'PUT').then(()=>say('Store updated')).catch(e=>say(e.message))}}>
 <label><input type="checkbox" name="open" defaultChecked={data.open}/> Accept orders</label>
 <label>Support phone<input name="phone" defaultValue={data.phone} required/></label>
 <label>Delivery PIN codes, comma separated<input name="areas" defaultValue={data.areas.join(', ')} required/></label>
 {['minimum','fee','minutes'].map(k=><label key={k}>{k} {k!=='minutes'?'(₹)':''}<input type="number" required min="0" step={k==='minutes'?1:0.01} name={k} defaultValue={k==='minutes'?data[k]:data[k]/100}/></label>)}
 <button>Save settings</button></form>}</section>
}