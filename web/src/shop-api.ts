export type Product={_id:string,brand:string,name:string,image:string,variant:string,category:string,price:number,stock:number}
export type User={_id:string,name:string,role:string,email?:string,phone?:string,addresses:{street:string,pin:string}[],saved:string[]}
export type Store={open:boolean,areas:string[],minutes:number,fee:number,minimum:number,phone:string}
export const money=(n:number)=>'₹'+(n/100).toLocaleString('en-IN',{maximumFractionDigits:2})
export const clean=(s:string)=>s.replaceAll('�','·')
export const link=(p:Product)=>location.origin+'/p/'+encodeURIComponent(p._id)
export function whatsapp(p:Product){return 'https://wa.me/?text='+encodeURIComponent(clean(p.brand+' · '+p.name+' — '+p.variant)+'\n'+link(p))}
export async function api(path:string,body?:unknown,method=body?'POST':'GET'){
 const headers:Record<string,string>={'X-Cosmos-Shop':'1'}
 const token=sessionStorage.customerToken
 if(token)headers.Authorization='Bearer '+token
 if(body)headers['Content-Type']='application/json'
 const res=await fetch('/api/'+path,{method,headers,body:JSON.stringify(body),cache:'no-store'})
 if(res.status===401&&(token||localStorage.shopSignedIn)&&token===sessionStorage.customerToken&&!path.startsWith('auth/')){
   sessionStorage.removeItem('customerToken');localStorage.removeItem('shopSignedIn')
   window.dispatchEvent(new Event('expired'))
 }
 const data=await res.json().catch(()=>null)
 if(!res.ok||data===null)throw Error(data?.message||'Store unavailable. Please try again.')
 return data
}
export function readBag():Record<string,number>{
 try{return JSON.parse(localStorage.cosmosBag||'{}')}catch{return {}}
}
