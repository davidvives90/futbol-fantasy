-- 0087 · Caja más clara y sin bote negativo por sorpresa.
-- · Nuevos repartos: reservas e invitados pagan su tarifa por partido y el resto se reparte entre los fijos,
--   a partes iguales (jueguen lo que jueguen) o según los partidos jugados. La liga puede fijar su reparto habitual.
-- · Si falta dinero para pagar la pista (por ejemplo, por importes puestos a mano), se reparte entre los fijos.
-- · El bote no puede quedar en negativo salvo que un admin lo confirme expresamente.
-- · Los partidos añadidos en la caja (y las correcciones de quién vino) cuentan en la asistencia.

alter table ligas add column if not exists reparto_caja text
  check (reparto_caja is null or reparto_caja in ('normal', 'iguales', 'partidos', 'fijos_iguales', 'fijos_partidos'));
alter table caja_meses drop constraint if exists caja_meses_reparto_check;
alter table caja_meses add constraint caja_meses_reparto_check
  check (reparto in ('normal', 'iguales', 'partidos', 'fijos_iguales', 'fijos_partidos'));
alter table caja_meses add column if not exists cubrir_faltante boolean not null default true;

/** Saldo del bote de la liga. */
create or replace function _bote_saldo(p_liga uuid) returns numeric language sql stable as $$
  select round(coalesce(sum(importe), 0), 2) from bote_movimientos where liga_id = p_liga
$$;

/** Error controlado si el bote queda en negativo y no se ha confirmado. La app lo reconoce y pregunta. */
create or replace function _bote_no_negativo(p_liga uuid, p_permitir boolean) returns void language plpgsql as $$
declare s numeric := _bote_saldo(p_liga);
begin
  if s < 0 and not coalesce(p_permitir, false) then
    raise exception 'BOTE_NEGATIVO:%', s using hint = 'El bote quedaría en negativo';
  end if;
end $$;

create or replace function caja_mes(p_liga uuid, p_mes date)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  l ligas; cfg caja_meses; v_mes date; v_fin date; v_modo text; v_reparto text;
  v_estimado numeric := 0; v_facturas numeric; v_coste numeric; v_tarifa numeric;
  v_inv numeric; v_resto numeric; pa record; e record; v_rep jsonb; v_pesos jsonb;
  v_jug jsonb; v_par jsonb; v_ext jsonb; v_miembros jsonb;
  v_hay_datos boolean; v_falta numeric; v_cubrir boolean; v_inv_n int := 0; v_inv_total numeric := 0;
  v_resto_fijos numeric; v_fijos_n int := 0;
begin
  if not es_miembro(p_liga) and not es_master() then raise exception 'No eres de esta liga'; end if;
  select * into l from ligas where id = p_liga;
  v_mes := date_trunc('month', p_mes)::date;
  v_fin := (v_mes + interval '1 month')::date;
  select * into cfg from caja_meses where liga_id = p_liga and mes = v_mes;
  v_modo := coalesce(l.modo_cobro, 'por_partido');
  -- «Como siempre» = el reparto habitual de la liga (si lo tiene); si no, las reglas de cobro de Ajustes
  v_reparto := case when cfg.reparto is null or cfg.reparto = 'normal' then coalesce(l.reparto_caja, 'normal') else cfg.reparto end;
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

  if v_reparto in ('fijos_iguales', 'fijos_partidos') then
    -- Reservas e invitados pagan la tarifa por partido; el resto, entre los fijos
    insert into _cm_c select miembro_id, 'pista', v_tarifa from _cm_a where not fijo and v_tarifa > 0;
    v_inv_n := (select count(*) from _cm_a where not fijo and v_tarifa > 0);
    v_inv_total := v_inv_n * v_tarifa;
    v_resto_fijos := greatest(v_coste - v_inv_total, 0);
    if v_reparto = 'fijos_iguales' then
      -- Todos los fijos de la liga, jueguen lo que jueguen
      v_pesos := (select coalesce(jsonb_object_agg(id::text, 1), '{}') from miembros
                   where liga_id = p_liga and rango = 'fijo' and estado in ('activo', 'pendiente_registro'));
    else
      v_pesos := (select coalesce(jsonb_object_agg(miembro_id::text, n), '{}')
                    from (select miembro_id, count(*) n from _cm_a where fijo group by miembro_id) x);
    end if;
    v_fijos_n := (select count(*) from jsonb_object_keys(v_pesos));
    insert into _cm_c select k::uuid, 'pista', (v #>> '{}')::numeric from jsonb_each(_caja_repartir(v_resto_fijos, v_pesos)) as x(k, v);
  elsif v_reparto in ('iguales', 'partidos') then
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
    v_inv_n := (select count(*) from _cm_a where not fijo and v_tarifa > 0);
    v_inv_total := v_inv;
    v_resto_fijos := greatest(v_coste - v_inv, 0);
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
  -- Si falta dinero para pagar la pista (por importes a mano, por ejemplo), se reparte entre los fijos
  -- que no tienen importe a mano. Así el bote no queda en negativo sin que nadie lo decida.
  v_cubrir := coalesce(cfg.cubrir_faltante, true);
  select v_coste - coalesce(sum(case when aj.importe is not null
                                     then aj.importe - coalesce(ex.s, 0) - coalesce(mu.s, 0)
                                     else coalesce(pi.s, 0) end), 0)
    into v_falta
    from (select distinct miembro_id from _cm_c
          union select miembro_id from caja_ajustes where liga_id = p_liga and mes = v_mes) t
    left join caja_ajustes aj on aj.liga_id = p_liga and aj.mes = v_mes and aj.miembro_id = t.miembro_id
    left join (select miembro_id, sum(importe) s from _cm_c where concepto = 'pista' group by miembro_id) pi on pi.miembro_id = t.miembro_id
    left join (select miembro_id, sum(importe) s from _cm_c where concepto = 'extra' group by miembro_id) ex on ex.miembro_id = t.miembro_id
    left join (select miembro_id, sum(importe) s from _cm_c where concepto = 'multa' group by miembro_id) mu on mu.miembro_id = t.miembro_id;
  v_falta := round(coalesce(v_falta, 0), 2);
  if v_cubrir and v_falta >= 0.01 and exists (select 1 from _cm_p) then
    v_pesos := (select coalesce(jsonb_object_agg(m.id::text,
                   case when v_reparto in ('partidos', 'fijos_partidos') or (v_reparto = 'normal' and v_modo in ('factura_mensual', 'por_partido', 'invitados_resto'))
                        then greatest((select count(*) from _cm_a a where a.miembro_id = m.id), 1) else 1 end), '{}')
                  from miembros m
                 where m.liga_id = p_liga and m.rango = 'fijo' and m.estado in ('activo', 'pendiente_registro')
                   and not exists (select 1 from caja_ajustes aj where aj.liga_id = p_liga and aj.mes = v_mes and aj.miembro_id = m.id)
                   and (v_reparto = 'fijos_iguales' or exists (select 1 from _cm_a a where a.miembro_id = m.id)));
    if v_pesos <> '{}' then
      insert into _cm_c select k::uuid, 'reajuste', (v #>> '{}')::numeric from jsonb_each(_caja_repartir(v_falta, v_pesos)) as x(k, v);
    else
      v_falta := 0;
    end if;
  else
    v_falta := 0;
  end if;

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
           (select coalesce(sum(importe), 0) from _cm_c c where c.miembro_id = m.id and c.concepto = 'reajuste') reajuste,
           aj.importe manual, aj.nota nota_manual,
           coalesce((select importe from _cm_y y where y.miembro_id = m.id), 0) ya
      from miembros m
      left join perfiles pe on pe.id = m.perfil_id
      left join caja_ajustes aj on aj.liga_id = p_liga and aj.mes = v_mes and aj.miembro_id = m.id
     where m.liga_id = p_liga
  ), j2 as (
    select j.*, round(pista + reajuste + extras + multas, 2) calculado,
           round(coalesce(manual, pista + reajuste + extras + multas), 2) total
      from j
     where partidos > 0 or pista + reajuste + extras + multas <> 0 or manual is not null or ya <> 0
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'miembro_id', miembro_id, 'nombre', nombre, 'fijo', fijo, 'partidos', partidos,
           'pista', round(pista, 2), 'reajuste', round(reajuste, 2), 'extras', round(extras, 2), 'multas', round(multas, 2),
           'invitado_en', (select count(*) from _cm_a a where a.miembro_id = j2.miembro_id and not a.fijo),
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
    'es_admin', es_admin(p_liga),
    'reparto_liga', coalesce(l.reparto_caja, 'normal'),
    'cubrir_faltante', v_cubrir,
    'faltante_repartido', v_falta,
    'explicacion', jsonb_build_object(
      'tarifa', v_tarifa, 'invitados_partidos', v_inv_n, 'invitados_total', round(v_inv_total, 2),
      'resto', round(coalesce(v_resto_fijos, 0), 2), 'fijos', v_fijos_n));
end $$;

drop function if exists caja_config_mes(uuid, date, text, numeric, text);
create or replace function caja_config_mes(p_liga uuid, p_mes date, p_reparto text, p_coste_real numeric,
                                           p_nota text default null, p_cubrir_faltante boolean default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform exigir_admin(p_liga);
  insert into caja_meses (liga_id, mes, reparto, coste_real, nota, cubrir_faltante)
  values (p_liga, date_trunc('month', p_mes)::date, coalesce(p_reparto, 'normal'), p_coste_real, nullif(trim(p_nota), ''),
          coalesce(p_cubrir_faltante, true))
  on conflict (liga_id, mes) do update
    set reparto = excluded.reparto, coste_real = excluded.coste_real, nota = excluded.nota,
        cubrir_faltante = coalesce(p_cubrir_faltante, caja_meses.cubrir_faltante);
end $$;

/** Reparto habitual de la liga (el que se usa en los meses marcados «Como siempre»). */
create or replace function caja_reparto_liga(p_liga uuid, p_reparto text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform exigir_admin(p_liga);
  update ligas set reparto_caja = nullif(p_reparto, 'normal') where id = p_liga;
end $$;

drop function if exists caja_aplicar_mes(uuid, date);
create or replace function caja_aplicar_mes(p_liga uuid, p_mes date, p_permitir_negativo boolean default false)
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

  perform _bote_no_negativo(p_liga, p_permitir_negativo);
  return jsonb_build_object('jugadores', n, 'al_bote', v_bote + (r ->> 'total_extras')::numeric);
end $$;

drop function if exists bote_aportar(uuid, numeric, text);
create or replace function bote_aportar(p_liga uuid, p_importe numeric, p_concepto text, p_permitir_negativo boolean default false)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform exigir_admin(p_liga);
  if p_importe is null or p_importe = 0 then raise exception 'Escribe un importe'; end if;
  insert into bote_movimientos (liga_id, importe, origen, concepto, registrado_por)
  values (p_liga, round(p_importe, 2), case when p_importe > 0 then 'manual' else 'gasto' end,
          coalesce(nullif(trim(p_concepto), ''), case when p_importe > 0 then 'Aportación' else 'Gasto' end),
          mi_miembro(p_liga));
  if p_importe < 0 then perform _bote_no_negativo(p_liga, p_permitir_negativo); end if;
end $$;

drop function if exists bote_conseguir(uuid, numeric);
create or replace function bote_conseguir(p_objetivo uuid, p_gastado numeric default null, p_permitir_negativo boolean default false)
returns void language plpgsql security definer set search_path to 'public' as $$
declare o bote_objetivos; v numeric;
begin
  select * into o from bote_objetivos where id = p_objetivo for update;
  if not found then raise exception 'Objetivo no encontrado'; end if;
  perform exigir_admin(o.liga_id);
  if o.estado = 'conseguido' then raise exception 'Ya está marcado como comprado'; end if;
  v := round(coalesce(p_gastado, o.meta), 2);
  if v <= 0 then raise exception 'Escribe lo que costó'; end if;
  insert into bote_movimientos (liga_id, importe, origen, objetivo_id, concepto, registrado_por)
  values (o.liga_id, -v, 'gasto', o.id, o.nombre, mi_miembro(o.liga_id));
  update bote_objetivos set estado = 'conseguido', conseguido_en = now(), gastado = v where id = p_objetivo;
  perform _bote_no_negativo(o.liga_id, p_permitir_negativo);
end $$;

revoke all on function caja_config_mes(uuid, date, text, numeric, text, boolean), caja_reparto_liga(uuid, text),
  caja_aplicar_mes(uuid, date, boolean), bote_aportar(uuid, numeric, text, boolean), bote_conseguir(uuid, numeric, boolean),
  _bote_saldo(uuid), _bote_no_negativo(uuid, boolean) from public, anon;
grant execute on function caja_config_mes(uuid, date, text, numeric, text, boolean), caja_reparto_liga(uuid, text),
  caja_aplicar_mes(uuid, date, boolean), bote_aportar(uuid, numeric, text, boolean), bote_conseguir(uuid, numeric, boolean)
  to authenticated;

create or replace function historial_asistencia(p_liga uuid, p_partidos int default 12) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not es_miembro(p_liga) then raise exception 'No perteneces a esta liga'; end if;
  return (
    with todos as (
      select id, fecha_hora, false extra from partidos
       where liga_id = p_liga and estado in ('jugado', 'post_partido', 'en_revision', 'cerrado')
      -- 0087: los partidos añadidos a mano en la caja también cuentan
      union all
      select id, (fecha + time '20:00') at time zone 'Europe/Madrid', true from caja_partidos_extra where liga_id = p_liga),
    -- Quién vino: la convocatoria, con las correcciones hechas en la caja
    vino as (
      select c.partido_id, c.miembro_id from convocatorias c join todos t on t.id = c.partido_id and not t.extra
       where c.estado = 'confirmado'
         and not exists (select 1 from caja_asistencias a where a.partido = c.partido_id and a.miembro_id = c.miembro_id and not a.presente)
      union
      select a.partido, a.miembro_id from caja_asistencias a join todos t on t.id = a.partido where a.presente),
    pa as (select * from todos order by fecha_hora desc limit greatest(1, least(coalesce(p_partidos, 12), 1000))),
    -- Todos: con la app, jugadores de liga (pre-creados, sin app) y antiguos que llegaron a jugar
    mi as (select m.id, m.unido_en, m.estado, m.perfil_id is not null real from miembros m
            where m.liga_id = p_liga
              and (m.estado in ('activo', 'pendiente_registro')
                   or exists (select 1 from vino v where v.miembro_id = m.id))),
    celdas as (
      select mi.id miembro_id, t.id partido_id, t.fecha_hora, t.id in (select id from pa) en_periodo,
             case when v.miembro_id is not null then 'J'
                  when esta_de_baja(mi.id, t.fecha_hora) then 'B'
                  when t.fecha_hora < mi.unido_en - interval '1 day' then null
                  when c.estado = 'baja' then 'D'
                  else 'N' end as e
        from mi cross join todos t
        left join convocatorias c on c.partido_id = t.id and c.miembro_id = mi.id
        left join vino v on v.partido_id = t.id and v.miembro_id = mi.id),
    agg as (
      select miembro_id,
             jsonb_agg(e order by fecha_hora desc) filter (where en_periodo) estados,
             count(*) filter (where en_periodo and e = 'J') j,
             count(*) filter (where en_periodo and e in ('J', 'D', 'N')) cuentan,
             count(*) filter (where e = 'J') tj,
             count(*) filter (where e in ('J', 'D', 'N')) tcuentan,
             max(fecha_hora) filter (where e = 'J') ultimo
        from celdas group by miembro_id),
    racha as (   -- partidos seguidos jugando, del más reciente hacia atrás (las bajas no cortan la racha)
      select miembro_id, count(*) n from (
        select miembro_id, e, sum(case when e in ('D', 'N') then 1 else 0 end)
                 over (partition by miembro_id order by fecha_hora desc) cortes
          from celdas where e is not null) z
       where cortes = 0 and e = 'J' group by miembro_id)
    select jsonb_build_object(
      'total_partidos', (select count(*) from todos),
      'partidos', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'fecha', fecha_hora) order by fecha_hora desc) from pa), '[]'),
      'miembros', coalesce((select jsonb_agg(jsonb_build_object(
          'miembro_id', a.miembro_id,
          'real', (select real from mi where mi.id = a.miembro_id),
          'estado', (select estado from mi where mi.id = a.miembro_id),
          'estados', coalesce(a.estados, '[]'),
          'jugados', a.j,
          'pct', case when a.cuentan > 0 then round(100.0 * a.j / a.cuentan) end,
          'total_jugados', a.tj,
          'total_pct', case when a.tcuentan > 0 then round(100.0 * a.tj / a.tcuentan) end,
          'importados', coalesce((select sum(h.partidos) from historial_importado h where h.miembro_id = a.miembro_id), 0),
          'ultimo', a.ultimo,
          'racha', coalesce(r.n, 0),
          'baja', (select jsonb_build_object('id', x.id, 'desde', x.desde, 'hasta', x.hasta, 'motivo', x.motivo, 'nota', x.nota)
                     from ausencias x where x.miembro_id = a.miembro_id
                      and coalesce(x.hasta, 'infinity'::date) >= (now() at time zone 'Europe/Madrid')::date
                    order by x.desde limit 1))
          order by a.tj desc, a.j desc)
        from agg a left join racha r on r.miembro_id = a.miembro_id), '[]'))
  );
end $$;

