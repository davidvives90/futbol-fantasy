-- 0099 · estadisticas_partidos
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select p.liga_id as li, m.perfil_id as pe from puntos_fantasy pf join partidos p on p.id = pf.partido_id
  join miembros m on m.liga_id = p.liga_id and m.perfil_id is not null and m.estado = 'activo' limit 1 \gset
select set_config('request.jwt.claim.sub', :'pe', false);
set role authenticated;
select jsonb_array_length(estadisticas_partidos(:'li') -> 'partidos') > 0 as hay \gset
select t_check(:'hay'::boolean, 'devuelve partidos jugados');
select t_check(jsonb_array_length(estadisticas_partidos(:'li') -> 'filas') > 0, 'devuelve filas por jugador');
select t_check((estadisticas_partidos(:'li') ->> 'duracion')::int > 0, 'duración del partido');
reset role;
select p.id as otro from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) limit 1 \gset
select set_config('request.jwt.claim.sub', :'otro', false);
set role authenticated;
select t_debe_fallar(format('select estadisticas_partidos(%L)', :'li'), 'de fuera de la liga no ve nada');
reset role;
select set_config('request.jwt.claim.sub', '', false);
