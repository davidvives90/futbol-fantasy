-- 0131 · Mi equipo y partido automático
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
begin;
select l.id as li, m.perfil_id as ad from ligas l join miembros m on m.liga_id = l.id and m.rol = 'admin' and m.estado = 'activo' and m.perfil_id is not null
 where l.deporte = 'futbol' and (select count(*) from miembros x where x.liga_id = l.id and x.estado in ('activo', 'pendiente_registro') and not x.espectador) >= 8 order by l.id limit 1 \gset
update partidos set estado = 'cancelado' where estado not in ('cerrado', 'cancelado');
update ligas set avisos_humor = false, modo_cobro = 'por_partido', redondeo = 0, modo_valoracion = 'podio', solo_mejor = false, quien_rellena = 'arbitro', arbitro_id = null,
  duracion_partido_min = 60, minutos_votacion = 60, abrir_solo = true, modo_equipos = 'admin', jugadores_por_equipo = 3, modo_alineacion = 'libre' where id = :'li';
select set_config('request.jwt.claim.sub', :'ad', true);
select array_agg(id order by id) as ms from (select id from miembros where liga_id = :'li' and estado in ('activo', 'pendiente_registro') and not espectador order by (perfil_id is null), id limit 8) x \gset
select id as yo from miembros where liga_id = :'li' and perfil_id = :'ad' \gset

-- Plantilla: por defecto el doble, hasta 20, y al cambiarla crecen las copias
select crear_liga('{"nombre":"Liga nueva 131","jugadores_por_equipo":7}'::jsonb) as ln \gset
select t_check((select max_plantilla = 14 and minutos_votacion = 60 and abrir_solo from ligas where id = :'ln'), 'fútbol 7: 14 en la plantilla');
update ligas set max_plantilla = 20 where id = :'ln';
select t_check((select max_plantilla = 20 from ligas where id = :'ln'), 'hasta 20');
update ligas set max_plantilla = 9 where id = :'ln';
select t_check((select max_plantilla = 9 from ligas where id = :'ln'), 'el admin la puede bajar');

create function pg_temp.nuevo(p_li uuid, p_ms uuid[], p_cuando timestamptz, p_equipos boolean) returns uuid language plpgsql as $$
declare v uuid;
begin
  v := crear_partido(p_li, now() + interval '2 hours', 42, 6::smallint, 2::smallint, null, true);
  delete from convocatorias where partido_id = v;
  insert into convocatorias (partido_id, miembro_id, estado) select v, x, 'confirmado' from unnest(p_ms[1:6]) x;
  if p_equipos then
    perform guardar_equipos(v, jsonb_build_object(p_ms[1], 1, p_ms[2], 1, p_ms[3], 1, p_ms[4], 2, p_ms[5], 2, p_ms[6], 2));
  end if;
  alter table partidos disable trigger user;
  update partidos set fecha_hora = p_cuando where id = v;
  alter table partidos enable trigger user;
  return v;
end $$;

-- Aún se juega: no se abre. Al acabar: pagos y votación de 1 hora.
-- (la fecha de estreno se adelanta para que la prueba no dependa del día)
do $$ begin execute replace(pg_get_functiondef('partidos_automaticos'::regproc), '2027-01-01 18:00+00', '2020-01-01'); end $$;
select pg_temp.nuevo(:'li', :'ms', now() - interval '50 minutes', true) as p \gset
select pg_temp.nuevo(:'li', :'ms', now() - interval '70 minutes', false) as sin \gset
delete from notificaciones where true;
select partidos_automaticos(), partidos_automaticos();
select t_check((select estado = 'equipos_hechos' from partidos where id = :'p'), 'mientras se juega, nada');
select t_check((select estado not in ('post_partido', 'equipos_hechos') from partidos where id = :'sin'), 'sin equipos no se abre');
select t_check((select count(*) = 1 from notificaciones where perfil_id = :'ad' and titulo like 'Faltan los equipos%'), 'se piden al admin, una vez');
update partidos set estado = 'cancelado' where id = :'sin';
alter table partidos disable trigger user;
update partidos set fecha_hora = now() - interval '61 minutes' where id = :'p';
alter table partidos enable trigger user;
insert into arbitro_eventos (id, partido_id, n, equipo, tipo, creado_por) values (gen_random_uuid(), :'p', 1, 1, 'gol', :'yo');
select partidos_automaticos();
select t_check((select estado = 'equipos_hechos' from partidos where id = :'p'), 'el árbitro sigue anotando: espera');
delete from arbitro_eventos where partido_id = :'p';
update ligas set abrir_solo = false where id = :'li';
select partidos_automaticos();
select t_check((select estado = 'equipos_hechos' from partidos where id = :'p'), 'apagado en ajustes: no se abre');
update ligas set abrir_solo = true where id = :'li';
delete from notificaciones where true;
select partidos_automaticos();
select t_check((select estado = 'post_partido' and votacion_cierra = now() + interval '60 minutes' from partidos where id = :'p'), 'votación de una hora');
select t_check((select count(*) = 6 and sum(importe) = -42 from movimientos where partido_id = :'p'), 'pagos hechos');
select t_check(exists (select 1 from notificaciones where cuerpo like 'Elige a los tres mejores%'), 'aviso de los tres mejores');
select t_check(exists (select 1 from notificaciones where titulo like 'Te toca el acta%'), 'aviso del acta a quien la rellena');
select t_check(current_setting('request.jwt.claim.sub', true) = :'ad', 'la sesión queda como estaba');

-- Último aviso 15 min antes, una vez
delete from notificaciones where true;
update partidos set votacion_cierra = now() + interval '20 minutes' where id = :'p';
select partidos_automaticos();
select t_check(not exists (select 1 from notificaciones where tipo in ('recordatorio_votar', 'disputas')), 'a 20 min, aún no');
update partidos set votacion_cierra = now() + interval '14 minutes' where id = :'p';
select partidos_automaticos(), partidos_automaticos();
select t_check((select count(*) = 1 from notificaciones where perfil_id = :'ad' and tipo in ('recordatorio_votar', 'disputas')), 'un solo último aviso');
select t_check(exists (select 1 from notificaciones where perfil_id = :'ad' and titulo like 'Falta el acta%'), 'a quien rellena, el acta');

-- Falta el acta al cerrar: no hay puntos; al ponerla, se reparten
insert into votos_podio (partido_id, liga_id, votante_id, votado_id, puesto) values (:'p', :'li', (:'ms'::uuid[])[1], (:'ms'::uuid[])[2], 1);
delete from notificaciones where true;
select set_config('request.jwt.claim.sub', '', true);
update partidos set votacion_cierra = now() - interval '1 minute' where id = :'p';
select partidos_automaticos();
select t_check((select estado = 'en_revision' and falta_acta from partidos where id = :'p'), 'espera al acta');
select t_check(not exists (select 1 from puntos_fantasy where partido_id = :'p'), 'sin puntos inventados');
select t_check(exists (select 1 from notificaciones where perfil_id = :'ad' and titulo like 'Falta el acta%'), 'se avisa al admin');
select set_config('request.jwt.claim.sub', :'ad', true);
select t_debe_fallar(format('select enviar_post_partido(%L, p_podio => %L)', :'p', array[(:'ms'::uuid[])[3]]), 'ya no se vota');
select enviar_post_partido(:'p', '[{"n":1,"goles_local":2,"goles_visitante":1}]'::jsonb,
  jsonb_build_array(jsonb_build_object('sujeto_id', (:'ms'::uuid[])[1], 'goles', 2), jsonb_build_object('sujeto_id', (:'ms'::uuid[])[4], 'goles', 1)));
select t_check((select estado = 'cerrado' and not falta_acta from partidos where id = :'p'), 'con el acta se cierra solo');
select t_check((select goles = 2 from acta_jugador where partido_id = :'p' and miembro_id = (:'ms'::uuid[])[1]), 'con sus goles');
select t_check((select count(*) = 6 from puntos_fantasy where partido_id = :'p'), 'y reparte los puntos');

-- «No se jugó»
select pg_temp.nuevo(:'li', :'ms', now() + interval '401 days', true) as q \gset
select _abrir_votacion(:'q');
select no_se_jugo(:'q');
select t_check((select estado = 'cancelado' and not cargos_generados from partidos where id = :'q'), 'cancelado');
select t_check(not exists (select 1 from movimientos where partido_id = :'q') and not exists (select 1 from bote_movimientos where partido_id = :'q'), 'sin pagos');
select t_debe_fallar(format('select no_se_jugo(%L)', :'p'), 'uno ya cerrado no se deshace');

-- La alineación se mantiene y los huecos se llenan al cerrar
update ligas set fantasy_activo = true, suplentes = 1, horas_cierre_alineacion = 2 where id = :'li';
select asegurar_manager(:'li', :'yo');
update fichas set propietario_id = null where propietario_id = :'yo';
select array_agg(j order by j) as js from (select distinct jugador_id j from fichas f where liga_id = :'li' and propietario_id is null and jugador_id <> :'yo' order by 1 limit 5) x \gset
update fichas f set propietario_id = :'yo', precio_compra = 10, clausula = 999 from (select distinct on (jugador_id) id from fichas where liga_id = :'li' and propietario_id is null and jugador_id = any(:'js'::uuid[]) order by jugador_id, numero) x where f.id = x.id;
select pg_temp.nuevo(:'li', :'ms', now() + interval '402 days', false) as a1 \gset
select pg_temp.nuevo(:'li', :'ms', now() + interval '403 days', false) as a2 \gset
select guardar_alineacion(:'a1', (:'js'::uuid[])[1:3], null, (:'js'::uuid[])[2], null, (:'js'::uuid[])[4:4]);
select t_check((select jsonb_array_length(mi_alineacion(:'a1')) = 4), 'la guardada');
select t_check((select count(*) = 4 and bool_and((x ->> 'copiada')::boolean) from jsonb_array_elements(mi_alineacion(:'a2')) x), 'el siguiente partido ya la trae puesta');
select t_check(exists (select 1 from jsonb_array_elements(mi_alineacion(:'a2')) x where (x ->> 'capitan')::boolean and x ->> 'jugador_id' = ((:'js'::uuid[])[2])::text), 'con su capitán');
update fichas set propietario_id = null where propietario_id = :'yo' and jugador_id = (:'js'::uuid[])[1];
select t_check((select count(*) = 3 from jsonb_array_elements(mi_alineacion(:'a2')) x), 'si lo vendo, queda el hueco');
select guardar_alineacion(:'a2', (:'js'::uuid[])[2:2], null, null, null, (:'js'::uuid[])[4:4]);
alter table partidos disable trigger user;
update partidos set fecha_hora = now() + interval '1 hour' where id = :'a2';
alter table partidos enable trigger user;
select congelar_alineaciones(:'a2');
select t_check((select count(*) = 3 and bool_or(jugador_id = (:'js'::uuid[])[4]) from alineaciones where partido_id = :'a2' and manager_id = :'yo' and suplente is null), 'los huecos: primero el suplente, luego los mejores');

-- Permisos
select set_config('request.jwt.claim.sub', (select id::text from perfiles where id not in (select perfil_id from masters) and id not in (select perfil_id from miembros where liga_id = :'li' and perfil_id is not null) limit 1), true);
select t_debe_fallar(format('select no_se_jugo(%L)', :'a1'), 'solo administradores');
select t_debe_fallar(format('select mi_alineacion(%L)', :'a1'), 'solo miembros');
rollback;
