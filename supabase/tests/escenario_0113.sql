-- 0113 · Sancionados que no juegan y modo árbitro en torneos
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as li from ligas l
 where l.deporte = 'futbol' and exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null)
   and exists (select 1 from miembros m where m.liga_id = l.id and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador)
 order by l.nombre limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'li' and m.rol = 'admin' and m.perfil_id is not null order by m.perfil_id limit 1 \gset
select m.perfil_id as ju, m.id as jum from miembros m where m.liga_id = :'li' and m.rol <> 'admin' and m.perfil_id is not null
   and m.estado = 'activo' and not m.espectador order by m.perfil_id limit 1 \gset
select p.id as arb from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) order by p.id limit 1 \gset
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa Árbitro","vueltas":2}') as tor \gset
reset role;
select codigo as cod, codigo_staff as cst from torneos where id = :'tor' \gset
set role authenticated;
select inscribir_equipo(:'cod', 'Míos', :'li') as eq \gset
select t_equipo(:'cod', 'Sueltos') as su \gset
select t_equipo(:'cod', 'Terceros') as te \gset
select torneo_generar_calendario(:'tor', current_date, null, null);
reset role;
-- Orden de los partidos de «Míos»: p1 (hoy), p2 (+7), p3 (+14)
with o as (select id, row_number() over (order by (:'eq' in (local, visitante)) desc, jornada) rn from torneo_partidos where torneo_id = :'tor')
update torneo_partidos p set fecha_hora = now() - interval '1 hour' + (o.rn - 1) * interval '7 days' from o where o.id = p.id;
select id as p1, (local = :'eq') as l1 from torneo_partidos where torneo_id = :'tor' and :'eq' in (local, visitante) order by fecha_hora limit 1 \gset
select id as p2 from torneo_partidos where torneo_id = :'tor' and :'eq' in (local, visitante) order by fecha_hora offset 1 limit 1 \gset
select id as p3 from torneo_partidos where torneo_id = :'tor' and :'eq' in (local, visitante) order by fecha_hora offset 2 limit 1 \gset
select case when :'l1' then 1 else 2 end as mi, case when :'l1' then 2 else 1 end as otro \gset
select case when :'l1' then visitante else local end as rival from torneo_partidos where id = :'p1' \gset
select t_jugador(:'rival', 'Joan Pi') as joan, t_jugador(:'rival', 'Oriol') as oriol \gset
-- Árbitro del torneo: ve el partido en el reloj y sus datos
select set_config('request.jwt.claim.sub', :'arb', false);
set role authenticated;
select unirse_torneo(:'cst');
select t_check(exists (select 1 from jsonb_array_elements(arbitro_mis_partidos()) x where x ->> 'partido_id' = :'p1'), 'el partido de torneo sale en «mis partidos»');
select t_check(arbitro_puedo(:'p1'), 'el árbitro puede');
select t_check(arbitro_datos(:'p1') ->> 'torneo' = 'true' and jsonb_array_length(arbitro_datos(:'p1') -> 'encuentros') = 1, 'datos del partido');
select t_check(exists (select 1 from jsonb_array_elements(arbitro_datos(:'p1') -> 'jugadores') x where x ->> 'id' = :'jum' and (x ->> 'equipo')::int = :mi), 'con la plantilla');
select t_check(exists (select 1 from jsonb_array_elements(arbitro_datos(:'p1') -> 'reglas' -> 'jugadas') x where x ->> 'id' = '_portero'), 'con tarjetas y portero');
select set_config('request.jwt.claim.sub', :'ju', false);
select t_debe_fallar(format('select arbitro_datos(%L)', :'p1'), 'un jugador no arbitra');
select torneo_responder(:'p2', true);
select set_config('request.jwt.claim.sub', :'arb', false);
select arbitro_anotar(:'p1', jsonb_build_array(
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :mi, 'tipo', 'gol', 'autor_id', :'jum', 'minuto', 3),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :mi, 'tipo', 'gol', 'autor_id', :'jum', 'minuto', 9),
  jsonb_build_object('id', '00000000-0000-4000-8000-000000000113', 'n', 1, 'equipo', :mi, 'tipo', 'gol', 'autor_id', null),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :otro, 'tipo', 'gol', 'autor_id', :'joan', 'asistente_id', :'oriol'),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :mi, 'tipo', 'autogol', 'autor_id', :'oriol'),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :mi, 'tipo', 'jugada', 'jugada', '_roja', 'autor_id', :'jum'),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :otro, 'tipo', 'jugada', 'jugada', '_portero', 'autor_id', :'oriol'),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :otro, 'tipo', 'jugada', 'jugada', '_mvp', 'autor_id', :'joan')));
select arbitro_anotar(:'p1', '[{"id":"00000000-0000-4000-8000-000000000113","borrado":true}]');
select t_debe_fallar(format('select arbitro_anotar(%L, %L)', :'p1', jsonb_build_array(jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :otro, 'tipo', 'gol', 'autor_id', :'jum'))), 'un jugador no marca con el otro equipo');
select t_check((arbitro_enviar(:'p1') -> 'resultados' -> 0 ->> (case when :mi = 1 then 'goles_local' else 'goles_visitante' end))::int = 3, 'dos goles y un autogol del rival (el borrado no cuenta)');
reset role;
select t_check((select goles from torneo_goles where partido_id = :'p1' and miembro_id = :'jum') = 2, 'goles en el acta');
select t_check((select roja from torneo_goles where partido_id = :'p1' and miembro_id = :'jum'), 'roja en el acta');
select t_check(exists (select 1 from torneo_goles where partido_id = :'p1' and nombre = 'Oriol' and asistencias = 1 and portero and goles = 0), 'asistencia y portero; el autogol no es gol suyo');
select t_check(exists (select 1 from torneo_goles where partido_id = :'p1' and nombre = 'Joan Pi' and mvp), 'MVP');
-- Sancionado: su «Voy» pasa a «No voy», se le avisa y no puede volver a decir que sí
select t_check(not (select va from torneo_asistencia where partido_id = :'p2' and miembro_id = :'jum'), 'el «Voy» del sancionado pasa a «No voy»');
select t_check((select count(*) from notificaciones where perfil_id = :'ju' and titulo = 'Estás sancionado en Copa Árbitro') = 1, 'avisado');
select set_config('request.jwt.claim.sub', :'ju', false);
set role authenticated;
select t_debe_fallar(format('select torneo_responder(%L, true)', :'p2'), 'sancionado no puede decir Voy');
select t_check(exists (select 1 from jsonb_array_elements(partidos_torneo_liga(:'li')) x where x ->> 'id' = :'p2' and x -> 'sancion' ->> 'motivo' = 'roja'), 'lo ve en Inicio');
select t_check(exists (select 1 from jsonb_array_elements(torneo_goles_partido(:'p2') -> 'sancionados') x where (x ->> 'yo')::boolean), 'lo ve en el torneo');
select torneo_responder(:'p3', true);
select set_config('request.jwt.claim.sub', :'arb', false);
select t_check(not exists (select 1 from jsonb_array_elements(arbitro_datos(:'p2') -> 'jugadores') x where x ->> 'id' = :'jum'), 'no sale en el modo árbitro');
select t_check(jsonb_array_length(arbitro_datos(:'p2') -> 'sancionados') = 1, 'sale como sancionado');
select t_debe_fallar(format('select torneo_guardar_goles(%L, %L, %L)', :'p2', :'eq', jsonb_build_array(jsonb_build_object('miembro_id', :'jum', 'nombre', 'x', 'goles', 1))), 'no puede salir en el acta');
select t_check(exists (select 1 from jsonb_array_elements(arbitro_datos(:'p3') -> 'jugadores') x where x ->> 'id' = :'jum'), 'cumplida la sanción, vuelve');
-- El acta del partido de la roja se puede corregir
select torneo_guardar_goles(:'p1', :'eq', jsonb_build_array(jsonb_build_object('miembro_id', :'jum', 'nombre', 'x', 'goles', 2, 'roja', false)));
select t_check(jsonb_array_length(torneo_goles_partido(:'p2') -> 'sancionados') = 0, 'sin roja, sin sanción');
-- Voleibol: por sets
select set_config('request.jwt.claim.sub', :'ad', false);
select crear_torneo('{"nombre":"Copa Vóley","deporte":"voleibol","formato":"eliminatoria"}') as vo \gset
reset role;
select codigo as cv from torneos where id = :'vo' \gset
set role authenticated;
select t_equipo(:'cv', 'V1'); select t_equipo(:'cv', 'V2');
select torneo_generar_playoffs(:'vo', 1::smallint, false, false, now() - interval '1 hour', null);
reset role;
select id as pv, local as pvl from torneo_partidos where torneo_id = :'vo' \gset
select t_jugador(:'pvl', 'Clara') as clara \gset
set role authenticated;
select t_check((arbitro_datos(:'pv') ->> 'decide')::boolean, 'la final decide');
select arbitro_anotar(:'pv', (select jsonb_agg(jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', 1, 'tipo', case when g <= 2 then 'set' else 'jugada' end, 'jugada', case when g > 2 then 'ace' end, 'autor_id', case when g > 2 then :'clara' end)) from generate_series(1, 5) g));
select arbitro_enviar(:'pv');
reset role;
select t_check((select goles_local = 2 and goles_visitante = 0 from torneo_partidos where id = :'pv'), 'el marcador son los sets');
select t_check((select goles from torneo_goles where partido_id = :'pv' and nombre = 'Clara') = 3, 'los puntos, del jugador');
select t_check((select estado from torneos where id = :'vo') = 'terminado', 'la final arbitrada cierra el torneo');
