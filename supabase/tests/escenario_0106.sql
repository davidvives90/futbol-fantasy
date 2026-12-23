-- 0105 · posiciones por deporte · 0106 · jugador sin liga
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
-- Una liga con admin y un partido abierto en el futuro
select l.id as li from ligas l
 where exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null)
 order by l.nombre limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'li' and m.rol = 'admin' and m.perfil_id is not null order by m.perfil_id limit 1 \gset
select p.id as fu from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) order by p.id limit 1 \gset
select p.id as fu2 from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id)
   and p.id <> :'fu' order by p.id limit 1 \gset
update ligas set ciudad = 'L’Hospitalet ', visibilidad = 'privada', apertura_aleatoria = false where id = :'li';
insert into partidos (liga_id, fecha_hora, plazas, estado) values (:'li', now() + interval '2 days', 10, 'abierto') returning id as pa \gset

-- 0105: posiciones del deporte
update ligas set deporte = 'baloncesto' where id = :'li';
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select mis_posiciones(:'li', array['base', 'alero']);
select t_debe_fallar(format('select mis_posiciones(%L, %L)', :'li', '{portero}'), 'portero no es de baloncesto');
select t_debe_fallar(format('select mis_posiciones(%L, %L)', :'li', '{base,alero,pivot}'), 'como mucho dos');
select t_check((select posiciones from miembros where liga_id = :'li' and perfil_id = :'ad') = '{base,alero}', 'se guardan y se leen');
reset role;
update ligas set deporte = 'futbol' where id = :'li';

-- 0106: el forastero busca en su ciudad (escrita distinto)
select set_config('request.jwt.claim.sub', :'fu', false);
set role authenticated;
select guardar_disponibilidad('{"ciudad": "l''hospitalet", "disponible": true, "disponibilidad": {"dias": [1, 3]}}');
select t_check((mi_disponibilidad() ->> 'disponible')::boolean, 'disponible guardado');
select t_check(jsonb_array_length(buscar_juego('l''hospitalet') -> 'partidos') = 0, 'sin plazas publicadas no sale el partido');
select t_debe_fallar(format('select pedir_plaza(%L)', :'pa'), 'no se puede pedir plaza si no se publica');
reset role;
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select publicar_plazas(:'pa', 1::smallint, null, 'medio', 5, true);
reset role;
select set_config('request.jwt.claim.sub', :'fu', false);
set role authenticated;
select t_check(jsonb_array_length(buscar_juego('L''HOSPITALET') -> 'partidos') = 1, 'sale el partido con plazas');
select t_check(jsonb_array_length(buscar_juego('Barcelona') -> 'partidos') = 0, 'en otra ciudad no');
select t_check(pedir_plaza(:'pa') = 'pendiente', 'pide plaza: pendiente');
select t_debe_fallar(format('select solicitudes_plaza_partido(%L)', :'pa'), 'la fiabilidad solo la ve el admin');
reset role;
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select solicitudes_plaza_partido(:'pa') -> 0 ->> 'id' as so \gset
select t_check((solicitudes_plaza_partido(:'pa') -> 0 -> 'fiabilidad') ? 'vino', 'el admin ve la fiabilidad');
select responder_plaza(:'so', true);
reset role;
select t_check(exists (select 1 from miembros where liga_id = :'li' and perfil_id = :'fu' and estado = 'activo' and rango = 'reserva'),
               'entra como reserva');
select t_check(exists (select 1 from convocatorias c join miembros m on m.id = c.miembro_id
                        where c.partido_id = :'pa' and m.perfil_id = :'fu' and c.estado in ('confirmado', 'espera')), 'apuntado al partido');
-- Con la plaza cubierta ya no sale para otros
select set_config('request.jwt.claim.sub', :'fu2', false);
set role authenticated;
select guardar_disponibilidad('{"ciudad": "L''Hospitalet"}');
select t_check(jsonb_array_length(buscar_juego('L''Hospitalet') -> 'partidos') = 0, 'plaza cubierta: ya no sale');
select t_debe_fallar(format('select pedir_plaza(%L)', :'pa'), 'ya no quedan plazas');
-- Liga abierta: sale en «Ligas»
reset role;
update ligas set visibilidad = 'publica' where id = :'li';
set role authenticated;
select t_check(jsonb_array_length(buscar_juego('L''Hospitalet') -> 'ligas') = 1, 'la liga abierta sale');
reset role;
-- Bloqueo: el admin bloquea a fu2 y deja de verla
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select bloquear_en_liga(:'li', :'fu2');
select reportar_jugador(:'fu', :'li', 'prueba');
reset role;
select set_config('request.jwt.claim.sub', :'fu2', false);
set role authenticated;
select t_check(jsonb_array_length(buscar_juego('L''Hospitalet') -> 'ligas') = 0, 'bloqueado: ya no la ve');
reset role;
delete from reportes_perfil where reportado = :'fu';
delete from bloqueos_liga where liga_id = :'li';
delete from partidos where id = :'pa';
select 'escenario_0106 OK';
