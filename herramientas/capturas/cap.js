const {abrir,D}=require('./lib.js');const fs=require('fs');const O='/tmp/capturas';fs.mkdirSync(O,{recursive:true});
const S=ms=>new Promise(r=>setTimeout(r,ms));
exports.sesion=async(i,liga,flags={},op={})=>{
  const f={bienvenida_vista:true,paso_guia:true,consejo_fantasy_actividad:true,consejo_fantasy_equipo:true,consejo_fantasy_mercado:true,['revelado_'+D.pe]:true,...flags};
  for(const g of ['caja','clasificacion','fantasy','inicio','partido','porra','post_partido'])f['guia_vista_'+g]=true;
  for(const l of [D.L,D.L2,D.L3]){f['primeros_pasos_'+l]=true;f['primeros_pasos_jugador_'+l]=true}
  if(liga)f[process.env.K||'liga_activa']=liga;
  const x=await abrir(i,{flags:f,...op});const {pg}=x;const H=op.alto||844,W=op.ancho||390;
  await pg.goto('http://127.0.0.1:8899/app/');await S(9000);
  x.ir=async(r,ms=3200)=>{await pg.evaluate(r=>{location.hash='#'+r},r);await S(ms)};
  x.sem=async()=>{await pg.evaluate(()=>{const e=document.querySelector('flt-semantics-placeholder');if(e)e.click()});await S(500)};
  x.tap=async(t,{n=0,exacto=false,ms=1800}={})=>{await x.sem();const b=await pg.evaluate(([t,exacto])=>{const q=[];const w=(r)=>{for(const e of r.querySelectorAll('*')){if(e.shadowRoot)w(e.shadowRoot);if(!e.tagName.startsWith('FLT-SEM')&&!e.closest?.('flt-semantics'))continue;const own=(e.getAttribute('aria-label')||[...e.childNodes].filter(c=>c.nodeType==3||c.tagName=='SPAN').map(c=>c.textContent).join('')).trim();if(own&&(exacto?own==t:own.includes(t))){const b=e.getBoundingClientRect();if(b.width&&b.height)q.push([b.x+b.width/2,b.y+b.height/2,own.slice(0,60),b.width*b.height])}}};w(document);return q},[t,exacto]);
    if(!b[n]){console.log('  no encuentro «'+t+'»');return false}
    await pg.mouse.click(b[n][0],b[n][1]);await S(ms);return true};
  x.textos=async()=>{await x.sem();return pg.evaluate(()=>[...document.querySelectorAll('flt-semantics')].map(e=>(e.getAttribute('aria-label')||[...e.childNodes].filter(c=>c.nodeType==3||c.tagName=='SPAN').map(c=>c.textContent).join('')).trim()).filter(Boolean))};
  x.foto=async(n,{mas=2,y=H/2}={})=>{let prev=await pg.screenshot({type:'png'});fs.writeFileSync(`${O}/${n}.png`,prev);
    for(let k=2;k<=mas+1;k++){await pg.mouse.move(W/2,y);await pg.mouse.wheel(0,H*0.68);await S(900);const b=await pg.screenshot({type:'png'});if(b.equals(prev))break;fs.writeFileSync(`${O}/${n}_${k}.png`,b);prev=b}
    console.log(n)};
  x.atras=async()=>{await pg.goBack();await S(1200)};
  x.toca=async(px,py,ms=1500)=>{await pg.mouse.click(px,py);await S(ms)};
  return x};
