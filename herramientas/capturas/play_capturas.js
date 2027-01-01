const {sesion}=require('./cap.js');const {D}=require('./lib.js');const {execSync}=require('child_process');
const L=process.argv[2];const sql=s=>{require('fs').writeFileSync('/tmp/demo/x.sql',s);return execSync('su postgres -c "psql -h /var/run/postgresql ff_demo -At -f /tmp/demo/x.sql"').toString()};
(async()=>{sql(`delete from partidos where id='${D.pv}'; delete from notificaciones;`);const o={ancho:400,alto:840,escala:3};let x=await sesion(2,D.L,{idioma_app:L,consejo_fantasy_clasificacion:true},o);const f=async(n,r,ms=4200)=>{await x.ir(r,ms);await x.foto(L+'_'+n,{mas:0})};
const t=async(a,b,o)=>{await x.tap(L=='en'?b:a,o);await x.pg.mouse.move(2,2);await x.pg.waitForTimeout(500)};
await f('conv','/partidos/'+D.pa);await f('equipos','/partidos/'+D.pe);await f('cerrado','/partidos/'+D.cerrado);
await x.ir('/clasificacion',4200);await x.foto(L+'_stats',{mas:0});await t('Toda la liga','Whole league',{ms:2500});await x.foto(L+'_tabla',{mas:1});
await f('fantasy','/fantasy');await t('Mercado','Market',{ms:2500});await x.foto(L+'_mercado',{mas:0});await t('Clasificación','Standings',{ms:2500});await x.foto(L+'_manag',{mas:0});
await x.ir('/torneos/'+D.T,4200);await x.foto(L+'_torneo',{mas:0});await t('Calendario','Fixtures',{ms:2200});await x.foto(L+'_cal',{mas:0});
await f('caja','/caja');await f('buscar','/buscar-juego');
await x.br.close();
// Inicio: falto yo (borra datos de la demo)
sql(`delete from torneos; update partidos set fecha_hora=fecha_hora+interval '40 days' where id='${D.pe}'; 
update convocatorias set estado='confirmado' where partido_id='${D.pa}'; update convocatorias set estado='pendiente' where partido_id='${D.pa}' and miembro_id='${D.m[2]}'; update convocatorias set estado='baja' where partido_id='${D.pa}' and miembro_id='${D.m[13]}';
update partidos set fecha_hora=fecha_hora-interval '6 days', estado='completo' where id='${D.pa}'; delete from votaciones; delete from notificaciones;`);
x=await sesion(2,D.L,{idioma_app:L,consejo_fantasy_clasificacion:true},o);await x.foto(L+'_ini1',{mas:0});const c=await x.pg.evaluate(()=>1);await x.br.close();
sql(`update convocatorias set estado='confirmado' where partido_id='${D.pa}'`);x=await sesion(2,D.L,{idioma_app:L,consejo_fantasy_clasificacion:true},o);await x.foto(L+'_ini2',{mas:0});
await x.br.close()})()
