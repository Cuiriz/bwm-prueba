/* BWM · © AECS · Siempre pide la versión nueva; solo si no hay red abre la última guardada. No guarda datos ni llamadas a la base. */
const C="bwm-pagina";
self.addEventListener("install",()=>self.skipWaiting());
self.addEventListener("activate",e=>e.waitUntil(self.clients.claim()));
self.addEventListener("fetch",e=>{
  const r=e.request;if(r.mode!=="navigate"||r.method!=="GET")return;
  const u=new URL(r.url),base=new URL(self.registration.scope).pathname;if(u.pathname!==base&&u.pathname!==base+"index.html")return;
  e.respondWith((async()=>{const c=await caches.open(C);
    try{const red=fetch(r.url,{cache:"no-store"}).then(x=>{if(x.ok)e.waitUntil(c.put(base,x.clone()));return x});red.catch(()=>{});
      const g=await c.match(base);return g?await Promise.race([red,new Promise(ok=>setTimeout(()=>ok(g),8000))]):await red}
    catch(err){const g=await c.match(base);if(g)return g;throw err}})())});
