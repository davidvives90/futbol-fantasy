-- 0065 · Asistencia con jugadores de liga sin app
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select p.liga_id as lg from partidos p where p.estado = 'cerrado' group by p.liga_id order by count(*) desc limit 1 \gset
select m.perfil_id as u from miembros m where m.liga_id = :'lg' and m.perfil_id is not null limit 1 \gset
-- Un jugador de liga sin app que jugó el último partido
insert into miembros (liga_id, nombre_provisional, estado, rol) values (:'lg', 'Sin App', 'pendiente_registro', 'jugador') returning id as sa \gset
insert into convocatorias (partido_id, miembro_id, estado, equipo)
select id, :'sa', 'confirmado', 1 from partidos where liga_id = :'lg' and estado = 'cerrado' order by fecha_hora desc limit 1;
alter table convocatorias disable trigger user;
update convocatorias set estado = 'confirmado', equipo = 1 where miembro_id = :'sa';
alter table convocatorias enable trigger user;
select estado from convocatorias where miembro_id = :'sa';
select set_config('request.jwt.claim.sub', :'u', false);
set role authenticated;
select historial_asistencia(:'lg', 1000) as h \gset
select t_check(exists (select 1 from jsonb_array_elements(:'h'::jsonb -> 'miembros') x
                        where x ->> 'miembro_id' = :'sa' and (x ->> 'real')::boolean = false and (x ->> 'total_jugados')::int = 1),
               'el jugador sin app aparece con su partido');
reset role;
delete from convocatorias where miembro_id = :'sa';
delete from miembros where id = :'sa';
