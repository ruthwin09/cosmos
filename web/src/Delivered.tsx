import {useEffect,useState} from 'react'
import './delivered.css'

export function Delivered({rider=false}:{rider?:boolean}){
 const [visible,show]=useState(true)
 useEffect(()=>{const t=setTimeout(()=>show(false),3200);return ()=>clearTimeout(t)},[])
 if(!visible)return null
 return <div className={'deliveredToast'+(rider?' verified':'')} role="status">
 <svg width="54" height="54" viewBox="0 0 60 60" aria-hidden="true">
 {!rider&&<path d="M6 16L27 6L48 16V40L27 51L6 40Z M6 16L27 27L48 16M27 27V51M17 11L38 22" stroke="#ffe3cc" strokeWidth="3" fill="none"/>}
 <g transform={rider?'translate(30 30)':'translate(44 43) scale(.58)'}>
 <circle r="24" fill="white"/><path className="verifiedTick" d="M-12 0L-4 9L13 -9" stroke="#127650" strokeLinecap="round" strokeLinejoin="round" strokeWidth="5" fill="none"/></g></svg>
 <div><b>{rider?'Delivery confirmed':'Order delivered!'}</b><br/>{rider?'Delivery code verified':'Thank you for shopping with COSMOS'}</div></div>
}
