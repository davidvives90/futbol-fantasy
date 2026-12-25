-- 0116 · Cuentas del torneo: la organización, por equipos; cada equipo, su reparto. Y solo juegan los de la liga
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as li from ligas l
 where l.deporte = 'futbol' and exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null)
   and (select count(*) from miembros m where m.liga_id = l.id and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador) >= 2
 order by l.nombre limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'li' and m.rol = 'admin' and m.perfil_id is not null order by m.perfil_id limit 1 \gset
select m.perfil_id as j1, m.id as m1 from miembros m where m.liga_id = :'li' and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador order by m.perfil_id limit 1 \gset
select m.perfil_id as j2, m.id as m2 from miembros m where m.liga_id = :'li' and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador order by m.perfil_id offset 1 limit 1 \gset
select p.id as org from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) order by p.id limit 1 \gset
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa Cuentas","vueltas":2,"cuota_equipo":80}') as tor \gset
reset role;
select codigo as cod from torneos where id = :'tor' \gset
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select inscribir_equipo(:'cod', 'Míos', :'li') as eq \gset
select set_config('request.jwt.claim.sub', :'org', false);
select t_equipo(:'cod', 'Sueltos') as su \gset
reset role;
select t_jugador(:'su', 'Joan Pi') as joan, t_jugador(:'su', 'Oriol') as oriol \gset
update torneo_equipos set estado = 'inscrito' where torneo_id = :'tor';
-- La organización: por partes, entero y corregir
set role authenticated;
select torneo_equipo_pago(:'eq', 30);
select t_check((select (x ->> 'pagado_importe')::numeric = 30 and not (x ->> 'pagado')::boolean from jsonb_array_elements(torneo_detalle(:'tor') -> 'equipos') x where x ->> 'id' = :'eq'), 'pagado a medias');
select torneo_equipo_accion(:'eq', 'pagado');
select t_check((select (x ->> 'pagado_importe')::numeric = 80 and (x ->> 'pagado')::boolean from jsonb_array_elements(torneo_detalle(:'tor') -> 'equipos') x where x ->> 'id' = :'eq'), 'pagado entero (también desde versiones anteriores)');
select t_debe_fallar(format('select torneo_equipo_pago(%L, 81)', :'eq'), 'no más que la cuota');
select t_debe_fallar(format('select torneo_equipo_pago(%L, -1)', :'eq'), 'no negativo');
select t_debe_fallar(format('select torneo_cuentas_equipo(%L)', :'eq'), 'la organización no ve el reparto del equipo');
select t_debe_fallar(format('select torneo_reparto_aplicar(%L, %L)', :'eq', 'iguales'), 'ni lo decide');
select torneo_editar(:'tor', '{"cuota_equipo":100}');
select t_check((select not (x ->> 'pagado')::boolean from jsonb_array_elements(torneo_detalle(:'tor') -> 'equipos') x where x ->> 'id' = :'eq'), 'si sube la cuota, falta dinero');
select torneo_editar(:'tor', '{"cuota_equipo":80}');
-- El equipo ve lo suyo, no lo del rival
select set_config('request.jwt.claim.sub', :'ad', false);
select t_check((select (x ->> 'pagado')::boolean from jsonb_array_elements(torneo_detalle(:'tor') -> 'equipos') x where x ->> 'id' = :'eq'), 've que ha pagado');
select t_check((select x ->> 'pagado' is null and x ->> 'pagado_importe' is null from jsonb_array_elements(torneo_detalle(:'tor') -> 'equipos') x where x ->> 'id' = :'su'), 'no ve lo del otro equipo');
select t_debe_fallar(format('select torneo_equipo_pago(%L, 80)', :'eq'), 'el equipo no se marca como pagado');
-- Reparto por adelantado: a partes iguales, sin haber jugado
select t_check((select sum((x ->> 'importe')::numeric) from jsonb_array_elements(torneo_cuentas_equipo(:'eq') -> 'jugadores') x) = 80, 'la propuesta suma la cuota');
select t_check(not (torneo_cuentas_equipo(:'eq') ->> 'guardado')::boolean, 'nada apuntado aún');
select t_debe_fallar(format('select torneo_reparto_aplicar(%L, %L)', :'eq', 'partidos'), 'por partido: aún no se ha jugado');
select torneo_reparto_aplicar(:'eq', 'iguales');
reset role;
select t_check((select sum(importe) from movimientos where torneo_equipo = :'eq') = -80, 'apuntado en las cuentas');
select t_check((select max(importe) - min(importe) <= 0.01 from movimientos where torneo_equipo = :'eq'), 'a partes iguales');
set role authenticated;
select torneo_reparto_aplicar(:'eq', 'iguales', array[:'m1', :'m2']::uuid[]);
select t_check((select array_agg((x ->> 'ya')::numeric) = array[40.00, 40.00] from jsonb_array_elements(torneo_cuentas_equipo(:'eq') -> 'jugadores') x where (x ->> 'ya')::numeric > 0), 'solo dos, sin duplicar');
-- A mano
select t_debe_fallar(format('select torneo_reparto_aplicar(%L, %L, null, %L)', :'eq', 'mano', jsonb_build_object(:'m1', 50, :'m2', 20)), 'a mano tiene que sumar la cuota');
select t_debe_fallar(format('select torneo_reparto_aplicar(%L, %L, null, %L)', :'eq', 'mano', jsonb_build_object(:'m1', 100, :'m2', -20)), 'sin negativos');
select t_debe_fallar(format('select torneo_reparto_aplicar(%L, %L, null, %L)', :'eq', 'mano', jsonb_build_object(:'joan', 80)), 'ni gente de otra liga');
select torneo_reparto_aplicar(:'eq', 'mano', null, jsonb_build_object(:'m1', 55.5, :'m2', 24.5));
reset role;
select t_check((select importe from movimientos where torneo_equipo = :'eq' and miembro_id = :'m1') = -55.5, 'importe a mano');
-- Un jugador lo ve y no lo cambia
select set_config('request.jwt.claim.sub', :'j1', false);
set role authenticated;
select t_check((select (x ->> 'ya')::numeric = 55.5 from jsonb_array_elements(torneo_cuentas_equipo(:'eq', 'fijos') -> 'jugadores') x where (x ->> 'yo')::boolean) and torneo_cuentas_equipo(:'eq', 'fijos') ->> 'metodo' = 'mano', 'el jugador ve lo suyo');
select t_debe_fallar(format('select torneo_reparto_aplicar(%L, %L)', :'eq', 'iguales'), 'un jugador no reparte');
select t_debe_fallar(format('select torneo_reparto_quitar(%L)', :'eq'), 'ni lo quita');
-- Por partidos: 2 partidos de 40; jugado el primero, por m1 y m2
select set_config('request.jwt.claim.sub', :'org', false);
select torneo_generar_calendario(:'tor', current_date, null, null);
reset role;
with o as (select id, row_number() over (order by jornada) rn from torneo_partidos where torneo_id = :'tor')
update torneo_partidos p set fecha_hora = now() + case when o.rn = 1 then interval '5 minutes' else interval '7 days' end from o where o.id = p.id;
select id as p1, case when local = :'eq' then 1 else 2 end as mi, case when local = :'eq' then 2 else 1 end as otro from torneo_partidos where torneo_id = :'tor' order by fecha_hora limit 1 \gset
set role authenticated;
select t_debe_fallar(format('select torneo_convocados_guardar(%L, %L)', :'p1', jsonb_build_array(jsonb_build_object('equipo', :otro, 'id', 'n:Invitado'))), 'no se escriben nombres en Quién juega');
select t_debe_fallar(format('select arbitro_anotar(%L, %L)', :'p1', jsonb_build_array(jsonb_build_object('id', gen_random_uuid(), 'n', 1, 'equipo', :otro, 'tipo', 'gol', 'autor_id', 'n:Invitado'))), 'ni en el acta');
select torneo_convocados_guardar(:'p1', jsonb_build_array(jsonb_build_object('equipo', :mi, 'id', :'m1'), jsonb_build_object('equipo', :mi, 'id', :'m2'), jsonb_build_object('equipo', :otro, 'id', :'joan')));
select arbitro_enviar(:'p1');
select set_config('request.jwt.claim.sub', :'ad', false);
select torneo_reparto_aplicar(:'eq', 'partidos');
reset role;
select t_check((select count(*) = 2 and min(importe) = -20 and max(importe) = -20 from movimientos where torneo_equipo = :'eq'), 'un partido jugado de dos: 40 entre los 2 que jugaron');
-- No se mezcla con la caja del mes
set role authenticated;
select t_check(not exists (select 1 from jsonb_array_elements(caja_mes(:'li', current_date) -> 'jugadores') x where (x ->> 'miembro_id')::uuid = :'m1' and (x ->> 'ya')::numeric = 20 and (x ->> 'total')::numeric = 0), 'la caja del mes no lo cuenta como suyo');
select torneo_reparto_quitar(:'eq');
reset role;
select t_check(not exists (select 1 from movimientos where torneo_equipo = :'eq') and not exists (select 1 from torneo_reparto where equipo_id = :'eq'), 'quitar el reparto lo borra');
set role anon;
select t_debe_fallar(format('select torneo_cuentas_equipo(%L)', :'eq'), 'sin sesión, nada');
reset role;
select '0116 OK';
