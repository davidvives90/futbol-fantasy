-- 0100 · Base multideporte
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select t_check((select count(*) from deportes) >= 11, 'catálogo de deportes');
select t_check((select count(*) from ligas where deporte <> 'futbol') = 0, 'las ligas existentes siguen siendo de fútbol');
select l.id as li from ligas l where exists (select 1 from miembros m where m.liga_id = l.id and m.rol <> 'admin' and m.perfil_id is not null) order by l.id limit 1 \gset
-- Una liga de fútbol: sin jugadas, puntos_jugadas = 0
select t_check(jsonb_array_length(reglas_deporte(:'li') -> 'jugadas') = 0, 'fútbol: sin jugadas extra');
update ligas set deporte = 'baloncesto', reglas_deporte = '{"periodos": 2, "jugadas": {"triple": {"fantasy": 4}, "falta": {"activa": false}}}' where id = :'li';
select t_check((reglas_deporte(:'li') ->> 'periodos')::int = 2, 'la liga cambia los periodos');
select t_check((reglas_deporte(:'li') ->> 'min_periodo')::int = 10, 'lo no cambiado viene de la ficha');
select t_check(puntos_jugadas(:'li', '{"triple": 2, "canasta": 3, "falta": 4}') = 2 * 4 + 3 * 2, 'triple a 4 (cambiado), canasta a 2, falta desactivada');
select t_check(puntos_jugadas(:'li', '{}') = 0, 'sin jugadas, 0');
-- Un miembro que no es admin no puede cambiar el deporte
select m.perfil_id as pe from miembros m where m.liga_id = :'li' and m.rol <> 'admin' and m.perfil_id is not null limit 1 \gset
select set_config('request.jwt.claim.sub', :'pe', false);
select t_debe_fallar(format('update ligas set deporte = %L where id = %L', 'voleibol', :'li'), 'solo el admin cambia el deporte');
reset role;
select set_config('request.jwt.claim.sub', '', false);
update ligas set deporte = 'futbol', reglas_deporte = '{}' where id = :'li';
