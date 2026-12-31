-- 0129 · Formato libre: de 2 a 15 jugadores por equipo y de 2 a 4 equipos, en la liga y en cada partido.
alter table ligas drop constraint ligas_jugadores_por_equipo_check;
alter table ligas add constraint ligas_jugadores_por_equipo_check check (jugadores_por_equipo between 2 and 15);
alter table partidos drop constraint partidos_plazas_check;
alter table partidos add constraint partidos_plazas_check check (plazas between 4 and 60);

-- Cambia el tamaño de un partido que aún no tiene equipos: entran los que esperaban si ahora caben
create or replace function _formato_partido(p_partido uuid, p_plazas int, p_equipos int) returns void
language plpgsql security definer set search_path = public as $$
begin
  update convocatorias set equipo = null, capitan = false where partido_id = p_partido and equipo > p_equipos;
  update partidos set plazas = p_plazas, num_equipos = p_equipos where id = p_partido;
  perform rellenar_plazas(p_partido);
  update partidos set estado = case when plazas_ocupadas(p_partido) >= plazas then 'completo'::estado_partido else 'abierto' end
   where id = p_partido and estado in ('abierto', 'completo')
     and estado <> case when plazas_ocupadas(p_partido) >= plazas then 'completo'::estado_partido else 'abierto' end;
end $$;
revoke execute on function _formato_partido(uuid, int, int) from public, anon, authenticated;

create or replace function cambiar_formato_partido(p_partido uuid, p_jugadores int, p_equipos int) returns void
language plpgsql security definer set search_path = public as $$
declare p partidos; n int;
begin
  select * into p from partidos where id = p_partido for update;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_admin(p.liga_id);
  if p.estado not in ('abierto', 'completo') then raise exception 'El formato se cambia antes de hacer los equipos'; end if;
  if p_jugadores is null or p_equipos is null or p_jugadores not between 2 and 15 or p_equipos not between 2 and 4 then
    raise exception 'Formato no válido';
  end if;
  n := plazas_ocupadas(p_partido);
  if n > p_jugadores * p_equipos then
    raise exception 'Hay % apuntados y en ese formato caben %. Quita antes a alguien.', n, p_jugadores * p_equipos;
  end if;
  perform _formato_partido(p_partido, p_jugadores * p_equipos, p_equipos);
end $$;
revoke execute on function cambiar_formato_partido(uuid, int, int) from public, anon;
grant execute on function cambiar_formato_partido(uuid, int, int) to authenticated;

-- Al cambiar el formato de la liga, los partidos por jugar que seguían el anterior pasan al nuevo
create or replace function liga_formato_plazas_fijas() returns trigger language plpgsql set search_path = public as $$
begin
  if new.plazas_fijas = old.jugadores_por_equipo * old.num_equipos then
    new.plazas_fijas := new.jugadores_por_equipo * new.num_equipos;
  end if;
  return new;
end $$;
create or replace function liga_formato_partidos() returns trigger
language plpgsql security definer set search_path = public as $$
declare x uuid;
begin
  for x in select id from partidos
            where liga_id = new.id and estado in ('abierto', 'completo') and fecha_hora > now()
              and plazas = old.plazas and num_equipos = old.num_equipos order by fecha_hora loop
    -- Nadie que ya estuviera apuntado se queda fuera
    perform _formato_partido(x, greatest(new.plazas, plazas_ocupadas(x)), new.num_equipos);
  end loop;
  return null;
end $$;
revoke execute on function liga_formato_partidos(), liga_formato_plazas_fijas() from public, anon, authenticated;
drop trigger if exists t_formato_plazas_fijas on ligas;
create trigger t_formato_plazas_fijas before update of jugadores_por_equipo, num_equipos on ligas for each row
  when (new.jugadores_por_equipo <> old.jugadores_por_equipo or new.num_equipos <> old.num_equipos)
  execute function liga_formato_plazas_fijas();
drop trigger if exists t_formato_partidos on ligas;
create trigger t_formato_partidos after update of jugadores_por_equipo, num_equipos on ligas for each row
  when (new.jugadores_por_equipo <> old.jugadores_por_equipo or new.num_equipos <> old.num_equipos)
  execute function liga_formato_partidos();
