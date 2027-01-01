-- 0130 · Ligas públicas, tablas por deporte
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
begin;
select l.id as li, m.perfil_id as ad from ligas l join miembros m on m.liga_id = l.id and m.rol = 'admin' and m.estado = 'activo' and m.perfil_id is not null
 where exists (select 1 from puntos_fantasy pf join partidos p on p.id = pf.partido_id where p.liga_id = l.id) order by l.id limit 1 \gset
select set_config('request.jwt.claim.sub', :'ad', true);
select t_debe_fallar('select liga_publica(''no-existe'')', 'sin enlace no se ve');
update ligas set nombre = 'Los Jueves del Poblé ⚽' where id = :'li';
select liga_enlace_publico(:'li', true) ->> 'token' as tk \gset
select t_check(:'tk' = 'los-jueves-del-poble', 'enlace legible');
set local role anon;
select set_config('request.jwt.claim.sub', '', true);
select liga_publica(:'tk')::text as pub \gset
reset role;
select t_check(jsonb_array_length(:'pub'::jsonb -> 'filas') > 0 and jsonb_array_length(:'pub'::jsonb -> 'resultados') > 0, 'sin cuenta: tabla y resultados');
select t_check(:'pub' not like '%nota%' and :'pub' not like '%"pts"%' and :'pub' not like '%telefono%'
   and not exists (select 1 from miembros m where m.liga_id = :'li' and position(m.id::text in :'pub') > 0)
   and not exists (select 1 from miembros m join perfiles p on p.id = m.perfil_id where m.liga_id = :'li' and length(p.telefono) > 5 and position(p.telefono in :'pub') > 0), 'ni notas, ni teléfonos, ni identificadores');
select t_check(_nombre_publico('Marc Soler Puig', 'inicial') = 'Marc S.' and _nombre_publico('Gommy', 'inicial') = 'Gommy' and _nombre_publico('Marc Soler', 'completo') = 'Marc Soler', 'nombre e inicial');
select t_check((select bool_and((f ->> 'gf') is not null) from jsonb_array_elements(:'pub'::jsonb -> 'filas') f
   where (f ->> 'v')::int + (f ->> 'e')::int + (f ->> 'd')::int > 0), 'goles a favor y en contra');
-- Pedir entrar
select id as otro from perfiles where id not in (select perfil_id from miembros where liga_id = :'li' and perfil_id is not null) limit 1 \gset
select set_config('request.jwt.claim.sub', :'otro', true);
select t_check(solicitar_unirse_publica(:'tk') = 'solicitud', 'pide entrar y espera');
select t_debe_fallar(format('select liga_enlace_publico(%L, false)', :'li'), 'solo administradores');
select set_config('request.jwt.claim.sub', :'ad', true);
select liga_enlace_publico(:'li', null, null, false);
select set_config('request.jwt.claim.sub', :'otro', true);
select t_debe_fallar(format('select solicitar_unirse_publica(%L)', :'tk'), 'sin solicitudes no se puede');
select set_config('request.jwt.claim.sub', :'ad', true);
select liga_enlace_publico(:'li', false);
select t_debe_fallar(format('select liga_publica(%L)', :'tk'), 'apagado, deja de verse');
select t_check((select invitacion_publica(codigo_invitacion) ->> 'liga' like 'Los Jueves%' from ligas where id = :'li') and invitacion_publica('ZZZZZZ') is null, 'a qué liga te invitan');

-- Torneo de voleibol: 3-2 vale 2 y 1; flechas
select crear_torneo('{"nombre":"Vóley","deporte":"voleibol","pts_victoria":3,"pts_empate":0,"pts_derrota":0,"pts_ajustado":true}') as tv \gset
select id as dv from torneo_divisiones where torneo_id = :'tv' \gset
insert into torneo_equipos (torneo_id, division_id, nombre, estado) select :'tv', :'dv', n, 'inscrito' from unnest(array['Eq A','Eq B','Eq C']) n;
select (select id from torneo_equipos where torneo_id = :'tv' and nombre = 'Eq A') as a, (select id from torneo_equipos where torneo_id = :'tv' and nombre = 'Eq B') as b, (select id from torneo_equipos where torneo_id = :'tv' and nombre = 'Eq C') as c \gset
insert into torneo_partidos (torneo_id, division_id, jornada, local, visitante, goles_local, goles_visitante) values
 (:'tv', :'dv', 1, :'a', :'b', 3, 2), (:'tv', :'dv', 2, :'b', :'c', 3, 0);
select torneo_clasificacion(:'dv')::text as cl \gset
select t_check((:'cl'::jsonb -> 0 ->> 'nombre') = 'Eq B' and (:'cl'::jsonb -> 0 ->> 'pts')::int = 4 and (:'cl'::jsonb -> 0 ->> 'antes')::int = 2, 'B: 1 + 3 puntos, y sube del 2.º');
select t_check((:'cl'::jsonb -> 1 ->> 'pts')::int = 2, 'A: 2 por ganar 3-2');
update torneos set deporte = 'beisbol', pts_ajustado = false where id = :'tv';
select t_check((select torneo_clasificacion(:'dv') -> 0 ->> 'nombre') = 'Eq A', 'béisbol: manda el % de victorias');
-- Jugadas del árbitro
insert into torneo_goles (partido_id, equipo_id, nombre, goles) select id, :'a', 'Oriol', 4 from torneo_partidos where torneo_id = :'tv' and jornada = 1;
insert into torneo_arbitro_eventos (id, partido_id, equipo, tipo, jugada, valor, autor) select gen_random_uuid(), p.id, 1, 'jugada', x, 0, 'n:Oriol' from torneo_partidos p, unnest(array['rebote','rebote','tapon','_mvp']) x where p.torneo_id = :'tv' and p.jornada = 1;
select t_check((select torneo_jugadores(:'tv') -> 0 -> 'jugadas') = '{"rebote":2,"tapon":1}'::jsonb, 'rebotes y tapones en el ranking');
select t_check((select (torneo_nueva_temporada(:'tv', 'Otra') is not null)), 'nueva temporada sigue valiendo');
rollback;
