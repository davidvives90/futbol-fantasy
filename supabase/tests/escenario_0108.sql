-- 0108 · Torneos: árbitros, co-organizadores, espectadores, avisos y enlace público
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as li from ligas l
 where l.deporte = 'futbol' and exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null)
   and exists (select 1 from miembros m where m.liga_id = l.id and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador)
 order by l.nombre limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'li' and m.rol = 'admin' and m.perfil_id is not null order by m.perfil_id limit 1 \gset
select m.perfil_id as ju from miembros m where m.liga_id = :'li' and m.rol <> 'admin' and m.perfil_id is not null
   and m.estado = 'activo' and not m.espectador order by m.perfil_id limit 1 \gset
select p.id as org from perfiles p where p.id not in (:'ad', :'ju')
   and not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) order by p.id limit 1 \gset
select p.id as arb from perfiles p where p.id not in (:'ad', :'ju', :'org')
   and not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) order by p.id limit 1 \gset
select p.id as esp from perfiles p where p.id not in (:'ad', :'ju', :'org', :'arb')
   and not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) order by p.id limit 1 \gset

select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa Avisos"}') as tor \gset
reset role;
select codigo as cod, codigo_staff as cst, token_publico as tok from torneos where id = :'tor' \gset
-- El admin de la liga inscribe su equipo: aviso al organizador
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select inscribir_equipo(:'cod', null, :'li') as eq1 \gset
reset role;
select t_check(exists (select 1 from notificaciones where perfil_id = :'org' and tipo = 'torneo'), 'aviso de equipo que pide entrar');
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select inscribir_equipo(:'cod', 'Rivales', null) as eq2 \gset
select torneo_equipo_accion(:'eq1', 'aceptar');
reset role;
select t_check(exists (select 1 from notificaciones where perfil_id = :'ju' and tipo = 'torneo' and ruta = '/torneos/' || :'tor'), 'aviso de inscrito al jugador');
select t_check(categoria_aviso('torneo') = 'torneos', 'categoría torneos');
-- Árbitro con el código de staff; espectador con el código del torneo
select set_config('request.jwt.claim.sub', :'arb', false);
set role authenticated;
select t_check(torneo_info(:'cst') ->> 'tipo' = 'staff', 'el código de staff se reconoce');
select unirse_torneo(:'cst');
select t_check(torneo_detalle(:'tor') -> 'torneo' ->> 'rol' = 'arbitro', 'entra como árbitro');
select t_check(torneo_detalle(:'tor') -> 'torneo' ->> 'codigo_staff' is null, 'el árbitro no ve el código de staff');
select set_config('request.jwt.claim.sub', :'esp', false);
select t_check((torneo_info(:'cod') ->> 'puedo_seguir')::boolean, 'puede seguirlo');
select unirse_torneo(:'cod');
select t_check(torneo_detalle(:'tor') -> 'torneo' ->> 'rol' = 'espectador', 'entra como espectador');
select t_check(exists (select 1 from jsonb_array_elements(mis_torneos()) x where x ->> 'id' = :'tor'), 'el espectador lo ve en mis torneos');
-- Calendario: avisos una sola vez
select set_config('request.jwt.claim.sub', :'org', false);
select torneo_generar_calendario(:'tor', current_date + 1, null, null);
reset role;
select t_check((select count(*) from notificaciones where perfil_id = :'esp' and tipo = 'torneo') = 1, 'un solo aviso de calendario');
select id as pa from torneo_partidos where torneo_id = :'tor' limit 1 \gset
-- El delegado ya no apunta resultados; el árbitro sí
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select t_debe_fallar(format('select torneo_resultado(%L, 1::smallint, 0::smallint)', :'pa'), 'el delegado no apunta resultados');
select set_config('request.jwt.claim.sub', :'esp', false);
select t_debe_fallar(format('select torneo_resultado(%L, 1::smallint, 0::smallint)', :'pa'), 'el espectador no apunta resultados');
select set_config('request.jwt.claim.sub', :'arb', false);
select torneo_resultado(:'pa', 2::smallint, 1::smallint);
reset role;
select t_check(exists (select 1 from notificaciones where perfil_id = :'ju' and tipo = 'torneo' and titulo like '%2 – 1%'), 'aviso de resultado al jugador');
select t_check((select count(*) from notificaciones where perfil_id = :'esp' and tipo = 'torneo') = 2, 'aviso de resultado al espectador');
-- Árbitro asignado a otro: el primero ya no puede
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select torneo_persona_accion(:'tor', :'esp', 'arbitro');
select torneo_asignar_arbitro(:'pa', :'esp');
select set_config('request.jwt.claim.sub', :'arb', false);
select t_debe_fallar(format('select torneo_resultado(%L, 3::smallint, 1::smallint)', :'pa'), 'otro árbitro asignado: no puede');
select set_config('request.jwt.claim.sub', :'esp', false);
select torneo_resultado(:'pa', 3::smallint, 1::smallint);
select t_debe_fallar(format('select torneo_persona_accion(%L, %L, ''coorganizador'')', :'tor', :'arb'), 'un árbitro no nombra co-organizadores');
-- Co-organizador: gestiona pero no borra
select set_config('request.jwt.claim.sub', :'org', false);
select torneo_persona_accion(:'tor', :'arb', 'coorganizador');
select set_config('request.jwt.claim.sub', :'arb', false);
select t_check((torneo_detalle(:'tor') -> 'torneo' ->> 'organizo')::boolean, 'el co-organizador organiza');
select torneo_mover_partido(:'pa', now() + interval '3 hours', 'Pista 2');
select t_debe_fallar(format('select torneo_borrar(%L)', :'tor'), 'el co-organizador no borra');
-- Recordatorio el día antes
reset role;
update torneo_partidos set goles_local = null, goles_visitante = null, fecha_hora = now() + interval '5 hours', recordado = false
 where torneo_id = :'tor';
select t_check(torneo_recordatorios() >= 1, 'recordatorios enviados');
select t_check(torneo_recordatorios() = 0, 'el recordatorio no se repite');
-- Enlace público
select set_config('request.jwt.claim.sub', '', false);
set role anon;
select t_debe_fallar(format('select torneo_publico(%L)', :'tok'), 'sin hacerlo público no se ve');
reset role;
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select torneo_compartir(:'tor', true);
reset role;
select set_config('request.jwt.claim.sub', '', false);
set role anon;
select t_check(torneo_publico(:'tok') -> 'torneo' ->> 'nombre' = 'Copa Avisos', 'público sin cuenta');
select t_check(jsonb_array_length(torneo_publico(:'tok') -> 'divisiones' -> 0 -> 'clasificacion') = 2, 'con la clasificación');
select t_debe_fallar(format('select torneo_detalle(%L)', :'tor'), 'el detalle sigue siendo privado');
reset role;
