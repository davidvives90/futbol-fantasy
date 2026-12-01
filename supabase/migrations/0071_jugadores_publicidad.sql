-- 0071: publicidad configurable desde el panel máster, revelar equipos con suspense, ubicación del campo,
-- «¿Se juega?» si llueve, química entre jugadores y gala de fin de temporada.

-- ───────── Publicidad configurable (panel máster)
alter table config_app add column if not exists publicidad jsonb not null default jsonb_build_object(
  'activa', true,
  'movil', jsonb_build_object('activa', true, 'primero_min', 5, 'cada_min', 10, 'max_dia', 3, 'dias_gracia', 2, 'intersticial', ''),
  'web', jsonb_build_object('activa', true, 'inferior', true, 'laterales', true)
);
-- Liga sin anuncios (p. ej. patrocinada): quien la tenga elegida no ve anuncios
alter table ligas add column if not exists sin_publicidad boolean not null default false;

create or replace function config_app_publica() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('version_minima_android', version_minima_android, 'url_descarga', url_descarga,
                            'porra_global', porra_global, 'publicidad', publicidad)
    from config_app limit 1
$$;
grant execute on function config_app_publica() to anon, authenticated;

create or replace function master_guardar_publicidad(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_master() then raise exception 'Solo para la cuenta máster'; end if;
  if jsonb_typeof(p) <> 'object' then raise exception 'Configuración no válida'; end if;
  update config_app set publicidad = p, actualizado_en = now();
end $$;
revoke execute on function master_guardar_publicidad(jsonb) from public, anon;
grant execute on function master_guardar_publicidad(jsonb) to authenticated;

create or replace function master_liga_sin_publicidad(p_liga uuid, p_sin boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_master() then raise exception 'Solo para la cuenta máster'; end if;
  update ligas set sin_publicidad = p_sin where id = p_liga;
end $$;
revoke execute on function master_liga_sin_publicidad(uuid, boolean) from public, anon;
grant execute on function master_liga_sin_publicidad(uuid, boolean) to authenticated;

-- ───────── Revelar los equipos con suspense (ajuste de la liga)
alter table ligas add column if not exists revelar_equipos boolean not null default true;

-- ───────── Ubicación del campo (para el tiempo)
alter table ligas add column if not exists campo_lat numeric(9,6), add column if not exists campo_lon numeric(9,6);

-- ───────── «¿Se juega?» (si la previsión da lluvia)
create table if not exists partido_se_juega (
  partido_id uuid not null references partidos(id) on delete cascade,
  miembro_id uuid not null references miembros(id) on delete cascade,
  juega boolean not null,
  creado_en timestamptz not null default now(),
  primary key (partido_id, miembro_id)
);
alter table partido_se_juega enable row level security;
drop policy if exists se_juega_ver on partido_se_juega;
create policy se_juega_ver on partido_se_juega for select to authenticated
  using (exists (select 1 from partidos p where p.id = partido_id and es_miembro(p.liga_id)));

create or replace function votar_se_juega(p_partido uuid, p_juega boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p partidos; v_yo uuid;
begin
  select * into p from partidos where id = p_partido;
  if not found or not es_miembro(p.liga_id) then raise exception 'Partido no encontrado'; end if;
  if p.fecha_hora < now() or not (p.estado in ('abierto', 'completo', 'equipos_hechos')) then
    raise exception 'Este partido ya no admite votos';
  end if;
  v_yo := mi_miembro(p.liga_id);
  insert into partido_se_juega (partido_id, miembro_id, juega) values (p_partido, v_yo, p_juega)
  on conflict (partido_id, miembro_id) do update set juega = excluded.juega, creado_en = now();
  return jsonb_build_object(
    'si', (select count(*) from partido_se_juega where partido_id = p_partido and juega),
    'no', (select count(*) from partido_se_juega where partido_id = p_partido and not juega));
end $$;
revoke execute on function votar_se_juega(uuid, boolean) from public, anon;
grant execute on function votar_se_juega(uuid, boolean) to authenticated;

-- ───────── Química: resultado de cada jugador en cada partido cerrado, con su equipo
create or replace function _resultados_liga(p_liga uuid, p_desde timestamptz default null, p_hasta timestamptz default null)
returns table (partido_id uuid, miembro_id uuid, equipo int, res int, num_equipos int, fecha timestamptz)
language sql stable security definer set search_path = public as $$
  select pf.partido_id, pf.miembro_id, c.equipo::int, (pf.victorias - pf.derrotas)::int, pa.num_equipos::int, pa.fecha_hora
    from puntos_fantasy pf
    join partidos pa on pa.id = pf.partido_id and pa.liga_id = p_liga and pa.estado = 'cerrado'
    join convocatorias c on c.partido_id = pf.partido_id and c.miembro_id = pf.miembro_id and c.equipo is not null
   where (p_desde is null or pa.fecha_hora >= p_desde) and (p_hasta is null or pa.fecha_hora < p_hasta)
$$;
revoke execute on function _resultados_liga(uuid, timestamptz, timestamptz) from public, anon, authenticated;

-- Con quién ganas más y contra quién (mínimo 3 partidos juntos o enfrentados)
create or replace function quimica_jugador(p_miembro uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_liga uuid;
begin
  select liga_id into v_liga from miembros where id = p_miembro;
  if v_liga is null or not es_miembro(v_liga) then raise exception 'Jugador no encontrado'; end if;
  return (
    with r as (select * from _resultados_liga(v_liga)),
         yo as (select * from r where miembro_id = p_miembro),
         juntos as (select o.miembro_id, count(*) n, count(*) filter (where y.res > 0) g,
                           count(*) filter (where y.res = 0) e, count(*) filter (where y.res < 0) p
                      from yo y join r o on o.partido_id = y.partido_id and o.equipo = y.equipo and o.miembro_id <> y.miembro_id
                     group by o.miembro_id),
         contra as (select o.miembro_id, count(*) n, count(*) filter (where y.res > 0) g,
                           count(*) filter (where y.res = 0) e, count(*) filter (where y.res < 0) p
                      from yo y join r o on o.partido_id = y.partido_id and o.equipo <> y.equipo and y.num_equipos = 2
                     group by o.miembro_id)
    select jsonb_build_object(
      'minimo', 3,
      'companeros', coalesce((select jsonb_agg(jsonb_build_object('miembro_id', miembro_id, 'nombre', nombre_miembro(miembro_id),
                                'partidos', n, 'ganados', g, 'empatados', e, 'perdidos', p, 'pct', round(100.0 * g / n))
                                order by (1.0 * g / n) desc, n desc) from juntos where n >= 3), '[]'),
      'rivales', coalesce((select jsonb_agg(jsonb_build_object('miembro_id', miembro_id, 'nombre', nombre_miembro(miembro_id),
                                'partidos', n, 'ganados', g, 'empatados', e, 'perdidos', p, 'pct', round(100.0 * g / n))
                                order by (1.0 * g / n) desc, n desc) from contra where n >= 3), '[]'))
  );
end $$;
revoke execute on function quimica_jugador(uuid) from public, anon;
grant execute on function quimica_jugador(uuid) to authenticated;

-- Las mejores parejas de la liga (mínimo 3 partidos en el mismo equipo)
create or replace function quimica_liga(p_liga uuid, p_desde timestamptz default null, p_hasta timestamptz default null)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not es_miembro(p_liga) then raise exception 'No perteneces a esta liga'; end if;
  return coalesce((
    with r as (select * from _resultados_liga(p_liga, p_desde, p_hasta)),
         parejas as (select a.miembro_id a, b.miembro_id b, count(*) n, count(*) filter (where a.res > 0) g
                       from r a join r b on b.partido_id = a.partido_id and b.equipo = a.equipo and b.miembro_id > a.miembro_id
                      group by 1, 2)
    select jsonb_agg(x order by (x ->> 'pct')::numeric desc, (x ->> 'partidos')::int desc)
      from (select jsonb_build_object('a', a, 'b', b, 'nombre_a', nombre_miembro(a), 'nombre_b', nombre_miembro(b),
                                      'partidos', n, 'ganados', g, 'pct', round(100.0 * g / n)) x
              from parejas where n >= 3 order by (1.0 * g / n) desc, n desc limit 5) y), '[]');
end $$;
revoke execute on function quimica_liga(uuid, timestamptz, timestamptz) from public, anon;
grant execute on function quimica_liga(uuid, timestamptz, timestamptz) to authenticated;

-- ───────── Gala de fin de temporada: premios + «tu temporada»
-- p_temporada null = la temporada en curso (desde la última cerrada hasta hoy)
create or replace function gala_temporada(p_liga uuid, p_temporada uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_desde timestamptz; v_hasta timestamptz; v_nombre text; v_min int; v_yo uuid; v_premios jsonb; v_yo_j jsonb;
        v_racha int; v_pareja jsonb; v_bajas jsonb; v_partidos int;
begin
  if not es_miembro(p_liga) then raise exception 'No perteneces a esta liga'; end if;
  if p_temporada is not null then
    select desde, hasta, nombre into v_desde, v_hasta, v_nombre from temporadas_cerradas where id = p_temporada and liga_id = p_liga;
    if not found then raise exception 'Temporada no encontrada'; end if;
  else
    v_desde := inicio_temporada(p_liga);
    v_hasta := now() + interval '1 second';
    v_nombre := null;
  end if;
  v_yo := mi_miembro(p_liga);

  create temp table if not exists _gala (liga_id uuid, miembro_id uuid, partidos bigint, puntos_total numeric, puntos_media numeric,
    goles bigint, goles_partido numeric, asistencias bigint, nota_media numeric, mvps bigint, victorias bigint, empates bigint,
    derrotas bigint, pct_victorias numeric) on commit drop;
  delete from _gala where true;
  insert into _gala select * from rendimiento_periodo(p_liga, v_desde, v_hasta);
  select count(distinct partido_id) into v_partidos from _resultados_liga(p_liga, v_desde, v_hasta);
  select coalesce(ceil(max(partidos) / 2.0), 1) into v_min from _gala;

  select coalesce(jsonb_agg(jsonb_build_object('tipo', tipo, 'miembro_id', miembro_id, 'nombre', nombre_miembro(miembro_id), 'valor', valor)
                            order by orden), '[]')
    into v_premios
    from (
      select 1 orden, miembro_id, 'campeon' tipo, puntos_total valor, rank() over (order by puntos_total desc) rk from _gala
      union all select 2, miembro_id, 'mvp', mvps, rank() over (order by mvps desc) from _gala where mvps > 0
      union all select 3, miembro_id, 'pichichi', goles, rank() over (order by goles desc) from _gala where goles > 0
      union all select 4, miembro_id, 'asistente', asistencias, rank() over (order by asistencias desc) from _gala where asistencias > 0
      union all select 5, miembro_id, 'mejor_nota', nota_media, rank() over (order by nota_media desc) from _gala
                 where nota_media is not null and partidos >= v_min
      union all select 6, miembro_id, 'ganador', pct_victorias, rank() over (order by pct_victorias desc) from _gala
                 where pct_victorias is not null and partidos >= v_min
      union all select 7, miembro_id, 'fiel', partidos, rank() over (order by partidos desc) from _gala
    ) x where rk = 1;

  -- El que más se borra (con humor): más «No voy» en el periodo
  select jsonb_build_object('tipo', 'borrado', 'miembro_id', miembro_id, 'nombre', nombre_miembro(miembro_id), 'valor', n)
    into v_bajas
    from (select c.miembro_id, count(*) n from convocatorias c join partidos pa on pa.id = c.partido_id
           where pa.liga_id = p_liga and c.estado = 'baja'
             and (v_desde is null or pa.fecha_hora >= v_desde) and pa.fecha_hora < v_hasta
           group by c.miembro_id order by n desc limit 1) b
   where n >= 2;
  if v_bajas is not null then v_premios := v_premios || jsonb_build_array(v_bajas); end if;

  -- La mejor pareja
  select q -> 0 into v_pareja from quimica_liga(p_liga, v_desde, v_hasta) q;
  if v_pareja is not null then
    v_premios := v_premios || jsonb_build_array(jsonb_build_object('tipo', 'pareja', 'nombre',
                   (v_pareja ->> 'nombre_a') || ' y ' || (v_pareja ->> 'nombre_b'), 'valor', v_pareja -> 'pct',
                   'partidos', v_pareja -> 'partidos'));
  end if;

  -- Tu temporada: tus números, tu mejor racha de victorias y tu pareja ideal
  with s as (select fecha, res > 0 w from _resultados_liga(p_liga, v_desde, v_hasta) where miembro_id = v_yo),
       g as (select w, row_number() over (order by fecha) - row_number() over (partition by w order by fecha) grp from s)
  select coalesce(max(n), 0) into v_racha from (select count(*) n from g where w group by grp) z;

  select to_jsonb(gx) || jsonb_build_object(
           'racha', v_racha,
           'puesto', (select count(*) + 1 from _gala o where o.puntos_total > gx.puntos_total),
           'jugadores', (select count(*) from _gala),
           'pareja', (with r as (select * from _resultados_liga(p_liga, v_desde, v_hasta)),
                           j as (select o.miembro_id, count(*) n, count(*) filter (where y.res > 0) gn
                                   from r y join r o on o.partido_id = y.partido_id and o.equipo = y.equipo and o.miembro_id <> y.miembro_id
                                  where y.miembro_id = v_yo group by o.miembro_id)
                      select jsonb_build_object('nombre', nombre_miembro(miembro_id), 'partidos', n, 'pct', round(100.0 * gn / n))
                        from j where n >= 3 order by (1.0 * gn / n) desc, n desc limit 1))
    into v_yo_j
    from _gala gx where gx.miembro_id = v_yo;

  return jsonb_build_object(
    'nombre', v_nombre, 'en_curso', p_temporada is null,
    'desde', v_desde, 'hasta', least(v_hasta, now()), 'partidos', v_partidos,
    'premios', v_premios, 'yo', v_yo_j);
end $$;
revoke execute on function gala_temporada(uuid, uuid) from public, anon;
grant execute on function gala_temporada(uuid, uuid) to authenticated;
