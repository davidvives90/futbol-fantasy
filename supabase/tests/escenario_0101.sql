-- 0101 · Modo árbitro en otros deportes (baloncesto): jugadas con su valor, asistencias y jugadas en el acta
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as la from ligas l
 where (select count(*) from miembros m where m.liga_id = l.id and m.estado = 'activo') >= 4
   and exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null)
 order by l.id limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'la' and m.rol = 'admin' and m.estado = 'activo' and m.perfil_id is not null limit 1 \gset
update ligas set deporte = 'baloncesto', reglas_deporte = '{}' where id = :'la';
insert into partidos (liga_id, fecha_hora, plazas) values (:'la', now() - interval '1 hour', 10) returning id as pa \gset
select (array_agg(id order by id))[1] as g1, (array_agg(id order by id))[2] as g2, (array_agg(id order by id))[3] as r1,
       (array_agg(id order by id))[4] as r2
  from miembros where liga_id = :'la' and estado = 'activo' \gset
insert into convocatorias (partido_id, miembro_id, estado, equipo) values
  (:'pa', :'g1', 'confirmado', 1), (:'pa', :'g2', 'confirmado', 1), (:'pa', :'r1', 'confirmado', 2), (:'pa', :'r2', 'confirmado', 2)
on conflict (partido_id, miembro_id) do update set estado = 'confirmado', equipo = excluded.equipo;
insert into encuentros (partido_id, n, equipo_local, equipo_visitante) values (:'pa', 1, 1, 2)
on conflict do nothing;
update partidos set estado = 'equipos_hechos' where id = :'pa';
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select t_check(arbitro_datos(:'pa') ->> 'deporte' = 'baloncesto', 'el árbitro recibe el deporte');
select t_check(jsonb_array_length(arbitro_datos(:'pa') -> 'reglas' -> 'jugadas') > 0, 'y sus jugadas');
select arbitro_anotar(:'pa', jsonb_build_array(
  jsonb_build_object('id', 'a1111111-1111-4111-8111-111111111111', 'n', 1, 'equipo', 1, 'tipo', 'jugada', 'jugada', 'canasta', 'autor_id', :'g1', 'asistente_id', :'g2', 'valor', 99),
  jsonb_build_object('id', 'a2222222-2222-4222-8222-222222222222', 'n', 1, 'equipo', 1, 'tipo', 'jugada', 'jugada', 'triple', 'autor_id', :'g1'),
  jsonb_build_object('id', 'a3333333-3333-4333-8333-333333333333', 'n', 1, 'equipo', 1, 'tipo', 'jugada', 'jugada', 'rebote', 'autor_id', :'g2', 'asistente_id', :'g1'),
  jsonb_build_object('id', 'a4444444-4444-4444-8444-444444444444', 'n', 1, 'equipo', 2, 'tipo', 'jugada', 'jugada', 'tiro_libre', 'autor_id', :'r1')));
select t_debe_fallar($$select arbitro_anotar('$$ || :'pa' || $$', '[{"id":"a5555555-5555-4555-8555-555555555555","n":1,"equipo":1,"tipo":"jugada","jugada":"chilena"}]')$$, 'jugada que no existe');
reset role;
select t_check((select valor from arbitro_eventos where id = 'a1111111-1111-4111-8111-111111111111') = 2, 'el valor lo pone el servidor (canasta = 2)');
select t_check((select asistente_id from arbitro_eventos where id = 'a3333333-3333-4333-8333-333333333333') is null, 'una jugada sin valor no lleva asistencia');
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select arbitro_enviar(:'pa', array[1]::smallint[]);
reset role;
select t_check(valor_resuelto(:'pa', 'encuentro', 1::smallint, null, 'goles_local') = 5, 'marcador: canasta + triple = 5');
select t_check(valor_resuelto(:'pa', 'encuentro', 1::smallint, null, 'goles_visitante') = 1, 'marcador rival: tiro libre = 1');
select t_check(valor_resuelto(:'pa', 'jugador', null, :'g1', 'goles') = 5, 'puntos del jugador');
select t_check(valor_resuelto(:'pa', 'jugador', null, :'g2', 'asistencias') = 1, 'asistencia');
-- Acta: las jugadas se cuentan solas
insert into acta_jugador (partido_id, miembro_id) values (:'pa', :'g1') on conflict (partido_id, miembro_id) do nothing;
insert into acta_jugador (partido_id, miembro_id) values (:'pa', :'g2') on conflict (partido_id, miembro_id) do nothing;
select t_check((select jugadas from acta_jugador where partido_id = :'pa' and miembro_id = :'g1') = '{"canasta": 1, "triple": 1}'::jsonb, 'jugadas en el acta');
select t_check((select jugadas from acta_jugador where partido_id = :'pa' and miembro_id = :'g2') = '{"rebote": 1, "asistencia": 1}'::jsonb, 'rebote y asistencia');
select t_check(puntos_jugadas(:'la', (select jugadas from acta_jugador where partido_id = :'pa' and miembro_id = :'g1')) = 5, 'Fantasy: 2 + 3');
-- Sets (voleibol): el marcador son los sets
update ligas set deporte = 'voleibol' where id = :'la';
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select arbitro_anotar(:'pa', jsonb_build_array(
  jsonb_build_object('id', 'b1111111-1111-4111-8111-111111111111', 'n', 1, 'equipo', 2, 'tipo', 'set'),
  jsonb_build_object('id', 'b2222222-2222-4222-8222-222222222222', 'n', 1, 'equipo', 2, 'tipo', 'jugada'),
  jsonb_build_object('id', 'a1111111-1111-4111-8111-111111111111', 'n', 1, 'equipo', 1, 'tipo', 'jugada', 'jugada', 'remate', 'autor_id', :'g1', 'borrado', true),
  jsonb_build_object('id', 'a2222222-2222-4222-8222-222222222222', 'n', 1, 'equipo', 1, 'tipo', 'jugada', 'jugada', 'ace', 'autor_id', :'g1', 'borrado', true),
  jsonb_build_object('id', 'a3333333-3333-4333-8333-333333333333', 'n', 1, 'equipo', 1, 'tipo', 'jugada', 'jugada', 'remate', 'autor_id', :'g2', 'borrado', true),
  jsonb_build_object('id', 'a4444444-4444-4444-8444-444444444444', 'n', 1, 'equipo', 2, 'tipo', 'jugada', 'jugada', 'remate', 'autor_id', :'r1', 'borrado', true)));
select (arbitro_enviar(:'pa', array[1]::smallint[]) -> 'resultados' -> 0) as res \gset
reset role;
select t_check((:'res'::jsonb ->> 'goles_visitante')::int = 1 and (:'res'::jsonb ->> 'goles_local')::int = 0, 'voleibol: cuentan los sets, no los puntos');
update ligas set deporte = 'futbol' where id = :'la';
delete from partidos where id = :'pa';
select 'escenario_0101 OK';
