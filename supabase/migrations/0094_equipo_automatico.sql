-- 0094 · Con los equipos ya hechos, quien entra en la lista (o confirma más tarde) va solo al equipo con menos
-- jugadores. Así siempre salen en los equipos todos los convocados, confirmados o no.
create or replace function equipo_automatico() returns trigger
language plpgsql security definer set search_path = public as $$
declare p partidos; v_eq int;
begin
  if new.estado not in ('confirmado', 'pendiente', 'duda') or new.equipo is not null then return new; end if;
  select * into p from partidos where id = new.partido_id;
  if p.estado <> 'equipos_hechos' or coalesce(p.num_equipos, 0) < 2 then return new; end if;
  select k into v_eq
    from generate_series(1, p.num_equipos) k
   order by (select count(*) from convocatorias c
              where c.partido_id = new.partido_id and c.equipo = k and c.miembro_id <> new.miembro_id
                and c.estado in ('confirmado', 'pendiente', 'duda')), k
   limit 1;
  new.equipo := v_eq;
  return new;
end $$;
drop trigger if exists t_equipo_auto on convocatorias;
create trigger t_equipo_auto before insert or update of estado, equipo on convocatorias
  for each row execute function equipo_automatico();

-- Los que ya estaban dentro sin equipo en partidos con los equipos hechos
update convocatorias c set equipo = null
  from partidos p
 where p.id = c.partido_id and p.estado = 'equipos_hechos' and c.equipo is null
   and c.estado in ('confirmado', 'pendiente', 'duda');
