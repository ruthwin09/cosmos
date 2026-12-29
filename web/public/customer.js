const statusLine=document.querySelector('#status'), sign=document.querySelector('#sign')
const challenge=location.hash.slice(1)
history.replaceState(null,'',location.pathname)
async function start(){
 if(!/^[0-9a-f]{64}$/.test(challenge)) throw Error()
 const {clientId}=await (await fetch('/api/google-config')).json()
 if(!clientId)throw Error()
 google.accounts.id.initialize({client_id:clientId,nonce:challenge,callback:async({credential})=>{
  try{
   sign.hidden=true
   statusLine.textContent='Confirming your account…'
   const response=await fetch('/api/auth/customer/google',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({credential,challenge})})
   if(!response.ok)throw Error()
   const {code}=await response.json()
   const back=document.querySelector('#back')
   back.href='com.cosmosshop.cosmos://login?code='+encodeURIComponent(code)
   back.hidden=false
   statusLine.textContent='Account verified. Return to the app within two minutes to finish signing in.'
  }catch{failed()}
 }})
 google.accounts.id.renderButton(sign,{size:'large',text:'continue_with',shape:'pill'})
 statusLine.textContent='Choose your Google account. Approved delivery partners will open their rider dashboard.'
}
function failed(){statusLine.textContent='Close this page and try again from the COSMOS app.'}
start().catch(failed)
