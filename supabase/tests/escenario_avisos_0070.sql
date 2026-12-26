-- 0070 · Preferencias de avisos y resumen diario; medición anónima
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select m.perfil_id as yo, m.liga_id as lg from miembros m where m.perfil_id is not null and m.estado = 'activo' limit 1 \gset
update perfiles set avisos_prefs = '{"fantasy":"resumen","porra":"no"}' where id = :'yo';
select notificar(array[:'yo']::uuid[], :'lg', 'oferta', 'Nueva oferta', 'x', null);
select notificar(array[:'yo']::uuid[], :'lg', 'mercado', 'Mercado', 'x', null);
select notificar(array[:'yo']::uuid[], :'lg', 'porra', 'Porra', 'x', null);
select notificar(array[:'yo']::uuid[], :'lg', 'recordatorio_convocatoria', 'Convocatoria', 'x', null);
select t_check((select push_estado from notificaciones where perfil_id = :'yo' and tipo = 'oferta' order by creado_en desc limit 1) = 'resumen', 'Fantasy al resumen');
select t_check((select push_estado from notificaciones where perfil_id = :'yo' and tipo = 'porra' order by creado_en desc limit 1) = 'silenciada', 'Porra silenciada');
select t_check((select push_estado from notificaciones where perfil_id = :'yo' and tipo = 'recordatorio_convocatoria' order by creado_en desc limit 1) = 'pendiente', 'Convocatoria al momento');
select enviar_resumen_diario();
select t_check(exists (select 1 from notificaciones where perfil_id = :'yo' and tipo = 'resumen_diario' and push_estado = 'pendiente'), 'Resumen diario creado');
select t_check(not exists (select 1 from notificaciones where perfil_id = :'yo' and push_estado = 'resumen'), 'Avisos marcados como resumidos');
update perfiles set avisos_prefs = '{}' where id = :'yo';
delete from notificaciones where perfil_id = :'yo' and creado_en > now() - interval '1 minute';
-- Medición anónima
select set_config('request.jwt.claim.sub', :'yo', false);
set role authenticated;
select registrar_evento('apuntarse_confirmado');
select registrar_evento('apuntarse_confirmado');
select registrar_evento('MAL; drop');
reset role;
select t_check((select veces from eventos_uso where evento = 'apuntarse_confirmado' and dia = (now() at time zone 'Europe/Madrid')::date) >= 2, 'Evento contado');
select t_check(not exists (select 1 from eventos_uso where evento ilike 'mal%'), 'Evento no válido ignorado');
delete from eventos_uso where true;
