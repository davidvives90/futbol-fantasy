const {chromium}=require('/opt/npm-tools/node_modules/playwright');const fs=require('fs');
const D=JSON.parse(fs.readFileSync('/tmp/demo/ids.json'));
const b64=o=>Buffer.from(JSON.stringify(o)).toString('base64url');
exports.D=D;
exports.abrir=async(i,{tema,ancho=390,alto=844,flags={},escala=2}={})=>{
  const br=await chromium.launch({executablePath:'/usr/bin/google-chrome',args:['--no-sandbox','--use-gl=swiftshader','--enable-unsafe-swiftshader','--ignore-gpu-blocklist']});
  const cx=await br.newContext({viewport:{width:ancho,height:alto},deviceScaleFactor:escala,locale:'es-ES',timezoneId:'Europe/Madrid',hasTouch:true,serviceWorkers:'block',colorScheme:tema||'light'});
  const exp=Math.floor(Date.now()/1e3)+86400*300;
  if(i!==null){const uid=D.U[i];const user={id:uid,aud:'authenticated',role:'authenticated',email:'demo@example.com',app_metadata:{},user_metadata:{},created_at:'2026-08-01T00:00:00Z'};
    const ses={access_token:b64({alg:'HS256',typ:'JWT'})+'.'+b64({sub:uid,exp,role:'authenticated',aud:'authenticated'})+'.x',token_type:'bearer',expires_in:86400*300,expires_at:exp,refresh_token:'r',user};
    exports.ses=JSON.stringify(ses);flags.__ses=exports.ses;}
  await cx.addInitScript(f=>{if(f.__ses&&!localStorage.getItem('sb-wyybdsxnmxgfntyrzjmq-auth-token'))localStorage.setItem('sb-wyybdsxnmxgfntyrzjmq-auth-token',f.__ses);delete f.__ses;for(const k in f)if(localStorage.getItem('flutter.'+k)===null)localStorage.setItem('flutter.'+k,JSON.stringify(f[k]))},flags);
  const pet=new Set();
  await cx.route('**/*',async r=>{const u=new URL(r.request().url());
    if(u.host==='127.0.0.1:8899')return r.continue();
    if(u.host.endsWith('supabase.co')){try{const x=await r.fetch({url:'http://127.0.0.1:8899'+u.pathname+u.search});return r.fulfill({response:x})}catch(e){return r.abort()}}
    if(u.host==='fonts.gstatic.com'){const m=u.pathname.match(/^\/s\/a\/(\w+)\.ttf/);const h={'access-control-allow-origin':'*'};
      if(m){pet.add(m[1]);const w=(exports.pesos||{})[m[1]]||'400Regular';return r.fulfill({path:`/tmp/fuente/package/${w}/Inter_${w}.ttf`,headers:h})}
      if(u.pathname.includes('emoji'))pet.add(u.pathname);const e=u.pathname.match(/notocoloremoji.*\.(\d+)\.woff2/);if(e){const f=`/tmp/fuente/emo/package/files/noto-color-emoji-emoji-400-normal.woff2`;if(fs.existsSync(f))return r.fulfill({path:f,headers:h})}
      if(u.pathname.includes('notosanssymbols')){const d=u.pathname.includes('symbols2')?'2-5.3.1/package/files/noto-sans-symbols-2-symbols':'5.3.1/package/files/noto-sans-symbols-symbols';return r.fulfill({path:`/tmp/fuente/sy/fontsource-noto-sans-symbols-${d}-400-normal.woff2`,headers:h})}
      pet.add(u.pathname);return r.abort()}
    return r.abort()});
  const pg=await cx.newPage();pg.pet=pet;pg.on('console',m=>{const t=m.text();if(/Error|Exception|overflow/i.test(t)&&!/ERR_FAILED|WebSocket|Failed to load resource/.test(t))console.log('  consola:',t.slice(0,250))});
  return {br,cx,pg};
};
