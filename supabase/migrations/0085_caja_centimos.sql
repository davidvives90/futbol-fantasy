-- 0085 · Caja: el reparto se redondea al céntimo una sola vez, sobre el total del mes de cada uno, y los céntimos
-- sueltos se dan de uno en uno (no todos al primero). Quien juega lo mismo paga lo mismo, como mucho 1 céntimo de diferencia.

create or replace function _caja_repartir(p_total numeric, p_pesos jsonb)
returns jsonb language sql immutable as $$
  with e as (
    select k, (v #>> '{}')::numeric w from jsonb_each(p_pesos) as x(k, v) where (v #>> '{}')::numeric > 0
  ), s as (select sum(w) sw from e),
  b as (select k, trunc(p_total * w / sw, 2) base, p_total * w / sw - trunc(p_total * w / sw, 2) resto from e, s),
  f as (select round((p_total - sum(base)) * 100)::int sobra from b),
  r as (select k, base, row_number() over (order by resto desc, md5(k || p_total::text)) rn from b)
  select coalesce(jsonb_object_agg(k, base + case when rn <= (select sobra from f) then 0.01 else 0 end), '{}') from r
$$;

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
        -- Se apunta la parte exacta; el redondeo al céntimo se hace al final, sobre el total del mes
        insert into _cm_c
        select x.miembro_id, 'pista',
               case when coalesce(l.redondeo, 0) > 0 then _redondear_cuota(v_resto / x.n, l.redondeo) else v_resto / x.n end
          from (select a.miembro_id, count(*) over () n
                  from _cm_a a where a.partido = pa.partido and v_pesos ? a.miembro_id::text) x;
      end if;
    end loop;
    -- Redondeo del mes: cada uno paga su parte exacta al céntimo; los céntimos sueltos, de uno en uno
    if coalesce(l.redondeo, 0) = 0 then
      v_pesos := (select coalesce(jsonb_object_agg(miembro_id::text, s), '{}')
                    from (select miembro_id, sum(importe) s from _cm_c where concepto = 'pista' group by miembro_id) x);
      v_resto := round((select coalesce(sum(importe), 0) from _cm_c where concepto = 'pista'), 2);
      delete from _cm_c where concepto = 'pista';
      insert into _cm_c select k::uuid, 'pista', (v #>> '{}')::numeric from jsonb_each(_caja_repartir(v_resto, v_pesos)) as x(k, v);
    end if;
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
