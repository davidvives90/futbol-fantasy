-- 0092 · Tarjetas y sanciones (opción avanzada de la liga). En cada partido el admin apunta amarillas y rojas;
-- dos amarillas son una roja, y una roja deja al jugador sancionado los N partidos siguientes de la liga.
alter table ligas add column if not exists tarjetas_activas boolean not null default false;
alter table ligas add column if not exists sancion_roja smallint not null default 1
  check (sancion_roja between 0 and 10);

create table if not exists partido_tarjetas (
  partido_id uuid not null references partidos(id) on delete cascade,
  miembro_id uuid not null references miembros(id) on delete cascade,
  amarillas  smallint not null default 0 check (amarillas between 0 and 2),
  roja       boolean not null default false,
  creado_en  timestamptz not null default now(),
  primary key (partido_id, miembro_id)
);
alter table partido_tarjetas enable row level security;
drop policy if exists partido_tarjetas_leer on partido_tarjetas;
create policy partido_tarjetas_leer on partido_tarjetas for select to authenticated
  using (exists (select 1 from partidos p where p.id = partido_id and es_miembro(p.liga_id)));

/** El admin apunta las tarjetas de un jugador en un partido (0 amarillas y sin roja = quitar). */
create or replace function poner_tarjetas(p_partido uuid, p_miembro uuid, p_amarillas int, p_roja boolean)
returns void language plpgsql security definer set search_path = public as $$
declare p partidos; v_am int := greatest(0, least(coalesce(p_amarillas, 0), 2)); v_roja boolean := coalesce(p_roja, false);
begin
  select * into p from partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_admin(p.liga_id);
  if not exists (select 1 from miembros where id = p_miembro and liga_id = p.liga_id) then raise exception 'Jugador no válido'; end if;
  if v_am = 2 then v_roja := true; end if;   -- doble amarilla = roja
  if v_am = 0 and not v_roja then
    delete from partido_tarjetas where partido_id = p_partido and miembro_id = p_miembro;
  else
    insert into partido_tarjetas (partido_id, miembro_id, amarillas, roja) values (p_partido, p_miembro, v_am, v_roja)
    on conflict (partido_id, miembro_id) do update set amarillas = excluded.amarillas, roja = excluded.roja;
  end if;
end $$;

/** Sancionados de la liga: {miembro_id: partidos que le quedan}. Cuentan los partidos jugados después de la roja. */
create or replace function sanciones_liga(p_liga uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l ligas;
begin
  if not es_miembro(p_liga) then raise exception 'No perteneces a esta liga'; end if;
  select * into l from ligas where id = p_liga;
  if not l.tarjetas_activas or l.sancion_roja = 0 then return '{}'::jsonb; end if;
  return coalesce((
    select jsonb_object_agg(miembro_id, quedan) from (
      select t.miembro_id,
             max(l.sancion_roja - (select count(*) from partidos q
                                    where q.liga_id = p_liga and q.fecha_hora > p.fecha_hora
                                      and q.estado in ('jugado', 'post_partido', 'en_revision', 'cerrado'))) quedan
        from partido_tarjetas t join partidos p on p.id = t.partido_id
       where p.liga_id = p_liga and t.roja
       group by t.miembro_id) x
     where quedan > 0), '{}'::jsonb);
end $$;

revoke all on function poner_tarjetas(uuid, uuid, int, boolean), sanciones_liga(uuid) from public, anon;
grant execute on function poner_tarjetas(uuid, uuid, int, boolean), sanciones_liga(uuid) to authenticated;
