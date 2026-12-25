-- 0114 · Una sola acta: quién juega, solo árbitro u organización, y apuntes compartidos con el modo árbitro
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as li from ligas l
 where l.deporte = 'futbol' and exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null)
   and (select count(*) from miembros m where m.liga_id = l.id and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador) >= 2
 order by l.nombre limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'li' and m.rol = 'admin' and m.perfil_id is not null order by m.perfil_id limit 1 \gset
select m.perfil_id as j1, m.id as m1 from miembros m where m.liga_id = :'li' and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador order by m.perfil_id limit 1 \gset
select m.perfil_id as j2, m.id as m2 from miembros m where m.liga_id = :'li' and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador order by m.perfil_id offset 1 limit 1 \gset
select p.id as org from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) order by p.id limit 1 \gset
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa Acta","vueltas":2}') as tor \gset
reset role;
select codigo as cod from torneos where id = :'tor' \gset
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select inscribir_equipo(:'cod', 'Míos', :'li') as eq \gset
select set_config('request.jwt.claim.sub', :'org', false);
select t_equipo(:'cod', 'Sueltos') as su \gset
reset role;
select t_jugador(:'su', 'Joan Pi') as joan, t_jugador(:'su', 'Oriol') as oriol, t_jugador(:'su', 'Nuevo') as nuevo \gset
update torneo_equipos set estado = 'inscrito' where torneo_id = :'tor';
set role authenticated;
select torneo_generar_calendario(:'tor', current_date, null, null);
reset role;
with o as (select id, row_number() over (order by jornada) rn from torneo_partidos where torneo_id = :'tor')
update torneo_partidos p set fecha_hora = now() + case when o.rn = 1 then interval '10 minutes' else interval '7 days' end from o where o.id = p.id;
select id as p1, case when local = :'eq' then 1 else 2 end as mi, case when local = :'eq' then 2 else 1 end as otro from torneo_partidos where torneo_id = :'tor' order by fecha_hora limit 1 \gset
select id as p2 from torneo_partidos where torneo_id = :'tor' order by fecha_hora offset 1 limit 1 \gset
-- Aviso a quien organiza: sin árbitro y sin revisar
delete from notificaciones where titulo = 'Revisa quién juega';
select set_config('request.jwt.claim.sub', '', false);
select torneo_recordatorios(); select torneo_recordatorios();
select t_check((select count(*) from notificaciones where titulo = 'Revisa quién juega' and perfil_id = :'org') = 1, 'se avisa una vez a la organización');
-- Uno va, otro no
select set_config('request.jwt.claim.sub', :'j1', false);
set role authenticated;
select torneo_responder(:'p1', true);
select t_debe_fallar(format('select torneo_convocados_ver(%L)', :'p1'), 'un jugador no revisa');
select set_config('request.jwt.claim.sub', :'ad', false);
select t_debe_fallar(format('select torneo_convocados_ver(%L)', :'p1'), 'el delegado tampoco');
select t_check(not (torneo_goles_partido(:'p1') ->> 'puedo_local')::boolean and not (torneo_goles_partido(:'p1') ->> 'puedo_visitante')::boolean, 'el delegado no edita el acta');
select t_debe_fallar(format('select arbitro_datos(%L)', :'p1'), 'el delegado no arbitra');
select set_config('request.jwt.claim.sub', :'org', false);
create temp table v as select e ->> 'n' n, j ->> 'id' id, (j ->> 'juega')::boolean juega
  from jsonb_array_elements(torneo_convocados_ver(:'p1') -> 'equipos') e, jsonb_array_elements(e -> 'jugadores') j;
select t_check((select array_agg(id) from v where juega) = array[:'m1'], 'solo sale marcado el que dijo Voy');
select t_check((select jsonb_array_length(arbitro_datos(:'p1') -> 'jugadores')) = 4 and not (arbitro_datos(:'p1') ->> 'revisado')::boolean, 'sin revisar: el que dijo Voy y, del rival sin respuestas, todos');
select torneo_convocados_guardar(:'p1', jsonb_build_array(jsonb_build_object('equipo', :mi, 'id', :'m1'), jsonb_build_object('equipo', :mi, 'id', :'m2'),
  jsonb_build_object('equipo', :otro, 'id', :'joan'), jsonb_build_object('equipo', :otro, 'id', :'oriol')));
select t_check(jsonb_array_length(arbitro_datos(:'p1') -> 'jugadores') = 4 and (arbitro_datos(:'p1') ->> 'revisado')::boolean, 'revisado: los cuatro convocados');
select t_debe_fallar(format('select torneo_convocados_guardar(%L, %L)', :'p1', jsonb_build_array(jsonb_build_object('equipo', :otro, 'id', :'m1'))), 'nadie juega con el otro equipo');
-- Cambio de última hora
select set_config('request.jwt.claim.sub', :'j1', false);
select torneo_responder(:'p1', false);
select set_config('request.jwt.claim.sub', :'org', false);
select t_check(jsonb_array_length(arbitro_datos(:'p1') -> 'jugadores') = 3, 'si dice No voy después, sale de la lista');
select set_config('request.jwt.claim.sub', :'j1', false);
select torneo_responder(:'p1', true);
-- El acta: goles sueltos, asistencia en fútbol, tarjetas, portero, MVP y un gol sin saber de quién
select set_config('request.jwt.claim.sub', :'org', false);
select arbitro_anotar(:'p1', jsonb_build_array(
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :mi, 'tipo', 'gol', 'autor_id', :'m1'),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :mi, 'tipo', 'gol', 'autor_id', :'m1'),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :mi, 'tipo', 'jugada', 'jugada', 'asistencia', 'autor_id', :'m2'),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :mi, 'tipo', 'gol', 'autor_id', null),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :otro, 'tipo', 'gol', 'autor_id', :'joan'),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :otro, 'tipo', 'jugada', 'jugada', '_roja', 'autor_id', :'oriol'),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :otro, 'tipo', 'jugada', 'jugada', '_portero', 'autor_id', :'nuevo'),
  jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :mi, 'tipo', 'jugada', 'jugada', '_mvp', 'autor_id', :'m1')));
select t_debe_fallar(format('select torneo_convocados_guardar(%L, %L)', :'p1', jsonb_build_array(jsonb_build_object('equipo', :mi, 'id', :'m2'))), 'no se quita a quien ya sale en el acta');
select arbitro_enviar(:'p1');
reset role;
select t_check((select case when :mi = 1 then goles_local else goles_visitante end = 3 and case when :mi = 1 then goles_visitante else goles_local end = 1 from torneo_partidos where id = :'p1'), 'el marcador se suma solo');
select t_check((select count(*) from torneo_goles where partido_id = :'p1') = 5, 'una sola acta con los dos equipos');
select t_check((select asistencias from torneo_goles where partido_id = :'p1' and miembro_id = :'m2') = 1, 'asistencia suelta');
select t_check((select count(*) from torneo_convocados where partido_id = :'p1' and nombre = 'Nuevo') = 1, 'quien se apunta en directo queda en la lista');
select t_check((select count(*) from torneo_arbitro_eventos where partido_id = :'p1' and not borrado) = 8, 'guardar no duplica los apuntes');
-- El sancionado no sale en el siguiente
set role authenticated;
select t_check(not exists (select 1 from jsonb_array_elements(torneo_convocados_ver(:'p2') -> 'equipos') e, jsonb_array_elements(e -> 'jugadores') j where j ->> 'nombre' = 'Oriol'), 'el sancionado no se puede marcar');
select t_check(exists (select 1 from jsonb_array_elements(torneo_convocados_ver(:'p2') -> 'equipos') e where e -> 'sancionados' ? 'Oriol'), 'se dice quién está sancionado');
select t_debe_fallar(format('select torneo_convocados_guardar(%L, %L)', :'p2', jsonb_build_array(jsonb_build_object('equipo', :otro, 'id', :'oriol'))), 'ni marcándolo a la fuerza');
-- Una versión anterior de la app guarda el acta a su manera: los apuntes se rehacen
select torneo_guardar_goles(:'p1', :'su', jsonb_build_array(jsonb_build_object('miembro_id', :'joan', 'goles', 1), jsonb_build_object('miembro_id', :'oriol', 'amarillas', 1)));
select t_check((select count(*) from jsonb_array_elements(arbitro_datos(:'p1') -> 'eventos') x where not (x ->> 'borrado')::boolean and x ->> 'jugada' = '_roja') = 0, 'los apuntes siguen al acta');
select t_check((select sum((x ->> 'valor')::int) from jsonb_array_elements(arbitro_datos(:'p1') -> 'eventos') x where not (x ->> 'borrado')::boolean and x ->> 'tipo' = 'gol' and (x ->> 'equipo')::int = :mi) = 3, 'con el gol sin autor');
-- Quitar el resultado vacía el acta
select torneo_resultado(:'p1');
reset role;
select t_check(not exists (select 1 from torneo_goles where partido_id = :'p1') and not exists (select 1 from torneo_arbitro_eventos where partido_id = :'p1' and not borrado), 'quitar el resultado vacía el acta');
select '0114 OK';
