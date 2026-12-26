const {sesion}=require('./cap.js');const {D}=require('./lib.js');
(async()=>{const o={ancho:400,alto:800,escala:3};let x=await sesion(2,D.L,{},o);const {pg}=x;
await x.ir('/partidos',4000);await x.foto('q_inicio',{mas:1});
await x.ir('/partidos/'+D.pa,4000);await x.foto('q_conv',{mas:1});
await x.ir('/partidos/'+D.pe,4000);await x.foto('q_equipos',{mas:1});
await x.ir('/partidos/'+D.cerrado,4000);await x.foto('q_cerrado',{mas:1});
await x.ir('/clasificacion',4000);await x.foto('q_stats',{mas:1});
await x.ir('/fantasy',4000);await x.foto('q_fantasy',{mas:1});
await x.ir('/torneos/'+D.T,4000);await x.foto('q_torneo',{mas:1});
await x.ir('/buscar-juego',4000);await x.foto('q_buscar',{mas:0});
await x.br.close()})()
