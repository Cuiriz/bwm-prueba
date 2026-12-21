/* BWM · © AECS · Siempre pide la versión nueva; solo si no hay red abre la última guardada.
   Guarda la página y las librerías públicas de apps/. No guarda datos ni llamadas a la base. */
const C="bwm-pagina";
const LIB=["capacitor.js","jspdf.plugin.autotable.min.js","jspdf.umd.min.js","jszip.min.js","xlsx-style.js","xlsx.bundle.js","xlsx.full.min.js","zxing.min.js","zxing_reader.js","zxing_reader.wasm"].map(x=>"apps/"+x).concat("manifest.webmanifest","icons/bwm-192.png");
self.addEventListener("install",e=>{self.skipWaiting();e.waitUntil(caches.open(C).then(c=>Promise.all(["./",...LIB].map(u=>c.add(new Request(u,{cache:"no-store"})).catch(()=>{})))))});
self.addEventListener("activate",e=>e.waitUntil(self.clients.claim()));
self.addEventListener("fetch",e=>{
  const r=e.request;if(r.method!=="GET")return;const u=new URL(r.url),base=new URL(self.registration.scope).pathname;if(u.origin!==location.origin)return;
  if(u.pathname.startsWith(base+"apps/")||u.pathname.startsWith(base+"icons/")){
    e.respondWith((async()=>{const c=await caches.open(C),red=fetch(r).then(x=>{if(x.ok)c.put(u.pathname,x.clone());return x});red.catch(()=>{});return (await c.match(u.pathname))||red})());return}
  if(r.mode!=="navigate"||(u.pathname!==base&&u.pathname!==base+"index.html"))return;
  e.respondWith((async()=>{const c=await caches.open(C);
    try{const red=fetch(r.url,{cache:"no-store"}).then(x=>{if(x.ok)e.waitUntil(c.put(base,x.clone()));return x});red.catch(()=>{});
      const g=await c.match(base);return g?await Promise.race([red,new Promise(ok=>setTimeout(()=>ok(g),6000))]):await red}
    catch(err){const g=await c.match(base);if(g)return g;throw err}})())});
/* tocar la notificación del chat abre BWM (o lo trae al frente) */
self.addEventListener("notificationclick",e=>{e.notification.close();e.waitUntil((async()=>{const l=await self.clients.matchAll({type:"window",includeUncontrolled:true});
  for(const c of l){if("focus" in c){try{c.postMessage({bwm:"chat"})}catch(x){}return c.focus()}}return self.clients.openWindow(self.registration.scope+"#chat")})())});
