-- 0128 · Corregir quién jugó
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
begin;
select l.id as li, m.perfil_id as ad from ligas l join miembros m on m.liga_id = l.id and m.rol = 'admin' and m.estado = 'activo' and m.perfil_id is not null
 where l.deporte = 'futbol' and (select count(*) from miembros x where x.liga_id = l.id and x.estado in ('activo', 'pendiente_registro') and not x.espectador) >= 8 order by l.id limit 1 \gset
select set_config('request.jwt.claim.sub', :'ad', true);
update ligas set modo_cobro = 'por_partido', redondeo = 0, modo_valoracion = 'podio', quien_rellena = 'jugadores' where id = :'li';
select crear_partido(:'li', now() + interval '2 hours', 42, 6::smallint, 2::smallint, null, true) as p \gset
select array_agg(id order by id) as ms from (select id from miembros where liga_id = :'li' and estado in ('activo', 'pendiente_registro') and not espectador order by (perfil_id is null), id limit 8) x \gset
delete from convocatorias where partido_id = :'p';
insert into convocatorias (partido_id, miembro_id, estado) select :'p', x, 'confirmado' from unnest((:'ms'::uuid[])[1:6]) x;
select guardar_equipos(:'p', jsonb_build_object((:'ms'::uuid[])[1], 1, (:'ms'::uuid[])[2], 1, (:'ms'::uuid[])[3], 1, (:'ms'::uuid[])[4], 2, (:'ms'::uuid[])[5], 2, (:'ms'::uuid[])[6], 2));
select t_debe_fallar(format('select corregir_convocatoria(%L, ''{}'')', :'p'), 'antes de jugarse se cambia en la convocatoria');
select marcar_jugado(:'p');
select t_check((select count(*) = 6 and sum(importe) = -42 from movimientos where partido_id = :'p'), 'seis cargos de 7');
insert into votos_podio (partido_id, liga_id, votante_id, votado_id, puesto) values
 (:'p', :'li', (:'ms'::uuid[])[1], (:'ms'::uuid[])[6], 1), (:'p', :'li', (:'ms'::uuid[])[1], (:'ms'::uuid[])[3], 2), (:'p', :'li', (:'ms'::uuid[])[6], (:'ms'::uuid[])[1], 1);
delete from notificaciones where true;
-- El 6 no jugó; jugaron el 7 y el 8, y el 2 iba en el otro equipo
select corregir_convocatoria(:'p', jsonb_build_object((:'ms'::uuid[])[1], 1, (:'ms'::uuid[])[2], 2, (:'ms'::uuid[])[3], 1, (:'ms'::uuid[])[4], 2, (:'ms'::uuid[])[5], 2, (:'ms'::uuid[])[7], 1, (:'ms'::uuid[])[8], 1));
select t_check((select array_agg(miembro_id order by miembro_id) from convocatorias where partido_id = :'p' and estado = 'confirmado')
  = (select array_agg(x order by x) from unnest((:'ms'::uuid[])[1:5] || (:'ms'::uuid[])[7:8]) x), 'la lista buena, aunque sean más que las plazas');
select t_check((select equipo = 2 from convocatorias where partido_id = :'p' and miembro_id = (:'ms'::uuid[])[2]), 'cambia de equipo');
select t_check((select estado = 'baja' and equipo is null from convocatorias where partido_id = :'p' and miembro_id = (:'ms'::uuid[])[6]), 'el que no jugó sale');
select t_check((select count(*) = 7 and sum(importe) = -42 and count(distinct miembro_id) = 7 from movimientos where partido_id = :'p'), 'siete cargos de 6');
select t_check((select count(*) = 1 from votos_podio where partido_id = :'p'), 'fuera sus votos y los que recibió; el resto queda');
select t_check((select estado = 'post_partido' and votacion_cierra is not null from partidos where id = :'p'), 'la votación sigue abierta');
select t_check(not exists (select 1 from notificaciones n join miembros m on m.perfil_id = n.perfil_id where m.id = any((:'ms'::uuid[])[1:6])), 'solo se avisa a los que entran');
select t_debe_fallar(format('select corregir_convocatoria(%L, %L)', :'p', jsonb_build_object((:'ms'::uuid[])[1], 1)), 'ningún equipo vacío');
-- Repetirlo igual no cambia nada
select corregir_convocatoria(:'p', (select jsonb_object_agg(miembro_id, equipo) from convocatorias where partido_id = :'p' and estado = 'confirmado'));
select t_check((select count(*) = 7 from movimientos where partido_id = :'p'), 'sin cobros repetidos');
-- Quien no es administrador, no
select set_config('request.jwt.claim.sub', (select id::text from perfiles where id not in (select perfil_id from masters) and id not in (select perfil_id from miembros where liga_id = :'li' and perfil_id is not null) limit 1), true);
select t_debe_fallar(format('select corregir_convocatoria(%L, ''{}'')', :'p'), 'solo administradores');
rollback;
