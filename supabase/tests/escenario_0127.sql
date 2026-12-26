-- 0127 · Ganar una subasta y el clausulazo, al momento
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
begin;
select m.perfil_id as yo, m.liga_id as l1 from miembros m where m.perfil_id is not null and m.estado = 'activo' order by m.id limit 1 \gset
delete from notificaciones where true;
update perfiles set avisos_prefs = '{}', idioma = 'es' where id = :'yo';
select notificar(array[:'yo']::uuid[], :'l1', 'subasta', '🔨 Nueva subasta', '5 jugadores salen a subasta. ¡Puja antes de que cierren!', '/fantasy');
update notificaciones set push_estado = 'enviada';
select notificar(array[:'yo']::uuid[], :'l1', 'subasta', '🔨 ¡Subasta ganada!', 'Toni es tuyo por 46.00 M', '/fantasy');
select notificar(array[:'yo']::uuid[], :'l1', 'subasta', '🔨 ¡Subasta ganada!', 'Marc es tuyo por 30.00 M', '/fantasy');
select notificar(array[:'yo']::uuid[], :'l1', 'clausulazo', '💥 CLAUSULAZO', 'Pau te ha quitado a Toni', '/fantasy');
select t_check((select count(*) = 2 and min(titulo) = '🔨 ¡Subasta ganada!' and min(push_estado) = 'pendiente' and max(push_estado) = 'pendiente'
  from notificaciones where perfil_id = :'yo' and tipo = 'subasta_ganada'), 'cada jugador ganado avisa al momento');
select t_check((select push_estado = 'pendiente' from notificaciones where perfil_id = :'yo' and tipo = 'clausulazo'), 'el clausulazo también');
select t_check((select cuerpo not like '%tuyo%' from notificaciones where perfil_id = :'yo' and tipo = 'subasta'), 'y no se repite en el aviso del día');
select t_check(categoria_aviso('subasta_ganada') = 'fantasy', 'sigue en Fantasy');
rollback;
