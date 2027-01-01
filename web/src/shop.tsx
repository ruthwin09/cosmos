import {Banner} from './Offers'
import {useEffect,useRef,useState,type ReactNode} from 'react'
import {createRoot} from 'react-dom/client'
import {Search,ShoppingBag,Heart,UserRound,MapPin,Plus,Minus,X,ArrowRight,MessageCircle,Copy,Truck,ArrowLeft,Package,Trash2,Download,SlidersHorizontal} from 'lucide-react'
import {api,readBag,whatsapp,link,clean,money,type Product,type Store,type User} from './shop-api'
import SignIn from './SignIn'
import {Checkout,Orders} from './Checkout'
import './shop.css'

const views={login:'Welcome to COSMOS',saved:'Wishlist',cart:'Shopping bag',checkout:'Delivery details',orders:'Your orders',account:'Your account',area:'Delivery in Davangere'}
type View=keyof typeof views
const pathSku=()=>location.pathname.split('/')[1]==='p'?location.pathname.split('/')[2]:''
function Sheet({children,title,close}:{children:ReactNode,title:string,close:()=>void}){
 const dialog=useRef<HTMLDialogElement>(null)
 useEffect(()=>{const el=dialog.current!;el.showModal();return ()=>el.close()},[])
 return <dialog aria-label={title} ref={dialog} onCancel={close} onClick={e=>{if(e.target===dialog.current)close()}}>
 <div className="sheet"><header className="between"><h2>{title}</h2><button aria-label="Close" onClick={close}><X/></button></header>{children}</div></dialog>
}
function Photo({p}:{p:Product}){
 const [broken,fail]=useState(false)
 return <div className="photo">{p.image&&!broken?<img alt={p.name} loading="lazy" src={p.image} onError={()=>fail(true)}/>:<span>{p.brand.slice(0,1)}<small>{p.brand}</small></span>}</div>
}
function Share({p,short=false}:{p:Product,short?:boolean}){
 return <a className="wa" title="Share on WhatsApp" aria-label={'Share '+p.name+' '+p.variant+' on WhatsApp'} href={whatsapp(p)} target="_blank" rel="noreferrer"><MessageCircle/>{!short&&'Share on WhatsApp'}</a>
}
function Shop(){
 const [user,profile]=useState<User>(),[view,open]=useState<View>(),[after,redirect]=useState<View>('account')
 const [store,settings]=useState<Store>(),[cats,categories]=useState<{category:string,label:string,sub?:string}[]>([])
 const [cat,choose]=useState(''),[query,search]=useState(''),[sort,sortBy]=useState(''),[page,go]=useState(0)
 const [rows,products]=useState<Product[]>([]),[more,hasMore]=useState(false),[loading,wait]=useState(true)
 const [sku,select]=useState(pathSku),[detail,show]=useState<Product|null>(),[bag,cart]=useState(readBag)
 const [selection,setSelection]=useState<Product[]>(),[notice,say]=useState(''),[problem,error]=useState(''),[refresh,reload]=useState(0)
 const [install,prompt]=useState<any>(null),[saving,lock]=useState(false)
 const savingIds=user?.saved||[],ids=view==='saved'?savingIds:Object.keys(bag),count=Object.values(bag).reduce((s,n)=>s+n,0)
 const items=(selection||[]).filter(p=>bag[p._id]).map(p=>({sku:p._id,qty:bag[p._id],price:p.price}))
 const sum=items.reduce((s,i)=>s+i.price*i.qty,0)
 const total=sum+(store?.fee||0)
 const saved=(p:Product)=>savingIds.includes(p._id)
 function login(next:View){redirect(next);open('login')}
 function visit(tab:View){if(!user&&['account','orders','saved','checkout'].includes(tab))login(tab);else open(tab)}
 function browse(c=''){search('');choose(c);go(0);navigate('')}
 function navigate(id:string){
  if(id&&!sku)go(0);if(id!==sku)history.pushState(null,'',id?'/p/'+id:'/')
  select(id);show(undefined);open(undefined);window.scrollTo({top:0})
 }
 function qty(p:Product,n:number){
  if((n>p.stock&&n>(bag[p._id]||0))||n>999){say('No more available');return}
  if(n>0&&!bag[p._id]&&count&&Object.keys(bag).length>=60){say('Bag limit is 60 products');return}
  const next={...bag};if(n>0)next[p._id]=n;else delete next[p._id]
  cart(next)
 }
 function add(p:Product){const n=(bag[p._id]||0)+1;if(n<=p.stock)say('Added to your bag');qty(p,n)}
 async function toggle(p:Product){
  if(!user)return login('saved')
  lock(true)
  try{const ids=saved(p)?savingIds.filter(id=>id!==p._id):[p._id,...savingIds]
   profile(await api('me',{saved:ids},'PUT'))
  }catch(e){say((e as Error).message)}finally{lock(false)}
 }
 const heart=(p:Product)=><button disabled={saving} aria-pressed={saved(p)} aria-label={saved(p)?'Remove from wishlist':'Save to wishlist'} onClick={()=>toggle(p)}><Heart fill={saved(p)?'currentColor':'none'}/></button>
 useEffect(()=>{
  const back=()=>{select(pathSku());show(undefined);open(undefined)}
  const expired=()=>{profile(undefined);open(undefined);say('Session expired. Please sign in again.')}
  const installable=(e:Event)=>{e.preventDefault();prompt(e)}
  window.addEventListener('popstate',back);window.addEventListener('expired',expired);window.addEventListener('beforeinstallprompt',installable)
  if(localStorage.shopSignedIn||sessionStorage.customerToken)api('me').then(profile).catch(e=>say(e.message))
  return ()=>{window.removeEventListener('popstate',back);window.removeEventListener('expired',expired);window.removeEventListener('beforeinstallprompt',installable)}
 },[])
 useEffect(()=>{if(notice){const t=setTimeout(()=>say(''),2900);return ()=>clearTimeout(t)}},[notice])
 useEffect(()=>{localStorage.cosmosBag=JSON.stringify(bag)},[bag])
 useEffect(()=>{api('store').then(settings).catch(e=>say(e.message));api('categories').then(categories).catch(e=>say(e.message))},[refresh])
 useEffect(()=>{
  let active=true
  error('');wait(true)
  const timer=setTimeout(async()=>{
   try{
    if(sku){
     const p:Product=await api('products/'+encodeURIComponent(sku))
     if(active){show(p);document.title=clean(p.name)+' | COSMOS'}
    }else{
     document.title='COSMOS · Beauty in Davangere'
     const params=new URLSearchParams({q:query.trim(),category:cat,sort,page:String(page)})
     const result:Product[]=await api('products?'+params)
     if(active){products(prev=>page?[...prev,...result]:result);hasMore(result.length===32)}
    }
   }catch(e){if(active){error((e as Error).message);if(sku)show(null)}}
   finally{if(active)wait(false)}
  },query&&!sku?230:0)
  return ()=>{active=false;clearTimeout(timer)}
 },[query,cat,sort,page,sku,refresh])
 const idsKey=JSON.stringify(ids)
 const [deals,setDeals]=useState<Product[]>([])
 useEffect(()=>{api('offers').then(setDeals).catch(()=>setDeals([]))},[refresh])
 const listView=view==='saved'||view==='cart'||view==='checkout'
 useEffect(()=>{
  if(!listView)return
  let active=true
  setSelection(undefined)
  if(view==='cart')api('store').then(settings).catch(e=>say(e.message))
  if(!ids.length)setSelection([])
  else api('selection',{ids}).then(r=>{if(active)setSelection(r)}).catch(e=>{if(active){say(e.message);setSelection([])}})
  return ()=>{active=false}
 },[listView,idsKey,refresh])
 function card(p:Product){
  return <article className="card" key={p._id}>
   <a href={'/p/'+p._id} onClick={e=>{if(e.metaKey||e.ctrlKey||e.shiftKey)return;e.preventDefault();navigate(p._id)}}>
    <Photo p={p}/><b className="brand">{p.brand}</b><h3>{clean(p.name)}</h3><small>{clean(p.variant)}</small>
   </a>
   <div className="fav">{heart(p)}</div>
   <div className="between price"><strong>{money(p.price)}</strong><Share p={p} short/>
    <button className="add" disabled={!p.stock} onClick={()=>add(p)}>{p.stock?<><Plus/> Add</>:'Sold out'}</button></div>
  </article>
 }
 const valid=selection&&items.length===Object.keys(bag).length&&selection.every(p=>bag[p._id]<=p.stock)
 return <>
 <div className="strip"><Truck size={16}/>{store?.open===false?'Ordering is paused · Browse the collection':'COD or UPI in Davangere'}{store?.open&&'   ·   '+store.minutes+' min estimated delivery'}</div>
 <header className="top wrap">
  <a href="/" className="logo">COSMOS</a>
  <button className="city" onClick={()=>open('area')}><MapPin/> Davangere</button>
  <label className="search"><Search/><input aria-label="Search products" placeholder="Search for products, brands and shades" maxLength={50} value={query} onChange={e=>{if(sku)navigate('');go(0);search(e.target.value)}}/>{query&&<button aria-label="Clear search" onClick={()=>{go(0);search('')}}><X/></button>}</label>
  <button aria-label="Wishlist" onClick={()=>visit('saved')}><Heart/></button>
  <button aria-label="Account" onClick={()=>visit('account')}><UserRound/><span>{user?user.name.split(' ')[0]:'Sign in'}</span></button>
  <button aria-label="Shopping bag" className="bag" onClick={()=>open('cart')}><ShoppingBag/><b>{count}</b></button>
 </header>
 <nav className="wrap"><button className={!cat&&!sku?'active':''} onClick={()=>browse()}>All beauty</button>{cats.filter(c=>!c.sub).map(c=><button key={c.category} className={cat===c.category&&!sku?'active':''} onClick={()=>browse(c.category)}>{c.label}</button>)}<button onClick={()=>visit('orders')}><Package/> My orders</button></nav>
 <main className="wrap">
 {sku?<><button className="back" onClick={()=>browse()}><ArrowLeft/> Shop all beauty</button>
 {detail&&<section className="detail"><Photo key={sku} p={detail}/><div>
  <div className="between"><b className="brand">{detail.brand}</b>{heart(detail)}</div>
  <h1>{clean(detail.name)}</h1><p>{clean(detail.variant)}</p>
  <h2>{money(detail.price)}</h2><p>{detail.stock?'In stock':'Out of stock'} · COD or UPI</p>
  <button className="primary" disabled={!detail.stock} onClick={()=>{add(detail);open('cart')}}><ShoppingBag/> Add to bag</button>
  <div className="row share"><Share p={detail}/><button onClick={async()=>{try{await navigator.clipboard.writeText(link(detail));say('Link copied')}catch{window.prompt('Copy product link',link(detail))}}}><Copy/> Copy link</button></div>
  <button onClick={()=>open('area')}><MapPin/> Check delivery PIN codes</button>
 </div></section>}</>:<>
 {!query&&!cat&&deals.length>0&&<div className="dealRail">{deals.map(p=><Banner key={p._id} deal={p} buy={()=>add(p)}/>)}</div>}
 {!query&&!cat&&!deals.length&&<section className="hero"><div><small>THE COSMOS EDIT</small><h1>Beauty, <i>delivered.</i></h1>
 <p>Fragrance, skincare and everyday favourites from your local store.</p><button onClick={()=>document.getElementById('collection')?.scrollIntoView({behavior:'smooth'})}>Shop the collection <ArrowRight/></button></div></section>}
 <div className="between collection" id="collection"><h2>{query?'Search results':cat||'Shop all beauty'}</h2>
 <label><SlidersHorizontal/><select aria-label="Sort by" value={sort} onChange={e=>{sortBy(e.target.value);go(0)}}><option value="">Featured</option><option value="low">Price: low to high</option><option value="high">Price: high to low</option></select></label></div>
 {(!loading||page>0)&&<section className="grid">{rows.map(card)}</section>}
 {!rows.length&&!loading&&!problem&&<p>No matches. <button onClick={()=>browse()}>Clear filters</button></p>}
 {more&&!loading&&!problem&&<button className="next" onClick={()=>go(page+1)}>Show more <Plus/></button>}
 </>}
 {loading&&<p role="status">Loading beauty essentials…</p>}{problem&&<p role="alert">{problem} <button onClick={()=>{go(0);reload(refresh+1)}}>Retry</button></p>}
 </main>
 <footer className="wrap"><b>COSMOS</b><button onClick={()=>open('area')}>Delivery & support</button>{install&&<button onClick={()=>install.prompt()}><Download/> Install app</button>}<a href="/admin">Staff access</a><a href="/delivery">Rider access</a></footer>
 {notice&&!view&&<div className="toast" role="status">{notice}</div>}
 {view&&<Sheet key={view} title={views[view]} close={()=>open(undefined)}>
 {notice&&<p role="status">{notice}</p>}
 {view==='area'&&store&&<><p>{store.open?'Accepting orders':'Orders paused'} · {store.minutes} min estimate</p><p>Minimum order {money(store.minimum)} · Delivery {money(store.fee)}</p><h3>Delivery PIN codes</h3><p>{store.areas.join(', ')}</p>{store.phone&&<a href={'tel:'+store.phone}>Call the store</a>}</>}
 {view==='login'&&<SignIn done={u=>{profile(u);open(after)}}/>}
 {view==='account'&&user&&<><h3>{user.name}</h3><p>{user.email||user.phone}</p>{user.addresses.map((a,i)=><p key={i}>{a.street} · {a.pin}</p>)}<div className="stack"><button onClick={()=>open('orders')}><Package/> My orders</button><button onClick={()=>open('saved')}><Heart/> Wishlist</button><button onClick={async()=>{try{await api('logout',{})}catch{say('Could not sign out. Check your connection and retry.');return}localStorage.removeItem('shopSignedIn');sessionStorage.removeItem('customerToken');profile(undefined);cart({});open(undefined)}}>Sign out</button></div></>}
 {view==='orders'&&<Orders/>}
 {listView&&!selection&&<p>Checking availability…</p>}
 {view==='saved'&&selection&&<>{selection.length?<section className="grid">{selection.map(card)}</section>:<p>Tap the heart on a product to save it here.</p>}</>}
 {view==='cart'&&selection&&<>{!count?<p>Your bag is empty.</p>:<>
 {ids.map(id=>{const p=selection.find(i=>i._id===id)
 if(!p)return <button key={id} onClick={()=>{const next={...bag};delete next[id];cart(next)}}>Remove unavailable item {id}</button>
 return <div key={id} className="line"><Photo p={p}/><div><b>{clean(p.name)}</b><p>{clean(p.variant)} · {money(p.price)}</p>
 {bag[id]>p.stock&&<p role="alert">Insufficient stock</p>}
 <div className="row"><button aria-label="Decrease quantity" onClick={()=>qty(p,bag[id]-1)}><Minus/></button>{bag[id]}<button disabled={bag[id]>=p.stock} aria-label="Increase quantity" onClick={()=>qty(p,bag[id]+1)}><Plus/></button>
 <button aria-label="Remove product" onClick={()=>qty(p,0)}><Trash2/></button></div></div></div>})}
 {store&&<><p className="between">Subtotal <b>{money(sum)}</b></p><p className="between">Delivery <b>{money(store.fee)}</b></p><h3 className="between">Total <span>{money(total)}</span></h3>
 <button className="primary" disabled={!valid||!store.open||sum<store.minimum} onClick={()=>visit('checkout')}>{!store.open?'Orders paused':sum<store.minimum?'Minimum order '+money(store.minimum):user?'Checkout':'Sign in to checkout'} <ArrowRight/></button></>}
 </>}</>}
 {view==='checkout'&&selection&&store&&user&&<><button onClick={()=>open('cart')}><ArrowLeft/> Back to bag</button>{valid&&count>0?<Checkout user={user} store={store} items={items} total={total} update={profile} done={()=>{cart({});open('orders');say('Order placed');go(0);reload(refresh+1)}}/>:<p>Please review your bag.</p>}</>}
 </Sheet>}</>
}
createRoot(document.getElementById('root')!).render(<Shop/>)
