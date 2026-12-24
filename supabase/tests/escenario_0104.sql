-- 0104 · Torneos: grupos + playoffs, eliminatoria, nueva temporada, Voy/No voy y goleadores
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
select p.id as org from perfiles p where p.id not in (:'ad', :'ju')
   and not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) order by p.id limit 1 \gset

-- ── Grupos + playoffs ──
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Mundialito","formato":"grupos","divisiones":[{"nombre":"Grupo A"},{"nombre":"Grupo B"}]}') as tor \gset
reset role;
select codigo as cod, (select id from torneo_divisiones where torneo_id = :'tor' and orden = 1) as ga,
       (select id from torneo_divisiones where torneo_id = :'tor' and orden = 2) as gb from torneos where id = :'tor' \gset
set role authenticated;
select inscribir_equipo(:'cod', 'A1', null) as a1 \gset
select inscribir_equipo(:'cod', 'A2', null) as a2 \gset
select inscribir_equipo(:'cod', 'A3', null) as a3 \gset
select inscribir_equipo(:'cod', 'B1', null) as b1 \gset
select inscribir_equipo(:'cod', 'B2', null) as b2 \gset
select inscribir_equipo(:'cod', 'B3', null) as b3 \gset
select torneo_equipo_accion(:'b1', 'division', :'gb'), torneo_equipo_accion(:'b2', 'division', :'gb'), torneo_equipo_accion(:'b3', 'division', :'gb');
select t_check(torneo_generar_calendario(:'tor', current_date, null, null) = 6, 'dos grupos de 3: 6 partidos');
select t_debe_fallar(format('select torneo_generar_playoffs(%L, 2::smallint, false, true, now(), null)', :'tor'), 'sin acabar la liga no hay playoffs');
-- El número de la etiqueta manda: A1 > A2 > A3 (el local gana si su número es menor)
reset role;
select torneo_resultado(id,
   (case when (select nombre from torneo_equipos where id = local) < (select nombre from torneo_equipos where id = visitante) then 2 else 0 end)::smallint,
   (case when (select nombre from torneo_equipos where id = local) < (select nombre from torneo_equipos where id = visitante) then 0 else 2 end)::smallint)
  from (select (x ->> 'id')::uuid id, (x ->> 'local')::uuid local, (x ->> 'visitante')::uuid visitante
          from jsonb_array_elements(torneo_detalle(:'tor') -> 'partidos') x) p;
set role authenticated;
select t_check(torneo_generar_playoffs(:'tor', 2::smallint, false, true, now() + interval '7 days', 'Central') = 4, 'pasan 4');
reset role;
select t_check(exists (select 1 from torneo_partidos where torneo_id = :'tor' and fase = 'playoff' and ronda = 4
                        and ((local = :'a1' and visitante = :'b2') or (local = :'b2' and visitante = :'a1'))), 'cruce 1.º A contra 2.º B');
select t_check(exists (select 1 from torneo_partidos where torneo_id = :'tor' and fase = 'playoff' and ronda = 4
                        and ((local = :'b1' and visitante = :'a2') or (local = :'a2' and visitante = :'b1'))), 'cruce 1.º B contra 2.º A');
select id as s1 from torneo_partidos where torneo_id = :'tor' and ronda = 4 and :'a1' in (local, visitante) \gset
select id as s2 from torneo_partidos where torneo_id = :'tor' and ronda = 4 and :'b1' in (local, visitante) \gset
set role authenticated;
select torneo_resultado(:'s1', 3::smallint, 1::smallint);
reset role;
select t_check(not exists (select 1 from torneo_partidos where torneo_id = :'tor' and ronda = 2), 'con una semi no hay final');
set role authenticated;
-- empate sin penaltis: no avanza; con penaltis sí
select torneo_resultado(:'s2', 1::smallint, 1::smallint);
reset role;
select t_check(not exists (select 1 from torneo_partidos where torneo_id = :'tor' and ronda = 2), 'empate sin penaltis: no hay final');
set role authenticated;
select torneo_resultado(:'s2', 1::smallint, 1::smallint, 0::smallint, 0::smallint, 4::smallint, 3::smallint);
reset role;
select local as s2local from torneo_partidos where id = :'s2' \gset
select local as s1local, (case when local = :'a1' or local = :'b2' then local end) as x from torneo_partidos where id = :'s1' \gset
select t_check((select count(*) from torneo_partidos where torneo_id = :'tor' and ronda = 2) = 1, 'final creada');
select t_check((select count(*) from torneo_partidos where torneo_id = :'tor' and ronda = 0) = 1, '3.er puesto creado');
select t_check(exists (select 1 from torneo_partidos where torneo_id = :'tor' and ronda = 2 and :'s2local' in (local, visitante)),
               'el que gana en penaltis (local) va a la final');
select id as fin from torneo_partidos where torneo_id = :'tor' and ronda = 2 \gset
select id as ter from torneo_partidos where torneo_id = :'tor' and ronda = 0 \gset
set role authenticated;
select torneo_resultado(:'fin', 2::smallint, 0::smallint);
reset role;
select t_check((select estado from torneos where id = :'tor') = 'en_curso', 'falta el 3.er puesto');
set role authenticated;
select torneo_resultado(:'ter', 1::smallint, 0::smallint);
reset role;
select t_check((select estado from torneos where id = :'tor') = 'terminado', 'torneo terminado');
set role authenticated;
select torneo_resultado(:'fin', 3::smallint, 0::smallint);
select t_debe_fallar(format('select torneo_resultado(%L, 0::smallint, 0::smallint)', :'s1'), 'con la final jugada no se cambia una semi');
select torneo_borrar(:'tor');
reset role;

-- ── Eliminatoria a ida y vuelta: 4 equipos → 2 semis de 2 partidos y final única ──
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa KO","formato":"eliminatoria"}') as ko \gset
reset role;
select codigo as kcod from torneos where id = :'ko' \gset
set role authenticated;
select inscribir_equipo(:'kcod', 'K1', null), inscribir_equipo(:'kcod', 'K2', null), inscribir_equipo(:'kcod', 'K3', null), inscribir_equipo(:'kcod', 'K4', null);
select t_debe_fallar(format('select torneo_generar_calendario(%L, current_date, null, null)', :'ko'), 'en eliminatoria no hay liga');
select torneo_generar_playoffs(:'ko', 1::smallint, true, false, now(), null);
reset role;
select t_check((select count(*) from torneo_partidos where torneo_id = :'ko') = 4, 'ida y vuelta: 4 partidos de semis');
-- Llave 1: ida 2-1, vuelta 1-0 para el otro → 2-2 global → penaltis en la vuelta
select id as i1 from torneo_partidos where torneo_id = :'ko' and llave = 1 and not vuelta \gset
select id as v1 from torneo_partidos where torneo_id = :'ko' and llave = 1 and vuelta \gset
select id as i2 from torneo_partidos where torneo_id = :'ko' and llave = 2 and not vuelta \gset
select id as v2 from torneo_partidos where torneo_id = :'ko' and llave = 2 and vuelta \gset
set role authenticated;
select torneo_resultado(:'i1', 2::smallint, 1::smallint), torneo_resultado(:'v1', 1::smallint, 0::smallint),
       torneo_resultado(:'i2', 0::smallint, 3::smallint), torneo_resultado(:'v2', 1::smallint, 1::smallint);
reset role;
select t_check(not exists (select 1 from torneo_partidos where torneo_id = :'ko' and ronda = 2), 'global empatado sin penaltis: sin final');
set role authenticated;
select torneo_resultado(:'v1', 1::smallint, 0::smallint, 0::smallint, 0::smallint, 5::smallint, 4::smallint);
reset role;
select local as v1local from torneo_partidos where id = :'v1' \gset
select visitante as i2vis from torneo_partidos where id = :'i2' \gset
select t_check(exists (select 1 from torneo_partidos where torneo_id = :'ko' and ronda = 2 and not vuelta
                        and :'v1local' in (local, visitante) and :'i2vis' in (local, visitante)), 'final con los ganadores; única');
select t_check((select count(*) from torneo_partidos where torneo_id = :'ko' and ronda = 2) = 1, 'la final no tiene vuelta');
delete from torneos where id = :'ko';

-- ── Nueva temporada con ascensos y descensos ──
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Liga dos","divisiones":[{"nombre":"Primera","bajan":1},{"nombre":"Segunda","suben":1}]}') as lt \gset
reset role;
select codigo as lcod, (select id from torneo_divisiones where torneo_id = :'lt' and orden = 2) as d2 from torneos where id = :'lt' \gset
set role authenticated;
select inscribir_equipo(:'lcod', 'P1', null) as p1 \gset
select inscribir_equipo(:'lcod', 'P2', null) as p2 \gset
select inscribir_equipo(:'lcod', 'S1', null) as q1 \gset
select inscribir_equipo(:'lcod', 'S2', null) as q2 \gset
select torneo_equipo_accion(:'q1', 'division', :'d2'), torneo_equipo_accion(:'q2', 'division', :'d2');
select torneo_generar_calendario(:'lt', current_date, null, null);
reset role;
select torneo_resultado(id,
   (case when (select nombre from torneo_equipos where id = local) < (select nombre from torneo_equipos where id = visitante) then 2 else 0 end)::smallint,
   (case when (select nombre from torneo_equipos where id = local) < (select nombre from torneo_equipos where id = visitante) then 0 else 2 end)::smallint)
  from (select (x ->> 'id')::uuid id, (x ->> 'local')::uuid local, (x ->> 'visitante')::uuid visitante
          from jsonb_array_elements(torneo_detalle(:'lt') -> 'partidos') x) p;
set role authenticated;
select torneo_nueva_temporada(:'lt', 'Liga dos 2027') as nt \gset
reset role;
select t_check((select d.orden from torneo_equipos e join torneo_divisiones d on d.id = e.division_id
                 where e.torneo_id = :'nt' and e.nombre = 'P2') = 2, 'el último de Primera baja');
select t_check((select d.orden from torneo_equipos e join torneo_divisiones d on d.id = e.division_id
                 where e.torneo_id = :'nt' and e.nombre = 'S1') = 1, 'el primero de Segunda sube');
select t_check((select d.orden from torneo_equipos e join torneo_divisiones d on d.id = e.division_id
                 where e.torneo_id = :'nt' and e.nombre = 'P1') = 1, 'el primero de Primera se queda');
select t_check((select estado from torneos where id = :'lt') = 'terminado', 'la temporada anterior queda terminada');
delete from torneos where id in (:'lt', :'nt');

-- ── Voy / No voy y goleadores con una liga inscrita ──
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa ligas"}') as cl \gset
reset role;
select codigo as ccod from torneos where id = :'cl' \gset
set role authenticated;
select inscribir_equipo(:'ccod', 'Rival', null) as riv \gset
reset role;
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select inscribir_equipo(:'ccod', '', :'li') as mi \gset
reset role;
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select torneo_equipo_accion(:'mi', 'aceptar');
select torneo_generar_calendario(:'cl', current_date + 3, array['Campo'], array['10:00']);
reset role;
select id as cp from torneo_partidos where torneo_id = :'cl' limit 1 \gset
select set_config('request.jwt.claim.sub', :'ju', false);
set role authenticated;
select torneo_responder(:'cp', true);
select t_check((torneo_detalle(:'cl') -> 'asistencia' -> 0 ->> 'van')::int = 1 and (torneo_detalle(:'cl') -> 'asistencia' -> 0 ->> 'mi')::boolean,
               'el jugador dice que va');
select t_debe_fallar(format('select torneo_guardar_goles(%L, %L, %L)', :'cp', :'mi', '[]'), 'un jugador cualquiera no apunta goles');
reset role;
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select t_debe_fallar(format('select torneo_responder(%L, true)', :'cp'), 'el organizador no juega');
select torneo_resultado(:'cp', 3::smallint, 1::smallint);
reset role;
-- 0114: los goles los apunta la organización, no el delegado
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select t_check(jsonb_array_length(torneo_plantilla(:'mi')) >= 2, 'plantilla de la liga');
select t_debe_fallar(format('select torneo_guardar_goles(%L, %L, %L)', :'cp', :'mi', '[]'), '0114: el delegado ya no apunta el acta');
select set_config('request.jwt.claim.sub', :'org', false);
select torneo_guardar_goles(:'cp', :'mi', format('[{"miembro_id":"%s","goles":2,"asistencias":1},{"nombre":"Invitado","goles":1}]', :'jum')::jsonb);
select set_config('request.jwt.claim.sub', :'ad', false);
select t_check((torneo_jugadores(:'cl') -> 0 ->> 'goles')::int = 2 and (torneo_jugadores(:'cl') -> 0 ->> 'asistencias')::int = 1, 'ranking: el máximo goleador');
select t_check(jsonb_array_length(torneo_goles_partido(:'cp') -> 'filas') = 2, 'goles del partido');
reset role;
delete from torneos where id = :'cl';
select 'escenario_0104 OK';
