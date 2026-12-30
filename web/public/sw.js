// Keep prices, order state and private sessions network-only.
self.addEventListener('fetch',event=>{
 if(event.request.mode!=='navigate'||new URL(event.request.url).origin!==location.origin)return
 event.respondWith(fetch(event.request).catch(()=>new Response('<meta name="viewport" content="width=device-width"><title>COSMOS</title><main style="padding:12%;color:#611936"><h1>COSMOS</h1><p>Reconnect to check prices and orders.</p><button onclick="location.reload()">Try again</button></main>',{headers:{'Content-Type':'text/html'}})))
})
