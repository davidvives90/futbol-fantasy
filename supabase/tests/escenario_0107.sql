-- 0107 · mis estadísticas de todas mis ligas
\set ON_ERROR_STOP 1
reset role;
select m.perfil_id as yo from miembros m join puntos_fantasy pf on pf.miembro_id = m.id
 where m.perfil_id is not null and m.estado = 'activo' group by m.perfil_id order by count(*) desc limit 1 \gset
select set_config('request.jwt.claim.sub', :'yo', false);
set role authenticated;
select mis_estadisticas_todas() as r \gset
select t_check((:'r'::jsonb -> 'totales' ->> 'pj')::int > 0, 'suma partidos');
select t_check((select sum((x ->> 'pj')::int) from jsonb_array_elements(:'r'::jsonb -> 'ligas') x) = (:'r'::jsonb -> 'totales' ->> 'pj')::int,
               'el total es la suma de las ligas');
select t_check(:'r'::jsonb -> 'fiabilidad' ? 'dijo', 'trae la fiabilidad');
reset role;
select 'escenario_0107 OK';
