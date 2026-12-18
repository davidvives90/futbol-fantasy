-- 0095 · Modo árbitro: apuntar goles, deshacer, enviar el acta (oficial) y vincular el reloj
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select p.id as pa, p.liga_id as la from partidos p
 where p.estado = 'equipos_hechos' and exists (select 1 from encuentros e where e.partido_id = p.id)
   and (select count(distinct equipo) from convocatorias c where c.partido_id = p.id and c.equipo is not null and c.estado = 'confirmado') >= 2
 limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'la' and m.rol = 'admin' and m.estado = 'activo' and m.perfil_id is not null limit 1 \gset
update partidos set fecha_hora = now() - interval '1 hour' where id = :'pa';
select n as en, equipo_local as el, equipo_visitante as ev from encuentros where partido_id = :'pa' order by n limit 1 \gset
select miembro_id as g1 from convocatorias where partido_id = :'pa' and equipo = :el and estado = 'confirmado' order by miembro_id limit 1 \gset
select miembro_id as g2 from convocatorias where partido_id = :'pa' and equipo = :el and estado = 'confirmado' order by miembro_id offset 1 limit 1 \gset
select miembro_id as r1 from convocatorias where partido_id = :'pa' and equipo = :ev and estado = 'confirmado' order by miembro_id limit 1 \gset
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select t_check(arbitro_puedo(:'pa'), 'el admin puede arbitrar');
select t_check(jsonb_array_length(arbitro_datos(:'pa') -> 'jugadores') > 0, 'datos con jugadores');
select t_check((arbitro_datos(:'pa') ->> 'oficial')::boolean, 'el admin es oficial');
select arbitro_anotar(:'pa', jsonb_build_array(
  jsonb_build_object('id', '11111111-1111-4111-8111-111111111111', 'n', :en, 'equipo', :el, 'tipo', 'gol', 'autor_id', :'g1', 'asistente_id', :'g2', 'minuto', 3),
  jsonb_build_object('id', '22222222-2222-4222-8222-222222222222', 'n', :en, 'equipo', :el, 'tipo', 'autogol', 'autor_id', :'r1'),
  jsonb_build_object('id', '33333333-3333-4333-8333-333333333333', 'n', :en, 'equipo', :ev, 'tipo', 'gol'),
  jsonb_build_object('id', '44444444-4444-4444-8444-444444444444', 'n', :en, 'equipo', :ev, 'tipo', 'gol', 'autor_id', :'r1')));
-- reenvío (sin conexión) y deshacer el último
select arbitro_anotar(:'pa', jsonb_build_array(
  jsonb_build_object('id', '11111111-1111-4111-8111-111111111111', 'n', :en, 'equipo', :el, 'tipo', 'gol', 'autor_id', :'g1', 'asistente_id', :'g2', 'minuto', 3),
  jsonb_build_object('id', '44444444-4444-4444-8444-444444444444', 'n', :en, 'equipo', :ev, 'tipo', 'gol', 'autor_id', :'r1', 'borrado', true)));
select t_debe_fallar($$select arbitro_anotar('$$ || :'pa' || $$', '[{"id":"55555555-5555-4555-8555-555555555555","n":$$ || :en || $$,"equipo":$$ || :el || $$,"tipo":"gol","autor_id":"$$ || :'r1' || $$"}]')$$, 'goleador de otro equipo');
reset role;
select t_check((select count(*) from arbitro_eventos where partido_id = :'pa') = 4, 'sin duplicados');
select t_check((select count(*) from arbitro_eventos where partido_id = :'pa' and not borrado) = 3, 'deshacer');
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select arbitro_enviar(:'pa', array[:en]::smallint[]);
reset role;
select t_check((select estado::text from partidos where id = :'pa') = 'post_partido', 'el partido pasa a post-partido');
select t_check(valor_resuelto(:'pa', 'encuentro', :en::smallint, null, 'goles_local') = 2, 'resultado local fijado (gol + autogol)');
select t_check(valor_resuelto(:'pa', 'encuentro', :en::smallint, null, 'goles_visitante') = 1, 'resultado visitante fijado');
select t_check(valor_resuelto(:'pa', 'jugador', null, :'g1', 'goles') = 1, 'gol del goleador fijado');
select t_check(valor_resuelto(:'pa', 'jugador', null, :'g2', 'asistencias') = 1, 'asistencia fijada');
select t_check(valor_resuelto(:'pa', 'jugador', null, :'r1', 'autogoles') = 1, 'autogol fijado');
select t_check(valor_resuelto(:'pa', 'jugador', null, :'r1', 'goles') is null, 'equipo con gol sin goleador: no se fijan sus ceros');
-- Reloj: código de un solo uso
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select reloj_codigo() as cod \gset
reset role;
select t_check(length(:'cod') = 8, 'código de 8 cifras');
select t_check(reloj_canjear(:'cod') = :'ad'::uuid, 'el reloj canjea el código');
select t_check(reloj_canjear(:'cod') is null, 'y solo una vez');
select 'escenario_0095 OK';
