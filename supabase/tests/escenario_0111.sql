-- 0111 · Partidos de torneo en la liga, cuota a la caja y Fantasy del torneo
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as li from ligas l
 where l.deporte = 'futbol' and exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null)
   and exists (select 1 from miembros m where m.liga_id = l.id and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador)
 order by l.nombre limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'li' and m.rol = 'admin' and m.perfil_id is not null order by m.perfil_id limit 1 \gset
select m.perfil_id as ju, m.id as jum from miembros m where m.liga_id = :'li' and m.rol <> 'admin' and m.perfil_id is not null
   and m.estado = 'activo' and not m.espectador order by m.perfil_id limit 1 \gset
select p.id as esp from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id)
 order by p.id limit 1 \gset
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa Fantasy","cuota_equipo":120}') as tor \gset
reset role;
select codigo as cod from torneos where id = :'tor' \gset
set role authenticated;
select inscribir_equipo(:'cod', null, :'li') as eq \gset
select inscribir_equipo(:'cod', 'Rivales', null) as ri \gset
select torneo_generar_calendario(:'tor', current_date + 1, null, null);
-- La cuota a la caja, una vez
select torneo_cuota_a_caja(:'eq');
select t_debe_fallar(format('select torneo_cuota_a_caja(%L)', :'eq'), 'la cuota no se apunta dos veces');
reset role;
select t_check(exists (select 1 from caja_extras where liga_id = :'li' and concepto = 'Inscripción Copa Fantasy' and importe = 120), 'gasto en la caja');
-- El jugador ve el partido en su liga y responde
select set_config('request.jwt.claim.sub', :'ju', false);
set role authenticated;
select t_check(exists (select 1 from jsonb_array_elements(partidos_torneo_liga(:'li')) x where x ->> 'torneo_id' = :'tor'), 'el partido del torneo sale en la liga');
select x ->> 'id' as pa from jsonb_array_elements(partidos_torneo_liga(:'li')) x where x ->> 'torneo_id' = :'tor' \gset
select torneo_responder(:'pa', true);
select t_check(exists (select 1 from jsonb_array_elements(partidos_torneo_liga(:'li')) x where x ->> 'id' = :'pa' and (x ->> 'mi')::boolean and (x ->> 'van')::int = 1), 'mismo Voy');
-- Fantasy: el jugador ficha a uno de su liga y a un rival
select t_check(jsonb_array_length(torneo_fantasy(:'tor') -> 'mercado') >= 2, 'hay mercado');
select torneo_fantasy_fichar(:'tor', :'eq', :'jum');
reset role;
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select torneo_resultado(:'pa', 2::smallint, 0::smallint);
select torneo_guardar_goles(:'pa', :'eq', format('[{"miembro_id":"%s","nombre":"x","goles":2,"mvp":true}]', :'jum')::jsonb);
reset role;
select set_config('request.jwt.claim.sub', :'ju', false);
set role authenticated;
-- 1 + 2×3 + 5 = 12, capitán (el primero) ×2 = 24
select t_check((select (x ->> 'puntos')::int from jsonb_array_elements(torneo_fantasy(:'tor') -> 'ranking') x where (x ->> 'yo')::boolean) = 24, 'puntos con capitán');
select t_check(torneo_fantasy(:'tor') ->> 'grupo' <> 'Espectadores', 'mini-liga de su equipo');
select t_debe_fallar(format('select torneo_fantasy_fichar(%L, %L, %L)', :'tor', :'eq', :'jum'), 'no se ficha dos veces');
select torneo_fantasy_vender(:'tor', :'eq', :'jum');
select t_check(jsonb_array_length(torneo_fantasy(:'tor') -> 'mi_equipo') = 0, 'vendido');
select t_check((select (x ->> 'puntos')::int from jsonb_array_elements(torneo_fantasy(:'tor') -> 'ranking') x where (x ->> 'yo')::boolean) = 24, 'los puntos ganados se quedan');
-- Espectador
select set_config('request.jwt.claim.sub', :'esp', false);
select unirse_torneo(:'cod');
select t_check(torneo_fantasy(:'tor') ->> 'grupo' = 'Espectadores', 'el espectador juega en su mini-liga');
select torneo_fantasy_fichar(:'tor', :'eq', :'jum');
select t_check((select (x ->> 'puntos')::int from jsonb_array_elements(torneo_fantasy(:'tor') -> 'ranking') x where (x ->> 'yo')::boolean) = 0, 'lo de antes de ficharlo no cuenta');
reset role;
