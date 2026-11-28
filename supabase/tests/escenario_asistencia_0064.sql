-- 0064 · Asistencia completa
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select p.liga_id as lg from partidos p where p.estado = 'cerrado' group by p.liga_id order by count(*) desc limit 1 \gset
select m.perfil_id as u from miembros m where m.liga_id = :'lg' and m.perfil_id is not null limit 1 \gset
select set_config('request.jwt.claim.sub', :'u', false);
set role authenticated;
select historial_asistencia(:'lg', 1000) as h \gset
select t_check((:'h'::jsonb ->> 'total_partidos')::int = (select count(*) from partidos where liga_id = :'lg'
                and estado in ('jugado', 'post_partido', 'en_revision', 'cerrado')), 'cuenta todos los partidos jugados');
select t_check((select bool_and((x ->> 'total_jugados')::int >= (x ->> 'jugados')::int and (x ->> 'racha')::int <= (x ->> 'total_jugados')::int)
                  from jsonb_array_elements(:'h'::jsonb -> 'miembros') x), 'totales coherentes');
select t_check(jsonb_array_length(historial_asistencia(:'lg', 1) -> 'partidos') <= 1, 'periodo elegible');
reset role;
