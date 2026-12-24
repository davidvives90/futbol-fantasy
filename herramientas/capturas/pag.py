d=open('/tmp/gal/d.json').read().replace('</','<\\/')
open('/tmp/gal/index.html','w').write('''<!DOCTYPE html>
<html lang="es"><head><meta charset="utf-8"><title>Pantallas de Pachanga Fantasy</title>
<meta name="claude:search" content="Galería de todas las pantallas de la app Pachanga Fantasy, numeradas y agrupadas por sección, con una casilla de comentario debajo de cada una y un botón para copiar todos los comentarios juntos. Revisión de capturas de una app móvil de fútbol entre amigos.">
<meta name="viewport" content="width=device-width,initial-scale=1">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:wght@400;600;800&display=swap">
<style>
:root{color-scheme:light dark;--bg:light-dark(#fff,#101218);--ink:light-dark(#14182b,#eceef4);--sub:light-dark(#555c70,#a9b0c2);--nav:#17204a;--caja:light-dark(#eef0f6,#1b1f2b);--oro:#f0b429;--linea:light-dark(#c9cedc,#3a4152)}
:root[data-theme=light]{color-scheme:light}:root[data-theme=dark]{color-scheme:dark}
*{box-sizing:border-box;min-width:0}html{scroll-padding-top:124px}
body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.5 Inter,system-ui,sans-serif;overflow-x:clip}
h1,h2,h3{line-height:1.1;margin:0}button,textarea{font:inherit}
:focus-visible{outline:3px solid var(--oro);outline-offset:2px}
@media (prefers-reduced-motion:reduce){*,*::before,*::after{animation:none!important;transition:none!important}}
.an{max-width:1240px;margin:auto;padding-inline:16px}
</style></head><body>
<style>header{background:var(--nav);color:#fff;padding-block:28px}h1{font-size:clamp(28px,6vw,44px);font-weight:800;margin-bottom:10px}header p{margin:0;max-width:62ch;color:#dfe3f2}</style>
<header><div class="an"><h1>Pantallas de Pachanga Fantasy</h1><p>Versión 0.9.125, con una liga inventada. Escribe debajo de cada pantalla lo que quieras cambiar. Al terminar, pulsa «Copiar comentarios» y pégalos en el chat.</p></div></header>
<style>.barra{position:sticky;top:0;z-index:5;background:var(--bg);border-bottom:1px solid var(--linea);padding-block:8px}.barra nav{display:flex;gap:6px;overflow-x:auto;padding-bottom:6px}.barra a{flex:none;padding:9px 12px;border-radius:10px;background:var(--caja);color:var(--ink);text-decoration:none;font-size:14px;font-weight:600;min-height:40px}.fila{display:flex;gap:12px;align-items:center;justify-content:space-between}.fila span{color:var(--sub);font-size:14px}.b{min-height:44px;border:0;border-radius:12px;background:var(--oro);color:#1d1600;font-weight:800;padding:0 18px;cursor:pointer}</style>
<div class="barra"><div class="an"><nav id="nav" aria-label="Secciones"></nav><div class="fila"><span id="cuenta" role="status">Sin comentarios todavía</span><button class="b" id="copiar">Copiar comentarios</button></div></div></div>
<style>h2{font-size:28px;font-weight:800;margin:36px 0 14px}.r{display:flex;flex-wrap:wrap;gap:28px 22px;align-items:flex-start}article{width:270px;max-width:100%}article.g2,article.g3,article.g4{width:auto}h3{font-size:16px;font-weight:600;margin-bottom:8px}h3 b{font-weight:800;margin-right:6px}.fs{display:flex;gap:10px;overflow-x:auto;scroll-snap-type:x proximity;padding-bottom:4px}.fs button{flex:none;width:262px;max-width:78vw;padding:0;border:1px solid var(--linea);border-radius:18px;overflow:hidden;background:var(--caja);cursor:zoom-in;scroll-snap-align:start}.fs img{display:block;width:100%;aspect-ratio:585/1266}textarea{display:block;width:100%;margin-top:8px;min-height:56px;padding:10px 12px;border:1px solid var(--linea);border-radius:12px;background:var(--bg);color:var(--ink);resize:vertical}textarea.con{border:2px solid var(--oro)}
dialog{border:0;padding:0;background:transparent;max-width:none;max-height:none;margin:auto}dialog::backdrop{background:#000c}dialog img{display:block;height:min(94dvh,205vw);max-width:96vw;border-radius:20px;cursor:zoom-out}#txt{width:min(90vw,640px);height:60vh;background:var(--bg)}</style>
<main class="an" id="m"></main><div style="height:60px"></div>
<dialog id="z"><img id="zi" alt=""></dialog><dialog id="ct"><textarea id="txt" readonly aria-label="Comentarios para copiar"></textarea></dialog>
<script>{
const D='''+d+''',$=i=>document.getElementById(i),K='pantallas-comentarios';let C={};
try{C=JSON.parse(localStorage.getItem(K))||{}}catch(e){}
$('nav').innerHTML=D.map(s=>`<a href="#s${s.id}">${s.t}</a>`).join('');
$('m').innerHTML=D.map(s=>`<section id="s${s.id}"><h2>${+s.id}. ${s.t}</h2><div class="r">${s.p.map(p=>`<article class="g${Math.min(p.i.length,4)}"><h3><b>${p.n}</b>${p.t}</h3><div class="fs">${p.i.map((f,k)=>`<button data-f="${f}" aria-label="Ampliar ${p.t}, parte ${k+1}"><img loading="lazy" src="img/${f}" alt="${p.t}, parte ${k+1}"></button>`).join('')}</div><textarea id="c-${p.n.replace('.','-')}" data-n="${p.n}" data-t="${p.t}" placeholder="Comentario sobre la ${p.n}" aria-label="Comentario sobre ${p.n} ${p.t}"></textarea></article>`).join('')}</div></section>`).join('');
const T=[...$('m').querySelectorAll('textarea')];
const pinta=()=>{const n=T.filter(t=>t.value.trim()).length;$('cuenta').textContent=n?n+(n==1?' comentario':' comentarios'):'Sin comentarios todavía';T.forEach(t=>t.classList.toggle('con',!!t.value.trim()))};
const guarda=()=>{C={};T.forEach(t=>{if(t.value.trim())C[t.dataset.n]=t.value});try{localStorage.setItem(K,JSON.stringify(C))}catch(e){}pinta()};
T.forEach(t=>{t.value=C[t.dataset.n]||'';t.addEventListener('input',guarda)});pinta();
const h=window.claude&&claude.hot;if(h&&h.snapshot)h.snapshot(()=>C);if(h&&h.ready)h.ready(d=>{if(d)T.forEach(t=>{if(!t.value&&d[t.dataset.n])t.value=d[t.dataset.n]});pinta()});
$('m').addEventListener('click',e=>{const b=e.target.closest('button[data-f]');if(b){$('zi').src='img/'+b.dataset.f;$('zi').alt=b.getAttribute('aria-label');$('z').showModal()}});
$('z').addEventListener('click',()=>$('z').close());$('ct').addEventListener('click',e=>{if(e.target===$('ct'))$('ct').close()});
$('copiar').addEventListener('click',async()=>{const l=T.filter(t=>t.value.trim()).map(t=>`${t.dataset.n} ${t.dataset.t}: ${t.value.trim()}`);if(!l.length){$('cuenta').textContent='Escribe algún comentario primero';return}
const x='Comentarios sobre las pantallas:\\n'+l.join('\\n');try{await navigator.clipboard.writeText(x);$('cuenta').textContent='Copiado: pégalo en el chat'}catch(e){$('txt').value=x;$('ct').showModal();$('txt').select()}});
}</script></body></html>''')
