-- 0125 · Logros en un solo aviso y resumen sin repetir
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
begin;
select m.perfil_id as yo, m.liga_id as l1, m.id as m1 from miembros m where m.perfil_id is not null and m.estado = 'activo' order by m.id limit 1 \gset
select id as l2 from ligas where id <> :'l1' order by id limit 1 \gset
delete from notificaciones where perfil_id = :'yo';
update perfiles set avisos_prefs = '{"logros":"push"}', idioma = 'es' where id = :'yo';
select _avisar_logros(:'yo', :'l1', array['Hat-trick'], '/logros/' || :'m1');
select t_check((select count(*) = 1 and min(titulo) = '🏅 Logro nuevo' and min(cuerpo) = 'Hat-trick' and min(push_estado) = 'pendiente'
  from notificaciones where perfil_id = :'yo'), 'el primero suena');
update notificaciones set push_estado = 'enviada' where perfil_id = :'yo';
select _avisar_logros(:'yo', :'l2', array['Veterano · Bronce', 'Hat-trick', 'Tià consigue «Partidazo · Diamante»'], '/logros/' || :'m1');
select t_check((select count(*) = 1 and min(titulo) = '🏅 3 logros nuevos' and min(cuerpo) = E'Hat-trick\nVeterano · Bronce\nTià consigue «Partidazo · Diamante»'
  and min(push_estado) = 'enviada' and min(ruta) like '%?todas=1' from notificaciones where perfil_id = :'yo'), 'los demás se suman, sin repetir ni volver a sonar');
update notificaciones set leida = true where perfil_id = :'yo';
update perfiles set idioma = 'en' where id = :'yo';
select _avisar_logros(:'yo', :'l1', array['Veterano · Bronce', 'Tià consigue «Hat-trick»'], '/logros/' || :'m1');
select t_check((select titulo = '🏅 2 new achievements' and cuerpo like '%earns%' from notificaciones where perfil_id = :'yo' and not leida), 'al leerlo empieza otro, en su idioma');
-- Resumen con una sola novedad: suena esa, sin crear otra
update perfiles set idioma = 'es', avisos_prefs = '{"logros":"resumen"}' where id = :'yo';
delete from notificaciones where true;
select _avisar_logros(:'yo', :'l1', array['Hat-trick'], '/logros/' || :'m1');
select _avisar_logros(:'yo', :'l1', array['Veterano · Bronce'], '/logros/' || :'m1');
select t_check((select min(push_estado) from notificaciones where perfil_id = :'yo') = 'resumen', 'espera al resumen');
select enviar_resumen_diario();
select t_check((select count(*) = 1 and min(push_estado) = 'pendiente' and min(tipo) = 'logro' from notificaciones where perfil_id = :'yo'), 'una novedad: la misma');
-- Desactivados: nada
delete from notificaciones where true;
update perfiles set avisos_prefs = '{"logros":"no"}' where id = :'yo';
select _avisar_logros(:'yo', :'l1', array['Hat-trick'], '/logros/' || :'m1');
select t_check(not exists (select 1 from notificaciones where perfil_id = :'yo'), 'desactivados, ninguno');
-- Las frases de la subasta, solo al empezar
update perfiles set avisos_prefs = '{}', avisos_humor = true where id = :'yo';
update ligas set avisos_humor = true where id = :'l1';
select notificar(array[:'yo']::uuid[], :'l1', 'subasta', '🔨 ¡Subasta ganada!', 'X es tuyo', '/fantasy');
select t_check((select titulo from notificaciones where perfil_id = :'yo') = '🔨 ¡Subasta ganada!', 'ganar una subasta se dice claro');
rollback;
