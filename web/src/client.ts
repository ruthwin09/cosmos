export const host=import.meta.env.VITE_SERVER||''
export const money=(p:number)=>'₹'+(p/100).toLocaleString('en-IN',{minimumFractionDigits:2})
export const form=(e:React.FormEvent<HTMLFormElement>)=>{e.preventDefault();return Object.fromEntries(new FormData(e.currentTarget)) as Record<string,string>}
export async function api(path:string,body?:unknown,method=body?'POST':'GET'){
 const res=await fetch(host+'/api/'+path,{method,headers:{Authorization:'Bearer '+sessionStorage.token,'Content-Type':'application/json'},body:JSON.stringify(body)})
 const data=await res.json()
 if(res.status===401&&sessionStorage.token){sessionStorage.removeItem("token");location.reload()}
 if(!res.ok)throw Error(data.message||'Try again')
 return data
}