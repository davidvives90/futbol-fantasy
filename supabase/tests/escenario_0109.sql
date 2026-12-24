-- 0109 · Acta por jugador, sanciones y rankings
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select p.id as org from perfiles p order by p.id limit 1 \gset
select p.id as del from perfiles p where p.id <> :'org' order by p.id limit 1 \gset
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa Actas","vueltas":2}') as tor \gset
reset role;
select codigo as cod from torneos where id = :'tor' \gset
set role authenticated;
select inscribir_equipo(:'cod', 'Azules', null) as az \gset
select inscribir_equipo(:'cod', 'Rojos', null) as ro \gset
select torneo_editar(:'tor', '{"amarillas_ciclo":2,"sancion_roja":2}');
select torneo_generar_calendario(:'tor', current_date, null, null);
reset role;
update torneo_equipos set delegado = :'del' where id = :'ro';
select id as p1 from torneo_partidos where torneo_id = :'tor' order by jornada limit 1 \gset
select id as p2 from torneo_partidos where torneo_id = :'tor' order by jornada desc limit 1 \gset
update torneo_partidos set fecha_hora = now() - interval '7 days' where id = :'p1';
update torneo_partidos set fecha_hora = now() + interval '7 days' where id = :'p2';
select (local = :'az') as azl from torneo_partidos where id = :'p1' \gset
set role authenticated;
select torneo_resultado(:'p1', case when :'azl' then 2 else 1 end::smallint, case when :'azl' then 1 else 2 end::smallint);
select torneo_guardar_goles(:'p1', :'az', '[{"nombre":"Pep","goles":2,"mvp":true},{"nombre":"Gus","portero":true},{"nombre":"Lio","amarillas":1}]');
select torneo_guardar_goles(:'p1', :'ro', '[{"nombre":"Joan","goles":1,"amarillas":2},{"nombre":"Mar","roja":true,"mvp":true}]');
reset role;
select t_check((select count(*) from torneo_goles g join torneo_partidos p on p.id = g.partido_id where p.id = :'p1' and g.mvp) = 1, 'un solo MVP por partido');
select t_check((select tarjetas_local + tarjetas_visitante from torneo_partidos where id = :'p1') = 1 + 4, 'tarjetas del acta al juego limpio');
set role authenticated;
select t_check(exists (select 1 from jsonb_array_elements(torneo_jugadores(:'tor')) x where x ->> 'nombre' = 'Joan' and (x ->> 'sancion')::int = 2), 'doble amarilla: 2 partidos');
select t_check(exists (select 1 from jsonb_array_elements(torneo_jugadores(:'tor')) x where x ->> 'nombre' = 'Mar' and (x ->> 'sancion')::int = 2 and (x ->> 'rojas')::int = 1), 'roja: 2 partidos');
select t_check(exists (select 1 from jsonb_array_elements(torneo_jugadores(:'tor')) x where x ->> 'nombre' = 'Lio' and (x ->> 'sancion')::int = 0), 'una amarilla: nada');
select t_check(exists (select 1 from jsonb_array_elements(torneo_jugadores(:'tor')) x where x ->> 'nombre' = 'Gus' and (x ->> 'porteria_gc')::int = 1 and (x ->> 'porteria_pj')::int = 1), 'portería: 1 en contra');
select t_check(exists (select 1 from jsonb_array_elements(torneo_jugadores(:'tor')) x where x ->> 'nombre' = 'Mar' and (x ->> 'mvp')::int = 1), 'MVP: vale el último');
select t_check(jsonb_array_length(torneo_goles_partido(:'p2') -> 'sancionados') = 2, 'sancionados en el próximo partido');
-- El delegado no toca tarjetas ni MVP
select set_config('request.jwt.claim.sub', :'del', false);
select torneo_guardar_goles(:'p1', :'ro', '[{"nombre":"Joan","goles":3,"amarillas":0},{"nombre":"Mar","roja":false}]');
reset role;
select t_check((select amarillas from torneo_goles where partido_id = :'p1' and nombre = 'Joan') = 2, 'el delegado no quita amarillas');
select t_check((select roja from torneo_goles where partido_id = :'p1' and nombre = 'Mar'), 'el delegado no quita rojas');
select t_check((select goles from torneo_goles where partido_id = :'p1' and nombre = 'Joan') = 3, 'el delegado sí cambia goles');
-- Cumplida: tras jugar el segundo partido baja la sanción
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select torneo_resultado(:'p2', 0::smallint, 0::smallint);
select t_check(exists (select 1 from jsonb_array_elements(torneo_jugadores(:'tor')) x where x ->> 'nombre' = 'Joan' and (x ->> 'sancion')::int = 1), 'cumple un partido');
reset role;
