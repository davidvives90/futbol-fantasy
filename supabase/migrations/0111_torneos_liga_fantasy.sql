-- 0111 · Torneos: conexión con la liga de cada equipo y Fantasy del torneo
--  · El partido del torneo aparece en el Inicio de la liga con el mismo Voy / No voy.
--  · El admin de la liga puede apuntar la inscripción del torneo como gasto de la caja (se reparte entre los jugadores).
--  · Fantasy del torneo: cada participante (jugadores, delegados, organización y espectadores) ficha 5 jugadores
--    de todo el torneo con 40 M y un capitán que puntúa doble. Se puntúa con el acta de cada partido.
--    Clasificación total del torneo y mini-liga entre los de tu equipo.

alter table torneo_equipos add column if not exists caja_extra_id uuid references caja_extras(id) on delete set null;
alter table torneos add column if not exists fantasy boolean not null default true;
alter table torneo_partidos add column if not exists jugado_en timestamptz;
update torneo_partidos set jugado_en = coalesce(fecha_hora, now()) where goles_local is not null and jugado_en is null;

create or replace function t_torneo_jugado_en() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.goles_local is null then new.jugado_en := null;
  elsif old.goles_local is null or new.jugado_en is null then new.jugado_en := now();
  end if;
  return new;
end $$;
drop trigger if exists torneo_jugado_en on torneo_partidos;
create trigger torneo_jugado_en before update of goles_local on torneo_partidos
  for each row execute function t_torneo_jugado_en();

-- ───────────── La liga ─────────────
-- Próximos partidos de torneo de los equipos de esta liga, con mi respuesta y cuántos van
create or replace function partidos_torneo_liga(p_liga uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_m uuid;
begin
  select id into v_m from miembros where liga_id = p_liga and perfil_id = auth.uid() and estado = 'activo';
  if v_m is null then return '[]'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', p.id, 'torneo_id', t.id, 'torneo', t.nombre, 'fecha_hora', p.fecha_hora, 'campo', p.campo,
             'fase', p.fase, 'ronda', p.ronda, 'jornada', p.jornada,
             'equipo', e.id, 'rival', (select nombre from torneo_equipos where id = case when p.local = e.id then p.visitante else p.local end),
             'local', p.local = e.id,
             'mi', (select va from torneo_asistencia where partido_id = p.id and miembro_id = v_m),
             'van', (select count(*) from torneo_asistencia where partido_id = p.id and equipo_id = e.id and va),
             'no_van', (select count(*) from torneo_asistencia where partido_id = p.id and equipo_id = e.id and not va))
             order by p.fecha_hora nulls last)
      from torneo_equipos e join torneos t on t.id = e.torneo_id
      join torneo_partidos p on p.torneo_id = t.id and e.id in (p.local, p.visitante)
     where e.liga_id = p_liga and e.estado = 'inscrito' and t.estado <> 'terminado' and p.goles_local is null
       and (p.fecha_hora is null or p.fecha_hora > now() - interval '3 hours')
       and (p.fecha_hora is null or p.fecha_hora < now() + interval '21 days')), '[]');
end $$;

-- La cuota de inscripción, como gasto de la caja de la liga (una vez)
create or replace function torneo_cuota_a_caja(p_equipo uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare e torneo_equipos; t torneos; v_id uuid;
begin
  select * into e from torneo_equipos where id = p_equipo;
  if not found or e.liga_id is null then raise exception 'Este equipo no es una liga de la app'; end if;
  perform exigir_admin(e.liga_id);
  select * into t from torneos where id = e.torneo_id;
  if t.cuota_equipo <= 0 then raise exception 'El torneo no tiene cuota'; end if;
  if e.caja_extra_id is not null and exists (select 1 from caja_extras where id = e.caja_extra_id) then
    raise exception 'Ya está apuntada en la caja';
  end if;
  v_id := caja_extra(e.liga_id, current_date, left('Inscripción ' || t.nombre, 80), t.cuota_equipo, 'jugadores');
  update torneo_equipos set caja_extra_id = v_id where id = p_equipo;
  return v_id;
end $$;

-- ───────────── Fantasy del torneo ─────────────
create table if not exists torneo_fantasy_fichas (
  id         uuid primary key default gen_random_uuid(),
  torneo_id  uuid not null references torneos(id) on delete cascade,
  perfil_id  uuid not null references perfiles(id) on delete cascade,
  equipo_id  uuid not null references torneo_equipos(id) on delete cascade,
  clave      text not null,
  nombre     text not null,
  capitan    boolean not null default false,
  desde      timestamptz not null default now(),
  hasta      timestamptz
);
create index if not exists torneo_fantasy_fichas_t on torneo_fantasy_fichas (torneo_id, perfil_id);
create unique index if not exists torneo_fantasy_fichas_una on torneo_fantasy_fichas (torneo_id, perfil_id, equipo_id, clave)
  where hasta is null;
alter table torneo_fantasy_fichas enable row level security;
revoke all on torneo_fantasy_fichas from anon, authenticated;

-- Puntos de una fila del acta: jugar 1 · gol 3 · asistencia 2 · MVP 5 · portería a cero 3 · amarilla −1 · roja −3
create or replace function _torneo_pts(g torneo_goles, p torneo_partidos) returns int
language sql immutable set search_path = public as $$
  select 1 + 3 * g.goles + 2 * g.asistencias + case when g.mvp then 5 else 0 end
         - g.amarillas - case when g.roja then 3 else 0 end
         + case when g.portero and (case when p.local = g.equipo_id then p.goles_visitante else p.goles_local end) = 0 then 3 else 0 end
$$;

-- Jugadores que se pueden fichar: plantillas de las ligas inscritas y nombres de las actas
create or replace function _torneo_pool(p_torneo uuid)
returns table (equipo_id uuid, equipo text, clave text, nombre text, puntos int, partidos int, precio int)
language sql stable security definer set search_path = public as $$
  with base as (
    select e.id eq, e.nombre en, m.id::text k, nombre_miembro(m.id) n
      from torneo_equipos e join miembros m on m.liga_id = e.liga_id
     where e.torneo_id = p_torneo and e.estado = 'inscrito' and not m.espectador and m.estado in ('activo', 'pendiente_registro')
    union
    select e.id, e.nombre, _torneo_clave_jugador(g.miembro_id, g.nombre), max(g.nombre)
      from torneo_goles g join torneo_equipos e on e.id = g.equipo_id
     where e.torneo_id = p_torneo
     group by e.id, e.nombre, _torneo_clave_jugador(g.miembro_id, g.nombre)
  ), pts as (
    select g.equipo_id eq, _torneo_clave_jugador(g.miembro_id, g.nombre) k, sum(_torneo_pts(g, p))::int pts, count(*)::int pj
      from torneo_goles g join torneo_partidos p on p.id = g.partido_id
     where p.torneo_id = p_torneo and p.goles_local is not null
     group by 1, 2
  )
  select distinct on (b.eq, b.k) b.eq, b.en, b.k, b.n, coalesce(x.pts, 0), coalesce(x.pj, 0),
         least(15, greatest(4, 4 + floor(coalesce(x.pts, 0)::numeric / greatest(coalesce(x.pj, 0), 1))::int))
    from base b left join pts x on x.eq = b.eq and x.k = b.k
   order by b.eq, b.k
$$;

-- Puntos de un fichaje: lo que hizo el jugador en los partidos jugados mientras era tuyo (×2 si era capitán)
create or replace function _torneo_pts_ficha(f torneo_fantasy_fichas) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(_torneo_pts(g, p)), 0)::int * case when f.capitan then 2 else 1 end
    from torneo_goles g join torneo_partidos p on p.id = g.partido_id
   where p.torneo_id = f.torneo_id and g.equipo_id = f.equipo_id and _torneo_clave_jugador(g.miembro_id, g.nombre) = f.clave
     and p.jugado_en >= f.desde and (f.hasta is null or p.jugado_en < f.hasta)
$$;

-- Mini-liga de cada participante: su equipo del torneo, o «espectadores» / «organización»
create or replace function _torneo_grupo(p_torneo uuid, p_perfil uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select e.nombre from torneo_equipos e where e.torneo_id = p_torneo and e.estado = 'inscrito'
        and (e.delegado = p_perfil or exists (select 1 from miembros m where m.liga_id = e.liga_id and m.perfil_id = p_perfil
                                                and m.estado = 'activo' and not m.espectador))
      order by e.creado_en limit 1),
    case when exists (select 1 from torneo_personas where torneo_id = p_torneo and perfil_id = p_perfil and rol = 'espectador')
         then 'Espectadores' else 'Organización' end)
$$;

create or replace function torneo_fantasy(p_torneo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t torneos; v_grupo text;
begin
  select * into t from torneos where id = p_torneo;
  if not found or not es_de_torneo(p_torneo) then raise exception 'Torneo no encontrado'; end if;
  v_grupo := _torneo_grupo(p_torneo, auth.uid());
  return jsonb_build_object(
    'activo', t.fantasy, 'presupuesto', 40, 'max', 5, 'grupo', v_grupo,
    'mi_equipo', coalesce((select jsonb_agg(jsonb_build_object('equipo_id', f.equipo_id, 'clave', f.clave, 'nombre', f.nombre,
                     'capitan', f.capitan, 'equipo', po.equipo, 'precio', po.precio, 'puntos_torneo', po.puntos,
                     'mis_puntos', (select sum(_torneo_pts_ficha(x)) from torneo_fantasy_fichas x where x.torneo_id = p_torneo
                                     and x.perfil_id = auth.uid() and x.equipo_id = f.equipo_id and x.clave = f.clave))
                     order by f.capitan desc, po.precio desc)
                     from torneo_fantasy_fichas f left join _torneo_pool(p_torneo) po on po.equipo_id = f.equipo_id and po.clave = f.clave
                    where f.torneo_id = p_torneo and f.perfil_id = auth.uid() and f.hasta is null), '[]'),
    'ranking', coalesce((select jsonb_agg(jsonb_build_object('perfil', r.perfil_id, 'nombre', r.nombre, 'puntos', r.pts,
                     'grupo', r.grupo, 'yo', r.perfil_id = auth.uid()) order by r.pts desc, r.nombre)
                     from (select f.perfil_id, coalesce(nullif(trim(pf.apodo), ''), pf.nombre) nombre, sum(_torneo_pts_ficha(f))::int pts,
                                  _torneo_grupo(p_torneo, f.perfil_id) grupo
                             from torneo_fantasy_fichas f join perfiles pf on pf.id = f.perfil_id
                            where f.torneo_id = p_torneo group by f.perfil_id, pf.apodo, pf.nombre) r), '[]'),
    'mercado', coalesce((select jsonb_agg(jsonb_build_object('equipo_id', po.equipo_id, 'equipo', po.equipo, 'clave', po.clave,
                     'nombre', po.nombre, 'puntos', po.puntos, 'partidos', po.partidos, 'precio', po.precio)
                     order by po.puntos desc, po.precio desc, po.nombre)
                     from _torneo_pool(p_torneo) po), '[]'));
end $$;

create or replace function torneo_fantasy_fichar(p_torneo uuid, p_equipo uuid, p_clave text) returns void
language plpgsql security definer set search_path = public as $$
declare t torneos; po record; v_n int; v_gasto int;
begin
  select * into t from torneos where id = p_torneo;
  if not found or not es_de_torneo(p_torneo) then raise exception 'Torneo no encontrado'; end if;
  if not t.fantasy then raise exception 'El Fantasy de este torneo está apagado'; end if;
  if t.estado = 'terminado' then raise exception 'El torneo ha terminado'; end if;
  select * into po from _torneo_pool(p_torneo) x where x.equipo_id = p_equipo and x.clave = p_clave;
  if not found then raise exception 'Jugador no encontrado'; end if;
  select count(*), coalesce(sum(x.precio), 0) into v_n, v_gasto
    from torneo_fantasy_fichas f join _torneo_pool(p_torneo) x on x.equipo_id = f.equipo_id and x.clave = f.clave
   where f.torneo_id = p_torneo and f.perfil_id = auth.uid() and f.hasta is null;
  if exists (select 1 from torneo_fantasy_fichas where torneo_id = p_torneo and perfil_id = auth.uid() and hasta is null
               and equipo_id = p_equipo and clave = p_clave) then
    raise exception 'Ya lo tienes';
  end if;
  if v_n >= 5 then raise exception 'Ya tienes 5: vende a uno antes'; end if;
  if v_gasto + po.precio > 40 then raise exception 'No te llega: te quedan % M', 40 - v_gasto; end if;
  insert into torneo_fantasy_fichas (torneo_id, perfil_id, equipo_id, clave, nombre, capitan)
  values (p_torneo, auth.uid(), p_equipo, p_clave, po.nombre, v_n = 0);
end $$;

create or replace function torneo_fantasy_vender(p_torneo uuid, p_equipo uuid, p_clave text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update torneo_fantasy_fichas set hasta = now()
   where torneo_id = p_torneo and perfil_id = auth.uid() and equipo_id = p_equipo and clave = p_clave and hasta is null;
  if not found then raise exception 'No lo tienes'; end if;
end $$;

-- Cambiar de capitán cierra los fichajes y los vuelve a abrir, para que el doble cuente desde ahora
create or replace function torneo_fantasy_capitan(p_torneo uuid, p_equipo uuid, p_clave text) returns void
language plpgsql security definer set search_path = public as $$
declare f torneo_fantasy_fichas;
begin
  if not exists (select 1 from torneo_fantasy_fichas where torneo_id = p_torneo and perfil_id = auth.uid() and hasta is null
                   and equipo_id = p_equipo and clave = p_clave) then
    raise exception 'No lo tienes';
  end if;
  for f in select * from torneo_fantasy_fichas where torneo_id = p_torneo and perfil_id = auth.uid() and hasta is null
             and (capitan or (equipo_id = p_equipo and clave = p_clave)) loop
    continue when f.capitan and f.equipo_id = p_equipo and f.clave = p_clave;
    update torneo_fantasy_fichas set hasta = now() where id = f.id;
    insert into torneo_fantasy_fichas (torneo_id, perfil_id, equipo_id, clave, nombre, capitan)
    values (f.torneo_id, f.perfil_id, f.equipo_id, f.clave, f.nombre, not f.capitan);
  end loop;
end $$;

create or replace function torneo_fantasy_activar(p_torneo uuid, p_activo boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform exigir_organizador(p_torneo);
  update torneos set fantasy = p_activo where id = p_torneo;
end $$;

do $$
declare f text;
begin
  foreach f in array array['partidos_torneo_liga(uuid)', 'torneo_cuota_a_caja(uuid)', 'torneo_fantasy(uuid)',
    'torneo_fantasy_fichar(uuid,uuid,text)', 'torneo_fantasy_vender(uuid,uuid,text)', 'torneo_fantasy_capitan(uuid,uuid,text)',
    'torneo_fantasy_activar(uuid,boolean)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['_torneo_pts(torneo_goles,torneo_partidos)', '_torneo_pool(uuid)',
    '_torneo_pts_ficha(torneo_fantasy_fichas)', '_torneo_grupo(uuid,uuid)', 't_torneo_jugado_en()'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
