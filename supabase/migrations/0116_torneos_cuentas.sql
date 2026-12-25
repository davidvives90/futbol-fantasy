-- 0116: cuentas de los torneos. La organización lleva lo que ha pagado cada EQUIPO (normalmente, por adelantado).
-- Cada equipo reparte su cuota entre los suyos como quiera; eso solo lo ve su liga.
-- Además, en un torneo solo juegan los de la liga: ya no se escriben nombres a mano.

-- ── 1. Lo que ha pagado cada equipo ──
alter table torneo_equipos add column if not exists pagado_importe numeric(8,2) not null default 0 check (pagado_importe >= 0);
alter table torneo_equipos add column if not exists pagado_en timestamptz;

create or replace function torneo_equipo_pago(p_equipo uuid, p_importe numeric) returns void
language plpgsql security definer set search_path = public as $$
declare e torneo_equipos; v_cuota numeric;
begin
  select * into e from torneo_equipos where id = p_equipo;
  if not found then raise exception 'Equipo no encontrado'; end if;
  perform exigir_organizador(e.torneo_id);
  select cuota_equipo into v_cuota from torneos where id = e.torneo_id;
  if v_cuota <= 0 then raise exception 'El torneo no tiene cuota'; end if;
  if p_importe is null or p_importe < 0 or p_importe > v_cuota then raise exception 'El importe tiene que estar entre 0 y la cuota'; end if;
  update torneo_equipos set pagado_importe = round(p_importe, 2), pagado = round(p_importe, 2) >= v_cuota,
         pagado_en = case when p_importe > 0 then now() end
   where id = p_equipo;
end $$;

-- Si cambia la cuota, cambia quién está al día
create or replace function t_torneo_cuota() returns trigger language plpgsql security definer set search_path = public as $$
begin
  update torneo_equipos set pagado = new.cuota_equipo > 0 and pagado_importe >= new.cuota_equipo where torneo_id = new.id;
  return null;
end $$;
drop trigger if exists torneo_cuota on torneos;
create trigger torneo_cuota after update of cuota_equipo on torneos
  for each row when (old.cuota_equipo is distinct from new.cuota_equipo) execute function t_torneo_cuota();

-- ── 2. El reparto dentro del equipo ──
create table if not exists torneo_reparto (
  equipo_id uuid primary key references torneo_equipos(id) on delete cascade,
  metodo text not null check (metodo in ('iguales', 'fijos', 'partidos', 'mano')),
  miembros uuid[],
  manual jsonb,
  aplicado_en timestamptz not null default now()
);
alter table torneo_reparto enable row level security;
revoke all on torneo_reparto from anon, authenticated;

alter table movimientos add column if not exists torneo_equipo uuid references torneo_equipos(id) on delete set null;
create index if not exists movimientos_torneo_equipo_ix on movimientos (torneo_equipo) where torneo_equipo is not null;

-- Lo que toca a cada uno. Por partidos: cada partido cuesta lo mismo y lo pagan los que jugaron (solo los ya jugados).
create or replace function _torneo_reparto(p_equipo uuid, p_metodo text, p_miembros uuid[], p_manual jsonb)
returns table (miembro_id uuid, importe numeric, partidos int)
language plpgsql stable security definer set search_path = public as $$
declare e torneo_equipos; v_cuota numeric; v_total int; v_con int; v_pesos jsonb; v_rep jsonb;
begin
  select * into e from torneo_equipos where id = p_equipo;
  select cuota_equipo into v_cuota from torneos where id = e.torneo_id;
  with pa as (select p.id, p.convocados_en is not null revisado from torneo_partidos p
               where p_equipo in (p.local, p.visitante) and p.goles_local is not null),
  j as (select pa.id, m.id mi from pa join miembros m on m.liga_id = e.liga_id
         where case when pa.revisado
                    then exists (select 1 from torneo_convocados c where c.partido_id = pa.id and c.equipo_id = p_equipo and c.miembro_id = m.id)
                    else exists (select 1 from torneo_asistencia a where a.partido_id = pa.id and a.miembro_id = m.id and a.va) end),
  n as (select j.id, count(*) c from j group by j.id)
  select (select count(*) from torneo_partidos p where p_equipo in (p.local, p.visitante)), (select count(*) from n),
         coalesce((select jsonb_object_agg(x.mi::text, jsonb_build_object('n', x.v, 'w', x.w))
                     from (select j.mi, count(*) v, sum(1.0 / n.c) w from j join n on n.id = j.id group by j.mi) x), '{}')
    into v_total, v_con, v_pesos;
  if p_metodo = 'mano' then
    v_rep := coalesce(p_manual, '{}');
  elsif p_metodo = 'partidos' then
    v_rep := case when v_con = 0 then '{}'
                  else _caja_repartir(round(v_cuota * v_con / v_total, 2), (select jsonb_object_agg(k, v -> 'w') from jsonb_each(v_pesos) x(k, v))) end;
  else
    v_rep := _caja_repartir(v_cuota, coalesce((select jsonb_object_agg(m.id::text, 1) from miembros m
               where m.liga_id = e.liga_id and m.estado in ('activo', 'pendiente_registro') and not m.espectador
                 and case when p_metodo = 'fijos' then m.rango = 'fijo' else p_miembros is null or m.id = any(p_miembros) end), '{}'));
  end if;
  return query select m.id, coalesce((v_rep ->> m.id::text)::numeric, 0), coalesce((v_pesos -> m.id::text ->> 'n')::int, 0)
    from miembros m where m.liga_id = e.liga_id;
end $$;

-- Las cuentas del equipo: las ve toda la liga. Con p_metodo, cómo quedaría sin guardar nada (solo el admin).
create or replace function torneo_cuentas_equipo(p_equipo uuid, p_metodo text default null, p_miembros uuid[] default null, p_manual jsonb default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare e torneo_equipos; t torneos; r torneo_reparto; v_met text; v_mi uuid[]; v_man jsonb; v_jug jsonb; v_admin boolean;
begin
  select * into e from torneo_equipos where id = p_equipo;
  if not found or e.liga_id is null or not es_miembro(e.liga_id) then raise exception 'Equipo no encontrado'; end if;
  v_admin := es_admin(e.liga_id);
  select * into t from torneos where id = e.torneo_id;
  select * into r from torneo_reparto where equipo_id = p_equipo;
  if v_admin and p_metodo is not null then
    if p_metodo not in ('iguales', 'fijos', 'partidos', 'mano') then raise exception 'Reparto no válido'; end if;
    v_met := p_metodo; v_mi := p_miembros; v_man := p_manual;
  else
    v_met := coalesce(r.metodo, 'iguales'); v_mi := r.miembros; v_man := r.manual;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('miembro_id', x.id, 'nombre', x.nombre, 'fijo', x.fijo, 'partidos', x.partidos,
             'participa', x.importe > 0, 'importe', x.importe, 'ya', x.ya, 'yo', x.yo) order by lower(x.nombre)), '[]')
    into v_jug
    from (select m.id, nombre_miembro(m.id) nombre, m.rango = 'fijo' fijo, c.partidos, c.importe, m.perfil_id = auth.uid() yo,
                 m.estado in ('activo', 'pendiente_registro') and not m.espectador dentro,
                 coalesce((select -sum(mv.importe) from movimientos mv where mv.torneo_equipo = p_equipo and mv.miembro_id = m.id), 0) ya
            from miembros m join _torneo_reparto(p_equipo, v_met, v_mi, v_man) c on c.miembro_id = m.id
           where m.liga_id = e.liga_id) x
   where x.dentro or x.importe > 0 or x.ya > 0;
  return jsonb_build_object(
    'torneo', t.nombre, 'equipo', e.nombre, 'cuota', t.cuota_equipo, 'pagado_importe', e.pagado_importe, 'pagado', e.pagado,
    'admin', v_admin, 'metodo', v_met, 'guardado', r.equipo_id is not null, 'aplicado_en', r.aplicado_en,
    'partidos', (select count(*) from torneo_partidos p where p_equipo in (p.local, p.visitante)),
    'jugados', (select count(*) from torneo_partidos p where p_equipo in (p.local, p.visitante) and p.goles_local is not null),
    'jugadores', v_jug);
end $$;

-- Pasar el reparto a las cuentas de cada uno. Se puede repetir: sustituye lo anterior, no lo duplica.
create or replace function torneo_reparto_aplicar(p_equipo uuid, p_metodo text, p_miembros uuid[] default null, p_manual jsonb default null)
returns void language plpgsql security definer set search_path = public as $$
declare e torneo_equipos; t torneos; v_suma numeric; v_man jsonb;
begin
  select * into e from torneo_equipos where id = p_equipo for update;
  if not found or e.liga_id is null then raise exception 'Equipo no encontrado'; end if;
  perform exigir_admin(e.liga_id);
  select * into t from torneos where id = e.torneo_id;
  if t.cuota_equipo <= 0 then raise exception 'El torneo no tiene cuota'; end if;
  if p_metodo is null or p_metodo not in ('iguales', 'fijos', 'partidos', 'mano') then raise exception 'Reparto no válido'; end if;
  if p_metodo = 'mano' then
    if exists (select 1 from jsonb_each_text(coalesce(p_manual, '{}')) x(k, v)
                where v::numeric < 0 or not exists (select 1 from miembros m where m.id::text = x.k and m.liga_id = e.liga_id)) then
      raise exception 'Hay un importe no válido';
    end if;
    select jsonb_object_agg(k, round(v::numeric, 2)) into v_man from jsonb_each_text(coalesce(p_manual, '{}')) x(k, v) where v::numeric > 0;
  end if;
  select coalesce(sum(importe), 0) into v_suma from _torneo_reparto(p_equipo, p_metodo, p_miembros, v_man);
  if p_metodo = 'mano' and v_suma <> t.cuota_equipo then raise exception 'Los importes tienen que sumar la cuota'; end if;
  if v_suma = 0 then
    if p_metodo = 'partidos' then raise exception 'Aún no se ha jugado ningún partido'; end if;
    raise exception 'No hay nadie entre quien repartir';
  end if;
  delete from movimientos where torneo_equipo = p_equipo;
  insert into movimientos (liga_id, miembro_id, tipo, importe, concepto, registrado_por, torneo_equipo)
  select e.liga_id, c.miembro_id, 'cargo', -c.importe, left('Inscripción ' || t.nombre, 80), mi_miembro(e.liga_id), p_equipo
    from _torneo_reparto(p_equipo, p_metodo, p_miembros, v_man) c where c.importe > 0;
  insert into torneo_reparto (equipo_id, metodo, miembros, manual)
  values (p_equipo, p_metodo, case when p_metodo = 'iguales' then p_miembros end, v_man)
  on conflict (equipo_id) do update set metodo = excluded.metodo, miembros = excluded.miembros, manual = excluded.manual, aplicado_en = now();
end $$;

create or replace function torneo_reparto_quitar(p_equipo uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_liga uuid;
begin
  select liga_id into v_liga from torneo_equipos where id = p_equipo;
  if v_liga is null then raise exception 'Equipo no encontrado'; end if;
  perform exigir_admin(v_liga);
  delete from movimientos where torneo_equipo = p_equipo;
  delete from torneo_reparto where equipo_id = p_equipo;
end $$;

-- El camino de antes repartía entre quienes jugaron en la liga ese mes, no en el torneo
create or replace function torneo_cuota_a_caja(p_equipo uuid) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  raise exception 'Actualiza la app para repartir la cuota del torneo';
end $$;

-- ── 3. Lo que ha pagado un equipo lo ven la organización y ese equipo. Solo juegan los de la liga ──
do $mig$
declare d text; n text;
begin
  d := pg_get_functiondef('torneo_detalle(uuid)'::regprocedure);
  n := replace(d, '''pagado'', e.pagado,', '''pagado'', case when x.ve then e.pagado end, ''pagado_importe'', case when x.ve then e.pagado_importe end,');
  n := replace(n, 'from torneo_equipos e where e.torneo_id = p_torneo), ''[]''),
    ''partidos''', 'from torneo_equipos e, lateral (select v_org or e.delegado = auth.uid() or exists (select 1 from miembros m
                          where m.liga_id = e.liga_id and m.perfil_id = auth.uid() and m.estado = ''activo'') ve) x
                 where e.torneo_id = p_torneo), ''[]''),
    ''partidos''');
  if n = d or n !~ 'lateral \(select v_org' or n !~ 'case when x.ve then e.pagado_importe' then raise exception 'No encaja: torneo_detalle'; end if;
  execute n;

  d := pg_get_functiondef('torneo_equipo_accion(uuid,text,uuid)'::regprocedure);
  n := replace(d, 'when ''pagado'' then update torneo_equipos set pagado = true where id = p_equipo;',
                  'when ''pagado'' then perform torneo_equipo_pago(p_equipo, (select cuota_equipo from torneos where id = e.torneo_id));');
  n := replace(n, 'when ''no_pagado'' then update torneo_equipos set pagado = false where id = p_equipo;',
                  'when ''no_pagado'' then perform torneo_equipo_pago(p_equipo, 0);');
  if n ~ 'set pagado' or n = d then raise exception 'No encaja: torneo_equipo_accion'; end if;
  execute n;

  d := pg_get_functiondef('_torneo_arbitro_jugador(uuid,uuid,text)'::regprocedure);
  n := replace(d, '    v_nombre := left(trim(substr(v_id, 3)), 40);
    if v_nombre = '''' then return null; end if;
    v_clave := lower(v_nombre); v_id := ''n:'' || v_nombre;
', '    raise exception ''En el torneo solo juegan los de la liga: añade antes al jugador a la liga'';
');
  if n = d then raise exception 'No encaja: _torneo_arbitro_jugador'; end if;
  execute n;
end $mig$;

create or replace function _torneo_candidatos(p_partido uuid, p_equipo uuid)
returns table (id text, clave text, nombre text, dorsal smallint, miembro_id uuid, va boolean, convocado boolean)
language sql stable security definer set search_path = public as $$
  with s as (select x.clave from torneo_partidos p, lateral _torneo_sanciones(p.torneo_id, p.id) x
              where p.id = p_partido and x.equipo_id = p_equipo)
  select m.id::text, m.id::text, nombre_miembro(m.id), pf.dorsal::smallint, m.id,
         (select a.va from torneo_asistencia a where a.partido_id = p_partido and a.miembro_id = m.id),
         exists (select 1 from torneo_convocados v where v.partido_id = p_partido and v.equipo_id = p_equipo and v.miembro_id = m.id)
    from torneo_equipos e join miembros m on m.liga_id = e.liga_id left join perfiles pf on pf.id = m.perfil_id
   where e.id = p_equipo and not m.espectador and m.estado in ('activo', 'pendiente_registro')
     and m.id::text not in (select clave from s)
$$;

do $$
declare f text;
begin
  foreach f in array array['torneo_equipo_pago(uuid,numeric)', 'torneo_cuentas_equipo(uuid,text,uuid[],jsonb)',
                           'torneo_reparto_aplicar(uuid,text,uuid[],jsonb)', 'torneo_reparto_quitar(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['_torneo_reparto(uuid,text,uuid[],jsonb)', 't_torneo_cuota()', '_torneo_candidatos(uuid,uuid)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
