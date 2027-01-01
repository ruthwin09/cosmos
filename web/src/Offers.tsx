import {useEffect,useState} from 'react'
import {api,money} from './client'
import './offers.css'

const blank={name:'',caption:'',theme:'berry',active:true,amount:'',products:[] as any[],_id:''}
export function Banner({deal,buy}:{deal:any,buy?:()=>void}){
 return <div className={'deal '+deal.theme}>
 <div className="dealPhotos">{deal.products.slice(0,3).map((p:any)=><span key={p.sku}>{p.image?<img src={p.image} alt=""/>:'✿'}</span>)}</div>
 <small>COMBO OFFER · SAVE {money(deal.regular-deal.price)}</small>
 <strong>{deal.name||'Your combo'}</strong>{deal.caption}
 <details><summary>{deal.products.length} products included</summary>{deal.products.map((p:any)=><div key={p.sku}>{p.qty} × {p.name} · {p.variant}</div>)}</details>
 <div className="dealPrice">{money(deal.price)} <s>{money(deal.regular)}</s></div>
 {buy&&<button type="button" onClick={buy}>Add combo to bag ＋</button>}
 </div>
}
export function Offers(){
 const [rows,set]=useState<any[]>([]),[d,edit]=useState(blank),[q,search]=useState(''),[hits,show]=useState<any[]>([]),[msg,tell]=useState(''),[busy,lock]=useState(false)
 const refresh=()=>api('manage-offers').then(set)
 useEffect(()=>{refresh().catch(e=>tell(e.message))},[])
 useEffect(()=>{
  let alive=true
  const timer=setTimeout(()=>api('stock?q='+encodeURIComponent(q.trim())).then(a=>{if(alive)show(a.filter((p:any)=>p.active))}).catch(e=>{if(alive)tell(e.message)}),250)
  return ()=>{alive=false;clearTimeout(timer)}
 },[q])
 const products=d.products,regular=products.reduce((n,p)=>n+p.price*p.qty,0),price=Math.round(Number(d.amount)*100)
 const valid=d.name.trim()&&products.length>=2&&price>0&&price<regular
 async function save(body:any){
  lock(true);tell('')
  try{await api('manage-offers',body);edit(blank);search('');await refresh();tell('Offers updated')}
  catch(e:any){tell(e.message)}finally{lock(false)}
 }
 return <div className="offerEditor">
 {rows.map(r=><section key={r._id}><b>{r.name} · {money(r.price)}</b><p>{!r.active?'Paused':r.stock?'Live on home page':'Hidden · check stock and prices'}</p>
 <button disabled={busy} onClick={()=>{edit({...r,products:r.products||[],amount:String(r.price/100)});tell('');document.getElementById('compose')?.scrollIntoView()}}>Edit</button>
 <button className="light" disabled={busy} onClick={()=>save({id:r._id,toggle:true})}>{r.active?'Pause':'Resume'}</button>
 <button className="light" disabled={busy} onClick={()=>{if(confirm('Remove '+r.name+'?'))save({id:r._id,remove:true})}}>Remove</button></section>)}
 <section id="compose"><h2>{d._id?'Edit combo':'Create a combo'}</h2>
 <label>Offer title<input maxLength={55} placeholder="Everyday glow duo" value={d.name} onChange={e=>edit({...d,name:e.target.value})}/></label>
 <label>Banner message<input maxLength={100} placeholder="Two essentials, one routine" value={d.caption} onChange={e=>edit({...d,caption:e.target.value})}/></label>
 <label>Banner colour<select value={d.theme} onChange={e=>edit({...d,theme:e.target.value})}>{['berry','plum','forest'].map(t=><option key={t}>{t}</option>)}</select></label>
 <h3>Choose 2–6 products</h3>
 {products.map(p=><div key={p.sku}><b>{p.name} · {p.variant}</b> {money(p.price)} ×
 <select aria-label={'Quantity for '+p.name} value={p.qty} onChange={e=>edit({...d,products:products.map(x=>x===p?{...x,qty:Number(e.target.value)}:x)})}>{Array.from({length:10},(_,i)=><option key={i}>{i+1}</option>)}</select>
 <button className="light" onClick={()=>edit({...d,products:products.filter(x=>x!==p)})}>Remove</button></div>)}
 <input type="search" aria-label="Search inventory" placeholder="Search inventory" value={q} onChange={e=>search(e.target.value)}/>
 <div style={{maxHeight:180,overflow:'auto'}}>{hits.map(p=><button className="light pick" key={p._id} disabled={!p.stock||products.length>=6||products.some(x=>x.sku===p._id)} onClick={()=>edit({...d,products:[...products,{...p,sku:p._id,qty:1}]})}>＋ {p.name} · {p.variant} · {money(p.price)} {!p.stock?'Sold out':''}</button>)}</div>
 <p>Regular total · {money(regular)}</p>
 <label>Combo price in ₹<input type="number" min="0.01" step="0.01" value={d.amount} onChange={e=>edit({...d,amount:e.target.value})}/></label>
 {valid?<Banner deal={{...d,regular,price}}/>:<p>Enter a title and a discounted price for your selection.</p>}
 <label><input type="checkbox" checked={d.active} onChange={e=>edit({...d,active:e.target.checked})}/> Show on home page while available</label>
 <button disabled={!valid||busy} onClick={()=>save({id:d._id,name:d.name,caption:d.caption,theme:d.theme,active:d.active,price,lines:products.map(({sku,qty})=>({sku,qty}))})}>{d.active?'Publish offer':'Save paused'}</button>
 {d._id&&<button className="light" onClick={()=>edit(blank)}>Cancel</button>}
 </section><p role="status">{msg}</p></div>
}
