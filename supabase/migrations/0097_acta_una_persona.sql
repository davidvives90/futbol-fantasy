-- 0097 · El acta la rellena una sola persona y los demás solo votan al mejor del partido.
--  · ligas.solo_mejor: en modo podio, cada jugador elige solo al mejor (1 voto, sin 2.º ni 3.º).
--  · Las ligas nuevas las crea la app ya así (acta de «una persona»: árbitro designado o, si no hay, el administrador;
--    votación podio con solo el mejor). Los valores por defecto de la tabla no cambian.
--  · Las ligas existentes no se cambian aquí: cada admin lo elige en Ajustes (o se cambian aparte con su permiso).

alter table ligas add column if not exists solo_mejor boolean not null default false;

-- Guardia: con solo_mejor, cada votante deja un único voto (puesto 1)
create or replace function exigir_solo_mejor() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.puesto > 1 and exists (select 1 from ligas where id = new.liga_id and solo_mejor) then
    raise exception 'En esta liga solo se vota al mejor del partido';
  end if;
  return new;
end $$;

drop trigger if exists votos_podio_solo_mejor on votos_podio;
create trigger votos_podio_solo_mejor before insert or update on votos_podio
  for each row execute function exigir_solo_mejor();
