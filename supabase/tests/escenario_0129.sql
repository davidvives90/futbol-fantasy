-- 0129 · Formato libre
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
begin;
select id as ad from perfiles where id in (select perfil_id from miembros) and id not in (select perfil_id from masters) order by id limit 1 \gset
select set_config('request.jwt.claim.sub', :'ad', true);
select crear_liga('{"nombre":"Rugby quince","jugadores_por_equipo":15,"num_equipos":2,"visibilidad":"privada"}') as r15 \gset
select crear_liga('{"nombre":"Voley playa","jugadores_por_equipo":2,"num_equipos":2,"visibilidad":"privada"}') as v2 \gset
select t_check((select plazas = 30 from ligas where id = :'r15') and (select plazas = 4 from ligas where id = :'v2'), 'de 2 a 15 por equipo');
select crear_partido(:'v2', now() + interval '3 days');
select crear_liga('{"nombre":"Sala seis","jugadores_por_equipo":5,"num_equipos":2,"visibilidad":"privada"}') as li \gset
update ligas set modalidad = 'sala' where id = :'li';
insert into miembros (liga_id, nombre_provisional, rango, estado) select :'li', 'Jugador ' || g, 'reserva', 'pendiente_registro' from generate_series(1, 13) g;
select crear_partido(:'li', now() + interval '3 days') as p1 \gset
select crear_partido(:'li', now() + interval '10 days', 0, 14::smallint) as p2 \gset
delete from convocatorias where partido_id in (:'p1', :'p2');
do $$ declare m uuid; begin
  for m in select id from miembros where liga_id = (select id from ligas where nombre = 'Sala seis') order by id limit 13 loop
    insert into convocatorias (partido_id, miembro_id, estado) select id, m, 'confirmado' from partidos where liga_id = (select id from ligas where nombre = 'Sala seis') and plazas = 10;
  end loop; end $$;
select t_check((select count(*) filter (where estado = 'confirmado') = 10 and count(*) filter (where estado = 'espera') = 3 from convocatorias where partido_id = :'p1'), '10 dentro y 3 esperando');
update ligas set jugadores_por_equipo = 6 where id = :'li';
select t_check((select modalidad = 'sala' and plazas = 12 and plazas_fijas = 12 from ligas where id = :'li'), 'sala 6 contra 6, con sus plazas fijas');
select t_check((select plazas = 12 and estado = 'completo' from partidos where id = :'p1'), 'el partido por jugar pasa a 12');
select t_check((select count(*) = 12 from convocatorias where partido_id = :'p1' and estado = 'confirmado'), 'entran dos de los que esperaban');
select t_check((select plazas = 14 from partidos where id = :'p2'), 'el que tenía otro tamaño no se toca');
update ligas set jugadores_por_equipo = 5 where id = :'li';
select t_check((select plazas = 12 from partidos where id = :'p1'), 'al reducir, nadie se queda fuera');
select t_debe_fallar(format('select cambiar_formato_partido(%L, 5, 2)', :'p1'), 'no caben');
select cambiar_formato_partido(:'p1', 8, 2);
select t_check((select plazas = 16 and num_equipos = 2 and estado = 'abierto' from partidos where id = :'p1')
  and (select count(*) = 13 from convocatorias where partido_id = :'p1' and estado = 'confirmado'), 'un partido suelto 8 contra 8');
select t_check((select jugadores_por_equipo = 5 from ligas where id = :'li'), 'la liga no cambia');
select t_debe_fallar(format('select cambiar_formato_partido(%L, 16, 2)', :'p1'), 'más de 15, no');
select set_config('request.jwt.claim.sub', (select id::text from perfiles where id <> :'ad' and id not in (select perfil_id from masters) order by id limit 1), true);
select t_debe_fallar(format('select cambiar_formato_partido(%L, 8, 2)', :'p1'), 'solo administradores');
rollback;
