-- 0112 · Anti-trampa del Fantasy, deportes de puntos, avisos traducidos, calendario y exentos públicos
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select p.id as org from perfiles p order by p.id limit 1 \gset
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa Basket","deporte":"baloncesto"}') as tor \gset
reset role;
select codigo as cod from torneos where id = :'tor' \gset
set role authenticated;
select t_equipo(:'cod', 'Aros') as eq \gset
select t_equipo(:'cod', 'Tableros') as ri \gset
select torneo_generar_calendario(:'tor', current_date + 1, null, null);
reset role;
select id as pa, (local = :'eq') as eqloc from torneo_partidos where torneo_id = :'tor' limit 1 \gset
set role authenticated;
select t_debe_fallar(format('select torneo_resultado(%L, 70::smallint, 70::smallint)', :'pa'), 'en baloncesto no hay empate');
-- Trampa: fichar cuando el partido ya empezó
reset role;
update torneo_partidos set fecha_hora = now() - interval '2 hours' where id = :'pa';
insert into torneo_fantasy_fichas (torneo_id, perfil_id, equipo_id, clave, nombre, desde) values
  (:'tor', :'org', :'eq', 'tarde', 'Tarde', now() - interval '1 hour'),
  (:'tor', :'org', :'eq', 'pronto', 'Pronto', now() - interval '1 day');
set role authenticated;
select torneo_resultado(:'pa', 78::smallint, 65::smallint);
select torneo_guardar_goles(:'pa', :'eq', '[{"nombre":"Tarde","goles":60},{"nombre":"Pronto","goles":20,"asistencias":3}]');
reset role;
select t_check((select _torneo_pts_ficha(f) from torneo_fantasy_fichas f where torneo_id = :'tor' and clave = 'tarde') = 0, 'fichado con el partido empezado: 0');
-- 1 + 20 × 0,5 + 3 × 1 = 14
select t_check((select _torneo_pts_ficha(f) from torneo_fantasy_fichas f where torneo_id = :'tor' and clave = 'pronto') = 14, 'puntos de baloncesto');
select t_check(exists (select 1 from torneo_goles where partido_id = :'pa' and goles = 60), 'más de 50 puntos por jugador');
-- Avisos
select t_check(traducir_aviso('Ya hay semifinales en Copa X', 'en') = 'Copa X: the semi-finals – fixtures are set', 'aviso de ronda en inglés');
select t_check(traducir_aviso('Resultado: A 2 – 1 B', 'ca') = 'Resultat: A 2 – 1 B', 'resultado en catalán');
select t_check(traducir_aviso('Mañana juegas en Copa X', 'fr') = 'Tu joues demain dans Copa X', 'recordatorio en francés');
select t_check(traducir_aviso('Tu equipo ya está inscrito', 'de') = 'Dein Team ist angemeldet', 'inscrito en alemán');
select t_check(traducir_aviso('Ya hay ' || _torneo_nombre_ronda(0) || ' en X', 'it') like 'X: la finale per il 3%', 'aviso del 3.er puesto');
-- Calendario de la liga con el partido del torneo (escenarios anteriores: liga inscrita)
select e.liga_id as li, p.id as pt from torneo_equipos e join torneo_partidos p on e.id in (p.local, p.visitante)
 where e.estado = 'inscrito' and exists (select 1 from miembros m where m.liga_id = e.liga_id and m.estado = 'activo') limit 1 \gset
update torneo_partidos set fecha_hora = now() + interval '2 days' where id = :'pt';
update miembros set token_calendario = repeat('t', 40) where id = (select id from miembros where liga_id = :'li' and estado = 'activo' limit 1);
select t_check(calendario_ics(repeat('t', 40)) like '%UID:' || :'pt' || '%', 'el partido del torneo sale en el calendario');
-- Exentos en el enlace público
update torneos set publico = true where nombre = 'Copa Seis';
select token_publico as tok from torneos where nombre = 'Copa Seis' limit 1 \gset
select set_config('request.jwt.claim.sub', '', false);
set role anon;
select t_check(jsonb_array_length(torneo_publico(:'tok') -> 'exentos') = 2, 'exentos en el enlace público');
reset role;
