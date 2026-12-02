-- 0080: la caja, mes a mes.
-- Cada mes tiene su hoja: los partidos jugados con quién vino a cada uno, lo que le toca pagar a cada jugador y,
-- si el admin quiere, cambios solo para ese mes:
--   · otro reparto de la pista (a partes iguales o según los partidos de cada uno),
--   · el coste real del mes (la factura),
--   · recaudaciones especiales (p. ej. «Balón nuevo, 30 €») repartidas entre los que jugaron, según partidos o entre los fijos,
--   · el total de un jugador puesto a mano,
--   · asistencias corregidas y partidos que no están en la app (meses anteriores a usarla).
-- Nada de esto toca los partidos ni las estadísticas: es solo para las cuentas.
-- «Aplicar» (caja_aplicar_mes) cuadra la caja: apunta a cada jugador la diferencia entre lo que le toca y lo que ya
-- tenía apuntado ese mes, y lleva al bote lo que sobra. Se puede repetir: el cuadre anterior se sustituye.

create table if not exists caja_meses (
  liga_id uuid not null references ligas(id) on delete cascade,
  mes date not null,
  reparto text not null default 'normal' check (reparto in ('normal', 'iguales', 'partidos')),
  coste_real numeric(10,2) check (coste_real is null or coste_real >= 0),
  nota text,
  aplicado_en timestamptz,
  aplicado_por uuid references miembros(id) on delete set null,
  primary key (liga_id, mes),
  check (mes = date_trunc('month', mes)::date)
);

create table if not exists caja_extras (
  id uuid primary key default gen_random_uuid(),
  liga_id uuid not null references ligas(id) on delete cascade,
  mes date not null,
  concepto text not null check (length(trim(concepto)) between 1 and 80),
  importe numeric(10,2) not null check (importe > 0),
  reparto text not null default 'jugadores' check (reparto in ('jugadores', 'partidos', 'fijos')),
  creado_en timestamptz not null default now(),
  creado_por uuid references miembros(id) on delete set null
);
create index if not exists caja_extras_liga_mes on caja_extras (liga_id, mes);

-- Partidos que no están en la app (p. ej. de antes de usarla): solo cuentan para la caja
create table if not exists caja_partidos_extra (
  id uuid primary key default gen_random_uuid(),
  liga_id uuid not null references ligas(id) on delete cascade,
  fecha date not null,
  coste numeric(10,2) not null default 0 check (coste >= 0),
  nota text,
  creado_en timestamptz not null default now()
);
create index if not exists caja_partidos_extra_liga on caja_partidos_extra (liga_id, fecha);

-- Asistencias corregidas a mano (solo para la caja). «partido» es un partido de la app o uno de caja_partidos_extra.
create table if not exists caja_asistencias (
  liga_id uuid not null references ligas(id) on delete cascade,
  partido uuid not null,
  miembro_id uuid not null references miembros(id) on delete cascade,
  presente boolean not null,
  primary key (partido, miembro_id)
);
create index if not exists caja_asistencias_liga on caja_asistencias (liga_id);

-- Total del mes de un jugador puesto a mano (sustituye al calculado)
create table if not exists caja_ajustes (
  liga_id uuid not null references ligas(id) on delete cascade,
  mes date not null,
  miembro_id uuid not null references miembros(id) on delete cascade,
  importe numeric(10,2) not null check (importe >= 0),
  nota text,
  primary key (liga_id, mes, miembro_id)
);

alter table movimientos add column if not exists mes_caja date;
create index if not exists movimientos_mes_caja on movimientos (liga_id, mes_caja) where mes_caja is not null;
alter table bote_movimientos add column if not exists mes_caja date;
alter table bote_movimientos drop constraint if exists bote_movimientos_origen_check;
alter table bote_movimientos add constraint bote_movimientos_origen_check
  check (origen = any (array['sobrante', 'invitados', 'multa', 'manual', 'gasto', 'deficit', 'factura', 'cuadre', 'recaudacion']));

alter table caja_meses enable row level security;
alter table caja_extras enable row level security;
alter table caja_partidos_extra enable row level security;
alter table caja_asistencias enable row level security;
alter table caja_ajustes enable row level security;
drop policy if exists caja_meses_ver on caja_meses;
create policy caja_meses_ver on caja_meses for select using (es_miembro(liga_id));
drop policy if exists caja_extras_ver on caja_extras;
create policy caja_extras_ver on caja_extras for select using (es_miembro(liga_id));
drop policy if exists caja_partidos_extra_ver on caja_partidos_extra;
create policy caja_partidos_extra_ver on caja_partidos_extra for select using (es_miembro(liga_id));
drop policy if exists caja_asistencias_ver on caja_asistencias;
create policy caja_asistencias_ver on caja_asistencias for select using (es_miembro(liga_id));
drop policy if exists caja_ajustes_ver on caja_ajustes;
create policy caja_ajustes_ver on caja_ajustes for select using (es_miembro(liga_id));

-- Reparte «total» entre varias partes con pesos, en céntimos exactos (lo que sobra del redondeo, al primero)
create or replace function _caja_repartir(p_total numeric, p_pesos jsonb)
returns jsonb language sql immutable as $$
  with e as (
    select k, (v #>> '{}')::numeric w, row_number() over (order by k) rn
      from jsonb_each(p_pesos) as x(k, v) where (v #>> '{}')::numeric > 0
  ), s as (select sum(w) sw from e),
  r as (select k, rn, round(p_total * w / sw, 2) imp from e, s)
  select coalesce(jsonb_object_agg(k, imp + case when rn = 1 then p_total - (select sum(imp) from r) else 0 end), '{}')
    from r
$$;

/** La hoja del mes. La pueden ver todos los de la liga; solo el admin la cambia. */
create or replace function caja_mes(p_liga uuid, p_mes date)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  l ligas; cfg caja_meses; v_mes date; v_fin date; v_modo text; v_reparto text;
  v_estimado numeric := 0; v_facturas numeric; v_coste numeric; v_tarifa numeric;
  v_inv numeric; v_resto numeric; pa record; e record; v_rep jsonb; v_pesos jsonb;
  v_jug jsonb; v_par jsonb; v_ext jsonb; v_miembros jsonb;
  v_hay_datos boolean;
begin
  if not es_miembro(p_liga) and not es_master() then raise exception 'No eres de esta liga'; end if;
  select * into l from ligas where id = p_liga;
  v_mes := date_trunc('month', p_mes)::date;
  v_fin := (v_mes + interval '1 month')::date;
  select * into cfg from caja_meses where liga_id = p_liga and mes = v_mes;
  v_modo := coalesce(l.modo_cobro, 'por_partido');
  v_reparto := coalesce(cfg.reparto, 'normal');
  v_tarifa := coalesce(l.precio_invitado, 0);

  -- Partidos del mes: los jugados en la app y los apuntados solo para la caja
  create temp table if not exists _cm_p (partido uuid primary key, fecha date, coste numeric, extra boolean, nota text) on commit drop;
  delete from _cm_p where true;
  insert into _cm_p
  select p.id, (p.fecha_hora at time zone 'Europe/Madrid')::date,
         coalesce(nullif((select sum(coalesce(f.importe, 0)) from facturas f where f.partido_id = p.id), 0), p.coste_total, 0),
         false, p.coste_nota
    from partidos p
   where p.liga_id = p_liga and p.estado in ('jugado', 'post_partido', 'en_revision', 'cerrado')
     and (p.fecha_hora at time zone 'Europe/Madrid')::date >= v_mes and (p.fecha_hora at time zone 'Europe/Madrid')::date < v_fin;
  insert into _cm_p select x.id, x.fecha, x.coste, true, x.nota
    from caja_partidos_extra x where x.liga_id = p_liga and x.fecha >= v_mes and x.fecha < v_fin;

  -- Quién vino a cada uno: los confirmados, con las correcciones hechas en la caja
  create temp table if not exists _cm_a (partido uuid, miembro_id uuid, fijo boolean, orden timestamptz, primary key (partido, miembro_id)) on commit drop;
  delete from _cm_a where true;
  insert into _cm_a
  select c.partido_id, c.miembro_id, coalesce(c.rango, m.rango) = 'fijo', c.inscrito_en
    from convocatorias c join miembros m on m.id = c.miembro_id
   where c.partido_id in (select partido from _cm_p where not extra) and c.estado = 'confirmado';
  delete from _cm_a t using caja_asistencias a
   where a.partido = t.partido and a.miembro_id = t.miembro_id and not a.presente;
  insert into _cm_a
  select a.partido, a.miembro_id, m.rango = 'fijo', 'infinity'::timestamptz
    from caja_asistencias a join miembros m on m.id = a.miembro_id
   where a.partido in (select partido from _cm_p) and a.presente
  on conflict do nothing;

  -- Coste del mes: el real si se ha apuntado; si no, las facturas del periodo; si no, la suma de los partidos
  select coalesce(sum(coste), 0) into v_estimado from _cm_p;
  select sum(importe) into v_facturas from facturas
   where liga_id = p_liga and partido_id is null and importe is not null
     and periodo_desde >= v_mes and periodo_desde < v_fin;
  v_coste := coalesce(cfg.coste_real, v_facturas, v_estimado);
  -- Si el coste real no cuadra con lo estimado, cada partido pasa a costar su parte del real
  if v_coste <> v_estimado then
    v_pesos := (select coalesce(jsonb_object_agg(partido::text, case when v_estimado > 0 then coste else 1 end), '{}') from _cm_p);
    v_rep := _caja_repartir(v_coste, v_pesos);
    update _cm_p set coste = coalesce((v_rep ->> partido::text)::numeric, 0) where true;
  end if;

  -- Lo que toca a cada uno por la pista
  create temp table if not exists _cm_c (miembro_id uuid, concepto text, importe numeric) on commit drop;
  delete from _cm_c where true;

  if v_reparto in ('iguales', 'partidos') then
    v_pesos := (select coalesce(jsonb_object_agg(miembro_id::text, case when v_reparto = 'iguales' then 1 else n end), '{}')
                  from (select miembro_id, count(*) n from _cm_a group by miembro_id) x);
    insert into _cm_c select k::uuid, 'pista', (v #>> '{}')::numeric from jsonb_each(_caja_repartir(v_coste, v_pesos)) as x(k, v);
  elsif v_modo = 'cuota_mensual' then
    insert into _cm_c select m.id, 'pista', coalesce(l.cuota_mensual, 0)
      from miembros m where m.liga_id = p_liga and m.rango = 'fijo' and m.estado in ('activo', 'pendiente_registro')
       and coalesce(l.cuota_mensual, 0) > 0 and exists (select 1 from _cm_p);
    insert into _cm_c select miembro_id, 'pista', v_tarifa from _cm_a where not fijo and v_tarifa > 0;
  elsif v_modo = 'factura_mensual' then
    insert into _cm_c select miembro_id, 'pista', v_tarifa from _cm_a where not fijo and v_tarifa > 0;
    v_inv := (select count(*) from _cm_a where not fijo) * v_tarifa;
    v_resto := greatest(v_coste - v_inv, 0);
    v_pesos := (select coalesce(jsonb_object_agg(miembro_id::text, n), '{}')
                  from (select miembro_id, count(*) n from _cm_a
                         where fijo or not exists (select 1 from _cm_a where fijo) and v_tarifa = 0 group by miembro_id) x);
    insert into _cm_c select k::uuid, 'pista', (v #>> '{}')::numeric from jsonb_each(_caja_repartir(v_resto, v_pesos)) as x(k, v);
  elsif v_modo = 'tarifa_plana' then
    insert into _cm_c select miembro_id, 'pista', coalesce(l.tarifa_plana, 0) from _cm_a where coalesce(l.tarifa_plana, 0) > 0;
  else
    -- Por partido (y «invitados con tarifa y fijos el resto»): el coste de cada partido entre los que fueron
    for pa in select * from _cm_p loop
      v_inv := 0;
      if v_modo = 'invitados_resto' and v_tarifa > 0
         and exists (select 1 from _cm_a where partido = pa.partido and fijo)
         and exists (select 1 from _cm_a where partido = pa.partido and not fijo) then
        insert into _cm_c select miembro_id, 'pista', v_tarifa from _cm_a where partido = pa.partido and not fijo;
        v_inv := (select count(*) from _cm_a where partido = pa.partido and not fijo) * v_tarifa;
        v_pesos := (select coalesce(jsonb_object_agg(miembro_id::text, 1), '{}') from _cm_a where partido = pa.partido and fijo);
      else
        v_pesos := (select coalesce(jsonb_object_agg(miembro_id::text, 1), '{}') from _cm_a where partido = pa.partido);
      end if;
      v_resto := greatest(pa.coste - v_inv, 0);
      if v_resto > 0 and v_pesos <> '{}' then
        -- Igual que al cerrar un partido: cuota truncada al céntimo y los céntimos que sobran, al primero que se apuntó
        insert into _cm_c
        select x.miembro_id, 'pista',
               case when coalesce(l.redondeo, 0) > 0 then _redondear_cuota(v_resto / x.n, l.redondeo)
                    else trunc(v_resto / x.n, 2) + case when x.rn = 1 then v_resto - trunc(v_resto / x.n, 2) * x.n else 0 end end
          from (select a.miembro_id, count(*) over () n, row_number() over (order by a.orden, a.miembro_id) rn
                  from _cm_a a where a.partido = pa.partido and v_pesos ? a.miembro_id::text) x;
      end if;
    end loop;
  end if;

  -- Recaudaciones especiales del mes
  for e in select * from caja_extras where liga_id = p_liga and mes = v_mes order by creado_en loop
    if e.reparto = 'fijos' then
      v_pesos := (select coalesce(jsonb_object_agg(id::text, 1), '{}') from miembros
                   where liga_id = p_liga and rango = 'fijo' and estado in ('activo', 'pendiente_registro'));
    else
      v_pesos := (select coalesce(jsonb_object_agg(miembro_id::text, case when e.reparto = 'jugadores' then 1 else n end), '{}')
                    from (select miembro_id, count(*) n from _cm_a group by miembro_id) x);
    end if;
    insert into _cm_c select k::uuid, 'extra', (v #>> '{}')::numeric from jsonb_each(_caja_repartir(e.importe, v_pesos)) as x(k, v);
  end loop;

  -- Multas del mes (ya apuntadas al borrarse tarde: se muestran y se respetan)
  insert into _cm_c
  select miembro_id, 'multa', -sum(importe) from movimientos
   where liga_id = p_liga and tipo = 'cargo' and concepto like 'Multa%'
     and partido_id in (select partido from _cm_p where not extra)
   group by miembro_id;

  -- Lo que ya estaba apuntado de este mes en las cuentas de cada uno
  create temp table if not exists _cm_y (miembro_id uuid primary key, importe numeric) on commit drop;
  delete from _cm_y where true;
  insert into _cm_y
  select miembro_id, -sum(importe) from movimientos mv
   where mv.liga_id = p_liga and mv.miembro_id is not null and mv.tipo in ('cargo', 'ajuste')
     and (mv.partido_id in (select partido from _cm_p where not extra)
          or mv.mes_caja = v_mes
          or mv.concepto = 'Cuota ' || to_char(v_mes, 'MM/YYYY')
          or mv.factura_id in (select id from facturas where liga_id = p_liga and periodo_desde >= v_mes and periodo_desde < v_fin))
   group by miembro_id;

  select exists (select 1 from _cm_p) or exists (select 1 from caja_extras where liga_id = p_liga and mes = v_mes)
         or exists (select 1 from _cm_y) into v_hay_datos;

  with j as (
    select m.id miembro_id,
           coalesce(pe.apodo, pe.nombre, m.nombre_provisional, '?') nombre,
           m.rango = 'fijo' fijo,
           (select count(*) from _cm_a a where a.miembro_id = m.id) partidos,
           (select coalesce(sum(importe), 0) from _cm_c c where c.miembro_id = m.id and c.concepto = 'pista') pista,
           (select coalesce(sum(importe), 0) from _cm_c c where c.miembro_id = m.id and c.concepto = 'extra') extras,
           (select coalesce(sum(importe), 0) from _cm_c c where c.miembro_id = m.id and c.concepto = 'multa') multas,
           aj.importe manual, aj.nota nota_manual,
           coalesce((select importe from _cm_y y where y.miembro_id = m.id), 0) ya
      from miembros m
      left join perfiles pe on pe.id = m.perfil_id
      left join caja_ajustes aj on aj.liga_id = p_liga and aj.mes = v_mes and aj.miembro_id = m.id
     where m.liga_id = p_liga
  ), j2 as (
    select j.*, round(pista + extras + multas, 2) calculado,
           round(coalesce(manual, pista + extras + multas), 2) total
      from j
     where partidos > 0 or pista + extras + multas <> 0 or manual is not null or ya <> 0
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'miembro_id', miembro_id, 'nombre', nombre, 'fijo', fijo, 'partidos', partidos,
           'pista', round(pista, 2), 'extras', round(extras, 2), 'multas', round(multas, 2),
           'calculado', calculado, 'manual', manual, 'nota_manual', nota_manual, 'total', total,
           'ya', round(ya, 2), 'diferencia', round(total - ya, 2)) order by partidos desc, nombre), '[]')
    into v_jug from j2;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', p.partido, 'fecha', p.fecha, 'coste', round(p.coste, 2), 'extra', p.extra, 'nota', p.nota,
           'asistentes', (select coalesce(jsonb_agg(a.miembro_id), '[]') from _cm_a a where a.partido = p.partido),
           'corregido', exists (select 1 from caja_asistencias ca where ca.partido = p.partido))
           order by p.fecha, p.partido), '[]')
    into v_par from _cm_p p;

  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'concepto', concepto, 'importe', importe, 'reparto', reparto)
           order by creado_en), '[]')
    into v_ext from caja_extras where liga_id = p_liga and mes = v_mes;

  -- Para marcar asistencias: los miembros de la liga
  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'nombre', coalesce(pe.apodo, pe.nombre, m.nombre_provisional, '?'),
                                               'fijo', m.rango = 'fijo') order by m.rango <> 'fijo', coalesce(pe.apodo, pe.nombre, m.nombre_provisional)), '[]')
    into v_miembros
    from miembros m left join perfiles pe on pe.id = m.perfil_id
   where m.liga_id = p_liga and m.estado in ('activo', 'pendiente_registro');

  return jsonb_build_object(
    'mes', v_mes, 'modo', v_modo, 'reparto', v_reparto, 'nota', cfg.nota,
    'coste', round(v_coste, 2), 'coste_estimado', round(v_estimado, 2), 'coste_real', cfg.coste_real,
    'coste_facturas', v_facturas,
    'partidos', v_par, 'jugadores', v_jug, 'extras', v_ext, 'miembros', v_miembros,
    'total_extras', (select coalesce(sum(importe), 0) from caja_extras where liga_id = p_liga and mes = v_mes),
    'a_recaudar', (select coalesce(sum((x ->> 'total')::numeric), 0) from jsonb_array_elements(v_jug) x),
    'multas', (select coalesce(sum((x ->> 'multas')::numeric), 0) from jsonb_array_elements(v_jug) x),
    'pendiente', (select coalesce(sum(abs((x ->> 'diferencia')::numeric)), 0) from jsonb_array_elements(v_jug) x),
    'aplicado_en', cfg.aplicado_en,
    'hay_datos', v_hay_datos,
    'futuro', v_mes > date_trunc('month', now() at time zone 'Europe/Madrid')::date,
    'es_admin', es_admin(p_liga));
end $$;

/** Meses con algo que mostrar (del más reciente al más antiguo), con un resumen de cada uno. */
create or replace function caja_meses_lista(p_liga uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_desde date; v_hasta date; m date; r jsonb; out jsonb := '[]';
begin
  if not es_miembro(p_liga) and not es_master() then raise exception 'No eres de esta liga'; end if;
  v_hasta := date_trunc('month', now() at time zone 'Europe/Madrid')::date;
  select least(
           (select min(date_trunc('month', fecha_hora at time zone 'Europe/Madrid'))::date from partidos
             where liga_id = p_liga and estado in ('jugado', 'post_partido', 'en_revision', 'cerrado')),
           (select min(date_trunc('month', fecha))::date from caja_partidos_extra where liga_id = p_liga),
           (select min(mes) from caja_meses where liga_id = p_liga),
           (select min(mes) from caja_extras where liga_id = p_liga))
    into v_desde;
  v_desde := coalesce(v_desde, v_hasta);
  m := v_hasta;
  while m >= v_desde loop
    r := caja_mes(p_liga, m);
    if (r ->> 'hay_datos')::boolean or m = v_hasta then
      out := out || jsonb_build_object(
        'mes', m, 'partidos', jsonb_array_length(r -> 'partidos'), 'coste', r -> 'coste',
        'a_recaudar', r -> 'a_recaudar', 'pendiente', r -> 'pendiente', 'aplicado_en', r -> 'aplicado_en',
        'especial', r ->> 'reparto' <> 'normal' or jsonb_array_length(r -> 'extras') > 0
                    or exists (select 1 from caja_ajustes where liga_id = p_liga and caja_ajustes.mes = m));
    end if;
    m := (m - interval '1 month')::date;
  end loop;
  return out;
end $$;

-- ───────── Cambios (solo admin)

create or replace function caja_config_mes(p_liga uuid, p_mes date, p_reparto text, p_coste_real numeric, p_nota text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform exigir_admin(p_liga);
  insert into caja_meses (liga_id, mes, reparto, coste_real, nota)
  values (p_liga, date_trunc('month', p_mes)::date, coalesce(p_reparto, 'normal'), p_coste_real, nullif(trim(p_nota), ''))
  on conflict (liga_id, mes) do update
    set reparto = excluded.reparto, coste_real = excluded.coste_real, nota = excluded.nota;
end $$;

create or replace function caja_asistencia(p_liga uuid, p_partido uuid, p_miembro uuid, p_presente boolean)
returns void language plpgsql security definer set search_path = public as $$
declare v_base boolean;
begin
  perform exigir_admin(p_liga);
  if not exists (select 1 from miembros where id = p_miembro and liga_id = p_liga) then raise exception 'Jugador no válido'; end if;
  if exists (select 1 from partidos where id = p_partido and liga_id = p_liga) then
    v_base := exists (select 1 from convocatorias where partido_id = p_partido and miembro_id = p_miembro and estado = 'confirmado');
  elsif exists (select 1 from caja_partidos_extra where id = p_partido and liga_id = p_liga) then
    v_base := false;
  else
    raise exception 'Partido no válido';
  end if;
  if p_presente = v_base then
    delete from caja_asistencias where partido = p_partido and miembro_id = p_miembro;
  else
    insert into caja_asistencias (liga_id, partido, miembro_id, presente) values (p_liga, p_partido, p_miembro, p_presente)
    on conflict (partido, miembro_id) do update set presente = excluded.presente;
  end if;
end $$;

create or replace function caja_partido_extra(p_liga uuid, p_fecha date, p_coste numeric, p_nota text default null,
                                              p_asistentes uuid[] default '{}', p_id uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform exigir_admin(p_liga);
  if p_id is null then
    insert into caja_partidos_extra (liga_id, fecha, coste, nota) values (p_liga, p_fecha, coalesce(p_coste, 0), nullif(trim(p_nota), ''))
    returning id into v_id;
  else
    update caja_partidos_extra set fecha = p_fecha, coste = coalesce(p_coste, 0), nota = nullif(trim(p_nota), '')
     where id = p_id and liga_id = p_liga returning id into v_id;
    if v_id is null then raise exception 'Partido no válido'; end if;
    delete from caja_asistencias where partido = v_id;
  end if;
  insert into caja_asistencias (liga_id, partido, miembro_id, presente)
  select p_liga, v_id, m.id, true from miembros m where m.liga_id = p_liga and m.id = any (coalesce(p_asistentes, '{}'))
  on conflict do nothing;
  return v_id;
end $$;

create or replace function caja_borrar_partido_extra(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_liga uuid;
begin
  select liga_id into v_liga from caja_partidos_extra where id = p_id;
  if v_liga is null then return; end if;
  perform exigir_admin(v_liga);
  delete from caja_asistencias where partido = p_id;
  delete from caja_partidos_extra where id = p_id;
end $$;

-- Coste de un partido de la app desde la caja (sin pasar por la pantalla del partido)
create or replace function caja_coste_partido(p_partido uuid, p_coste numeric)
returns void language plpgsql security definer set search_path = public as $$
declare v_liga uuid;
begin
  select liga_id into v_liga from partidos where id = p_partido;
  if v_liga is null then
    select liga_id into v_liga from caja_partidos_extra where id = p_partido;
    if v_liga is null then raise exception 'Partido no válido'; end if;
    perform exigir_admin(v_liga);
    update caja_partidos_extra set coste = greatest(coalesce(p_coste, 0), 0) where id = p_partido;
    return;
  end if;
  perform exigir_admin(v_liga);
  update partidos set coste_total = greatest(coalesce(p_coste, 0), 0), coste_auto = false where id = p_partido;
end $$;

create or replace function caja_extra(p_liga uuid, p_mes date, p_concepto text, p_importe numeric, p_reparto text, p_id uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform exigir_admin(p_liga);
  if p_id is null then
    insert into caja_extras (liga_id, mes, concepto, importe, reparto, creado_por)
    values (p_liga, date_trunc('month', p_mes)::date, trim(p_concepto), p_importe, p_reparto, mi_miembro(p_liga))
    returning id into v_id;
  else
    update caja_extras set concepto = trim(p_concepto), importe = p_importe, reparto = p_reparto
     where id = p_id and liga_id = p_liga returning id into v_id;
  end if;
  return v_id;
end $$;

create or replace function caja_borrar_extra(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_liga uuid;
begin
  select liga_id into v_liga from caja_extras where id = p_id;
  if v_liga is null then return; end if;
  perform exigir_admin(v_liga);
  delete from caja_extras where id = p_id;
end $$;

-- Total del mes de un jugador a mano; null = volver al calculado
create or replace function caja_ajuste(p_liga uuid, p_mes date, p_miembro uuid, p_importe numeric, p_nota text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform exigir_admin(p_liga);
  if p_importe is null then
    delete from caja_ajustes where liga_id = p_liga and mes = date_trunc('month', p_mes)::date and miembro_id = p_miembro;
  else
    insert into caja_ajustes (liga_id, mes, miembro_id, importe, nota)
    values (p_liga, date_trunc('month', p_mes)::date, p_miembro, round(p_importe, 2), nullif(trim(p_nota), ''))
    on conflict (liga_id, mes, miembro_id) do update set importe = excluded.importe, nota = excluded.nota;
  end if;
end $$;

/** Pasa la hoja del mes a las cuentas: a cada uno, la diferencia con lo que ya tenía apuntado; lo que sobra, al bote. */
create or replace function caja_aplicar_mes(p_liga uuid, p_mes date)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_mes date; v_fin date; r jsonb; j jsonb; e record; n int := 0; v_yo uuid; v_txt text;
  v_pista numeric; v_bote_previo numeric; v_bote numeric; l ligas;
begin
  perform exigir_admin(p_liga);
  select * into l from ligas where id = p_liga;
  v_mes := date_trunc('month', p_mes)::date;
  v_fin := (v_mes + interval '1 month')::date;
  if v_mes > date_trunc('month', now() at time zone 'Europe/Madrid')::date then
    raise exception 'Ese mes aún no ha empezado';
  end if;
  v_yo := mi_miembro(p_liga);
  v_txt := 'Cuentas de ' || to_char(v_mes, 'MM/YYYY');

  -- Se quita el cuadre anterior de este mes y se calcula de nuevo
  delete from movimientos where liga_id = p_liga and mes_caja = v_mes;
  delete from bote_movimientos where liga_id = p_liga and mes_caja = v_mes;
  r := caja_mes(p_liga, v_mes);

  for j in select * from jsonb_array_elements(r -> 'jugadores') loop
    if abs((j ->> 'diferencia')::numeric) >= 0.01 then
      insert into movimientos (liga_id, miembro_id, tipo, importe, concepto, registrado_por, mes_caja)
      values (p_liga, (j ->> 'miembro_id')::uuid, 'ajuste', -((j ->> 'diferencia')::numeric), v_txt, v_yo, v_mes);
      n := n + 1;
    end if;
  end loop;

  -- Bote: cada recaudación especial con su nombre; y lo que sobre (o falte) de la pista
  for e in select * from caja_extras where liga_id = p_liga and mes = v_mes loop
    insert into bote_movimientos (liga_id, importe, origen, concepto, registrado_por, mes_caja)
    values (p_liga, e.importe, 'recaudacion', e.concepto || ' (' || to_char(v_mes, 'MM/YYYY') || ')', v_yo, v_mes);
  end loop;
  v_pista := (r ->> 'a_recaudar')::numeric - (r ->> 'multas')::numeric - (r ->> 'total_extras')::numeric;
  select coalesce(sum(importe), 0) into v_bote_previo from bote_movimientos
   where liga_id = p_liga and origen in ('sobrante', 'deficit', 'invitados')
     and partido_id in (select (x ->> 'id')::uuid from jsonb_array_elements(r -> 'partidos') x where not (x ->> 'extra')::boolean);
  v_bote := round(v_pista - (r ->> 'coste')::numeric - v_bote_previo, 2);
  if abs(v_bote) >= 0.01 then
    insert into bote_movimientos (liga_id, importe, origen, concepto, registrado_por, mes_caja)
    values (p_liga, v_bote, 'cuadre', v_txt, v_yo, v_mes);
  end if;

  -- Que nada de este mes se cobre otra vez por el camino de siempre
  update partidos set cargos_generados = true
   where id in (select (x ->> 'id')::uuid from jsonb_array_elements(r -> 'partidos') x where not (x ->> 'extra')::boolean)
     and not cargos_generados;
  update facturas set liquidada = true, liquidada_en = now()
   where liga_id = p_liga and not liquidada and periodo_desde >= v_mes and periodo_desde < v_fin;
  if l.modo_cobro = 'cuota_mensual' and coalesce(l.cuota_mensual, 0) > 0 then
    insert into cuotas_cobradas (liga_id, mes, importe, fijos)
    values (p_liga, v_mes, l.cuota_mensual, (select count(*) from miembros where liga_id = p_liga and rango = 'fijo' and estado = 'activo'))
    on conflict do nothing;
  end if;

  insert into caja_meses (liga_id, mes, aplicado_en, aplicado_por) values (p_liga, v_mes, now(), v_yo)
  on conflict (liga_id, mes) do update set aplicado_en = now(), aplicado_por = v_yo;

  return jsonb_build_object('jugadores', n, 'al_bote', v_bote + (r ->> 'total_extras')::numeric);
end $$;

revoke all on function caja_mes(uuid, date), caja_meses_lista(uuid), caja_config_mes(uuid, date, text, numeric, text),
  caja_asistencia(uuid, uuid, uuid, boolean), caja_partido_extra(uuid, date, numeric, text, uuid[], uuid),
  caja_borrar_partido_extra(uuid), caja_coste_partido(uuid, numeric), caja_extra(uuid, date, text, numeric, text, uuid),
  caja_borrar_extra(uuid), caja_ajuste(uuid, date, uuid, numeric, text), caja_aplicar_mes(uuid, date) from public, anon;
grant execute on function caja_mes(uuid, date), caja_meses_lista(uuid), caja_config_mes(uuid, date, text, numeric, text),
  caja_asistencia(uuid, uuid, uuid, boolean), caja_partido_extra(uuid, date, numeric, text, uuid[], uuid),
  caja_borrar_partido_extra(uuid), caja_coste_partido(uuid, numeric), caja_extra(uuid, date, text, numeric, text, uuid),
  caja_borrar_extra(uuid), caja_ajuste(uuid, date, uuid, numeric, text), caja_aplicar_mes(uuid, date) to authenticated;
