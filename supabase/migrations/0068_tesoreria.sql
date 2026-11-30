-- 0068: Tesorería. Reglas de reparto del campo, redondeo, cuota mensual de fijos, multas
-- y Bote del equipo con objetivos (balón, petos, cena…). Cada partido guarda su desglose.
--
-- Modos de cobro (ligas.modo_cobro):
--   por_partido      Reparto igual: el coste del campo entre todos los que juegan.
--   invitados_resto  Reservas e invitados pagan su tarifa; el resto se reparte entre los fijos.
--   tarifa_plana     Todos pagan lo mismo; lo que sobra va al bote (lo que falta lo pone el bote).
--   cuota_mensual    Los fijos pagan una cuota al mes; lo que pagan reservas e invitados va al bote.
--   factura_mensual  (ya existía) Invitados pagan su tarifa; la factura del mes se reparte entre fijos.
-- Redondeo (ligas.redondeo): 0 = exacto a céntimos; 0,50 o 1 = al alza, y la diferencia va al bote.

alter table ligas drop constraint if exists ligas_modo_cobro_check;
alter table ligas add constraint ligas_modo_cobro_check
  check (modo_cobro in ('por_partido', 'invitados_resto', 'tarifa_plana', 'cuota_mensual', 'factura_mensual'));

alter table ligas
  add column if not exists tarifa_plana numeric(8,2),
  add column if not exists cuota_mensual numeric(8,2),
  add column if not exists redondeo numeric(4,2) not null default 0,
  add column if not exists multa_baja_tarde numeric(6,2) not null default 0;

alter table ligas drop constraint if exists ligas_redondeo_check;
alter table ligas add constraint ligas_redondeo_check check (redondeo in (0, 0.5, 1));
alter table ligas drop constraint if exists ligas_multa_check;
alter table ligas add constraint ligas_multa_check check (multa_baja_tarde between 0 and 20);

alter table partidos add column if not exists desglose_cobro jsonb;

-- ───────── Bote del equipo
create table if not exists bote_objetivos (
  id uuid primary key default gen_random_uuid(),
  liga_id uuid not null references ligas(id) on delete cascade,
  nombre text not null check (length(trim(nombre)) between 1 and 60),
  meta numeric(8,2) not null check (meta > 0 and meta <= 100000),
  estado text not null default 'activo' check (estado in ('activo', 'conseguido')),
  creado_en timestamptz not null default now(),
  conseguido_en timestamptz,
  gastado numeric(8,2)
);
create index if not exists bote_objetivos_liga on bote_objetivos (liga_id, estado, creado_en);

create table if not exists bote_movimientos (
  id uuid primary key default gen_random_uuid(),
  liga_id uuid not null references ligas(id) on delete cascade,
  importe numeric(8,2) not null check (importe <> 0),
  origen text not null check (origen in ('sobrante', 'invitados', 'multa', 'manual', 'gasto', 'deficit', 'factura')),
  partido_id uuid references partidos(id) on delete set null,
  objetivo_id uuid references bote_objetivos(id) on delete set null,
  concepto text not null,
  registrado_por uuid references miembros(id) on delete set null,
  fecha timestamptz not null default now()
);
create index if not exists bote_mov_liga on bote_movimientos (liga_id, fecha desc);
-- Un partido solo aporta una vez por cada origen (por si se reintenta la liquidación)
create unique index if not exists bote_mov_partido_origen on bote_movimientos (partido_id, origen) where partido_id is not null and origen <> 'multa';

create table if not exists cuotas_cobradas (
  liga_id uuid not null references ligas(id) on delete cascade,
  mes date not null,
  importe numeric(8,2) not null,
  fijos int not null,
  cobrada_en timestamptz not null default now(),
  primary key (liga_id, mes)
);

alter table bote_objetivos enable row level security;
alter table bote_movimientos enable row level security;
alter table cuotas_cobradas enable row level security;

drop policy if exists bote_obj_ver on bote_objetivos;
create policy bote_obj_ver on bote_objetivos for select to authenticated using (es_miembro(liga_id));
drop policy if exists bote_mov_ver on bote_movimientos;
create policy bote_mov_ver on bote_movimientos for select to authenticated using (es_miembro(liga_id));
drop policy if exists cuotas_ver on cuotas_cobradas;
create policy cuotas_ver on cuotas_cobradas for select to authenticated using (es_miembro(liga_id));
-- Escritura solo por funciones (security definer)

-- Redondeo al alza a múltiplos de r (r = 0: céntimos)
create or replace function _redondear_cuota(x numeric, r numeric)
returns numeric language sql immutable set search_path = '' as $$
  select case when coalesce(r, 0) <= 0 then round(x, 2) else ceil(round(x, 4) / r) * r end;
$$;

-- ───────── Motor de liquidación del partido
create or replace function public.generar_cargos(p_partido uuid)
returns integer
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  p partidos; l ligas;
  v_coste numeric(10,2); v_modo text; v_fecha text; v_quien uuid;
  n_todos int; n_fijos int; n_inv int;
  v_tarifa_inv numeric(8,2); v_recaudado_inv numeric(10,2) := 0;
  v_resto numeric(10,2); v_exacta numeric(10,4); v_cuota numeric(8,2);
  v_cobrado numeric(10,2) := 0; v_al_bote numeric(10,2) := 0; v_sobra_cent numeric(10,2) := 0;
  v_cargos int := 0;
begin
  select * into p from partidos where id = p_partido for update;
  if auth.uid() is not null then perform exigir_admin(p.liga_id); end if;
  if p.cargos_generados then return 0; end if;
  select * into l from ligas where id = p.liga_id;
  v_modo := coalesce(l.modo_cobro, 'por_partido');
  v_fecha := to_char(p.fecha_hora at time zone 'Europe/Madrid', 'DD/MM');
  v_quien := mi_miembro(p.liga_id);

  update convocatorias c set rango = m.rango
    from miembros m
   where c.partido_id = p_partido and c.estado = 'confirmado' and m.id = c.miembro_id
     and c.rango is distinct from m.rango;

  create temp table if not exists tmp_cobro (miembro_id uuid primary key, fijo boolean, orden timestamptz) on commit drop;
  delete from tmp_cobro where true;
  insert into tmp_cobro
  select c.miembro_id, coalesce(c.rango, m.rango) = 'fijo', c.inscrito_en
    from convocatorias c join miembros m on m.id = c.miembro_id
   where c.partido_id = p_partido and c.estado = 'confirmado';
  select count(*), count(*) filter (where fijo), count(*) filter (where not fijo)
    into n_todos, n_fijos, n_inv from tmp_cobro;

  select coalesce(sum(importe), 0) into v_coste from facturas where partido_id = p_partido;
  if v_coste = 0 then v_coste := coalesce(p.coste_total, 0); end if;
  v_tarifa_inv := l.precio_invitado;

  -- Cargo de reservas e invitados a su tarifa (modos que la usan)
  if v_modo in ('invitados_resto', 'cuota_mensual', 'factura_mensual') and coalesce(v_tarifa_inv, 0) > 0 and n_inv > 0 then
    insert into movimientos (liga_id, miembro_id, partido_id, tipo, importe, concepto, registrado_por)
    select p.liga_id, t.miembro_id, p.id, 'cargo', -v_tarifa_inv, 'Partido ' || v_fecha || ' (tarifa invitado)', v_quien
      from tmp_cobro t where not t.fijo;
    v_recaudado_inv := v_tarifa_inv * n_inv;
    v_cargos := v_cargos + n_inv;
  end if;

  if v_modo = 'factura_mensual' then
    -- Los fijos pagan con la factura del mes (liquidar_factura)
    v_cobrado := v_recaudado_inv;

  elsif v_modo = 'cuota_mensual' then
    -- Los fijos ya pagan su cuota; lo de los invitados va íntegro al bote
    v_cobrado := v_recaudado_inv;
    if v_recaudado_inv > 0 then
      insert into bote_movimientos (liga_id, importe, origen, partido_id, concepto, registrado_por)
      values (p.liga_id, v_recaudado_inv, 'invitados', p.id, 'Invitados del partido ' || v_fecha, v_quien)
      on conflict do nothing;
      v_al_bote := v_recaudado_inv;
    end if;

  elsif n_todos > 0 then
    if v_modo = 'tarifa_plana' and coalesce(l.tarifa_plana, 0) > 0 then
      v_exacta := l.tarifa_plana; v_cuota := l.tarifa_plana;
      insert into movimientos (liga_id, miembro_id, partido_id, tipo, importe, concepto, registrado_por)
      select p.liga_id, t.miembro_id, p.id, 'cargo', -v_cuota, 'Partido ' || v_fecha, v_quien from tmp_cobro t;
      v_cargos := v_cargos + n_todos;
      v_cobrado := v_cuota * n_todos;
      v_resto := v_coste;
    elsif v_coste > 0 then
      -- Reparto: entre fijos (invitados_resto con fijos) o entre todos
      if v_modo = 'invitados_resto' and n_fijos > 0 and v_recaudado_inv > 0 then
        v_resto := greatest(v_coste - v_recaudado_inv, 0);
        delete from tmp_cobro where not fijo;
      else
        -- Reparto igual (o invitados_resto sin tarifa / sin fijos): todos entre todos
        if v_recaudado_inv > 0 then
          -- Ya se cargó tarifa a invitados pero no hay fijos: lo que falte se reparte entre ellos también
          v_resto := greatest(v_coste - v_recaudado_inv, 0);
        else
          v_resto := v_coste;
        end if;
      end if;
      select count(*) into n_todos from tmp_cobro;
      if n_todos > 0 and v_resto > 0 then
        v_exacta := v_resto / n_todos;
        if l.redondeo > 0 then
          v_cuota := _redondear_cuota(v_exacta, l.redondeo);
          insert into movimientos (liga_id, miembro_id, partido_id, tipo, importe, concepto, registrado_por)
          select p.liga_id, t.miembro_id, p.id, 'cargo', -v_cuota, 'Partido ' || v_fecha, v_quien from tmp_cobro t;
        else
          -- Exacto: los céntimos que no cuadran los paga el primero apuntado
          v_cuota := trunc(v_exacta, 2);
          v_sobra_cent := v_resto - v_cuota * n_todos;
          insert into movimientos (liga_id, miembro_id, partido_id, tipo, importe, concepto, registrado_por)
          select p.liga_id, t.miembro_id, p.id, 'cargo',
                 -(v_cuota + case when row_number() over (order by t.orden) = 1 then v_sobra_cent else 0 end),
                 'Partido ' || v_fecha, v_quien
            from tmp_cobro t;
        end if;
        v_cargos := v_cargos + n_todos;
        v_cobrado := v_recaudado_inv + v_cuota * n_todos + v_sobra_cent;
      else
        v_cobrado := v_recaudado_inv;
      end if;
    end if;

    -- Diferencia con el coste del campo → bote (sobra) o del bote (falta, solo tarifa plana)
    if v_coste > 0 or v_modo = 'tarifa_plana' then
      v_al_bote := v_cobrado - v_coste;
      if v_al_bote > 0 then
        insert into bote_movimientos (liga_id, importe, origen, partido_id, concepto, registrado_por)
        values (p.liga_id, v_al_bote, 'sobrante', p.id, 'Sobrante del partido ' || v_fecha, v_quien)
        on conflict do nothing;
      elsif v_al_bote < 0 and v_modo = 'tarifa_plana' then
        insert into bote_movimientos (liga_id, importe, origen, partido_id, concepto, registrado_por)
        values (p.liga_id, v_al_bote, 'deficit', p.id, 'Faltó para pagar el campo del ' || v_fecha, v_quien)
        on conflict do nothing;
      else
        v_al_bote := 0;
      end if;
    end if;
  end if;

  update partidos set cargos_generados = true,
    desglose_cobro = jsonb_build_object(
      'modo', v_modo, 'coste', v_coste, 'jugadores', n_fijos + n_inv, 'fijos', n_fijos, 'invitados', n_inv,
      'tarifa_invitado', v_tarifa_inv, 'recaudado_invitados', v_recaudado_inv,
      'resto', v_resto, 'cuota_exacta', round(v_exacta, 2), 'cuota', v_cuota,
      'redondeo', l.redondeo, 'tarifa_plana', l.tarifa_plana,
      'cobrado', v_cobrado, 'al_bote', v_al_bote)
   where id = p_partido;
  return v_cargos;
end $function$;

-- Factura mensual: si reservas e invitados pagaron más que la factura, el sobrante va al bote
create or replace function public.liquidar_factura(p_factura uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare f facturas; r jsonb; v_sobra numeric;
begin
  select * into f from facturas where id = p_factura for update;
  if not found then raise exception 'Factura no encontrada'; end if;
  perform exigir_admin(f.liga_id);
  if f.liquidada then raise exception 'Esta factura ya está liquidada'; end if;
  r := calculo_factura(p_factura);

  insert into movimientos (liga_id, miembro_id, partido_id, factura_id, tipo, importe, concepto, registrado_por)
  select f.liga_id, (c ->> 'miembro_id')::uuid, null, f.id, 'cargo', -((c ->> 'importe')::numeric),
         'Factura ' || to_char(f.periodo_desde, 'DD/MM') || '–' || to_char(f.periodo_hasta, 'DD/MM/YYYY')
           || ' (' || (c ->> 'partidos') || ' partidos)',
         mi_miembro(f.liga_id)
    from jsonb_array_elements(r -> 'cargos') c
   where (c ->> 'importe')::numeric > 0;

  v_sobra := coalesce((r ->> 'pagado_invitados')::numeric, 0) - f.importe;
  if v_sobra > 0 then
    insert into bote_movimientos (liga_id, importe, origen, concepto, registrado_por)
    values (f.liga_id, v_sobra, 'factura',
            'Sobrante de la factura ' || to_char(f.periodo_desde, 'DD/MM') || '–' || to_char(f.periodo_hasta, 'DD/MM'),
            mi_miembro(f.liga_id));
  end if;

  update facturas set liquidada = true, liquidada_en = now() where id = p_factura;
  return r || jsonb_build_object('liquidada', true, 'al_bote', greatest(v_sobra, 0));
end $function$;

-- ───────── Cuota mensual de los fijos
create or replace function public.cobrar_cuota_mensual(p_liga uuid, p_mes date default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare l ligas; v_mes date; n int;
begin
  perform exigir_admin(p_liga);
  select * into l from ligas where id = p_liga;
  if l.modo_cobro <> 'cuota_mensual' then raise exception 'La liga no cobra por cuota mensual'; end if;
  if coalesce(l.cuota_mensual, 0) <= 0 then raise exception 'Pon primero el importe de la cuota mensual'; end if;
  v_mes := date_trunc('month', coalesce(p_mes, (now() at time zone 'Europe/Madrid')::date))::date;
  if exists (select 1 from cuotas_cobradas where liga_id = p_liga and mes = v_mes) then
    raise exception 'La cuota de % ya está cobrada', to_char(v_mes, 'MM/YYYY');
  end if;
  insert into movimientos (liga_id, miembro_id, tipo, importe, concepto, registrado_por)
  select p_liga, m.id, 'cargo', -l.cuota_mensual, 'Cuota ' || to_char(v_mes, 'MM/YYYY'), mi_miembro(p_liga)
    from miembros m
   where m.liga_id = p_liga and m.rango = 'fijo' and m.estado in ('activo', 'pendiente_registro');
  get diagnostics n = row_count;
  insert into cuotas_cobradas (liga_id, mes, importe, fijos) values (p_liga, v_mes, l.cuota_mensual, n);
  perform notificar(
    (select coalesce(array_agg(perfil_id), '{}') from miembros
      where liga_id = p_liga and rango = 'fijo' and estado = 'activo' and perfil_id is not null),
    p_liga, 'pago', 'Cuota del mes',
    'Se ha apuntado la cuota de ' || to_char(v_mes, 'MM/YYYY') || ': ' || replace(to_char(l.cuota_mensual, 'FM999990.00'), '.', ',') || ' €',
    '/caja');
  return jsonb_build_object('mes', v_mes, 'fijos', n, 'importe', l.cuota_mensual);
end $function$;

-- ───────── Bote: objetivos, aportaciones y gastos (solo admin)
create or replace function public.bote_crear_objetivo(p_liga uuid, p_nombre text, p_meta numeric)
returns uuid language plpgsql security definer set search_path to 'public' as $$
declare v uuid;
begin
  perform exigir_admin(p_liga);
  insert into bote_objetivos (liga_id, nombre, meta) values (p_liga, trim(p_nombre), round(p_meta, 2)) returning id into v;
  return v;
end $$;

create or replace function public.bote_borrar_objetivo(p_objetivo uuid)
returns void language plpgsql security definer set search_path to 'public' as $$
declare o bote_objetivos;
begin
  select * into o from bote_objetivos where id = p_objetivo;
  if not found then return; end if;
  perform exigir_admin(o.liga_id);
  if o.estado = 'conseguido' then raise exception 'Ya está comprado: no se puede borrar'; end if;
  delete from bote_objetivos where id = p_objetivo;
end $$;

create or replace function public.bote_aportar(p_liga uuid, p_importe numeric, p_concepto text)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  perform exigir_admin(p_liga);
  if p_importe is null or p_importe = 0 then raise exception 'Escribe un importe'; end if;
  insert into bote_movimientos (liga_id, importe, origen, concepto, registrado_por)
  values (p_liga, round(p_importe, 2), case when p_importe > 0 then 'manual' else 'gasto' end,
          coalesce(nullif(trim(p_concepto), ''), case when p_importe > 0 then 'Aportación' else 'Gasto' end),
          mi_miembro(p_liga));
end $$;

-- Marcar un objetivo como comprado: descuenta lo gastado del bote
create or replace function public.bote_conseguir(p_objetivo uuid, p_gastado numeric default null)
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
end $$;

-- Resumen del bote para la pantalla: saldo, objetivos con su progreso (se llenan por orden) y últimos movimientos
create or replace function public.bote_resumen(p_liga uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v_saldo numeric; v_resto numeric; v_obj jsonb := '[]'; o record; v_llevamos numeric;
begin
  if not es_miembro(p_liga) then raise exception 'No perteneces a esta liga'; end if;
  select coalesce(sum(importe), 0) into v_saldo from bote_movimientos where liga_id = p_liga;
  v_resto := greatest(v_saldo, 0);
  for o in select * from bote_objetivos where liga_id = p_liga and estado = 'activo' order by creado_en loop
    v_llevamos := least(v_resto, o.meta);
    v_resto := v_resto - v_llevamos;
    v_obj := v_obj || jsonb_build_object('id', o.id, 'nombre', o.nombre, 'meta', o.meta, 'llevamos', v_llevamos,
                                         'pct', round(100 * v_llevamos / o.meta));
  end loop;
  return jsonb_build_object(
    'saldo', v_saldo,
    'objetivos', v_obj,
    'conseguidos', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'nombre', nombre, 'gastado', gastado,
                                                                 'fecha', conseguido_en) order by conseguido_en desc)
                               from (select * from bote_objetivos where liga_id = p_liga and estado = 'conseguido'
                                     order by conseguido_en desc limit 10) x), '[]'),
    'movimientos', coalesce((select jsonb_agg(jsonb_build_object('importe', importe, 'origen', origen, 'concepto', concepto,
                                                                 'fecha', fecha) order by fecha desc)
                               from (select * from bote_movimientos where liga_id = p_liga order by fecha desc limit 50) x), '[]'),
    'ingresos', jsonb_build_object(
      'sobrantes', coalesce((select sum(importe) from bote_movimientos where liga_id = p_liga and origen in ('sobrante', 'factura')), 0),
      'invitados', coalesce((select sum(importe) from bote_movimientos where liga_id = p_liga and origen = 'invitados'), 0),
      'multas', coalesce((select sum(importe) from bote_movimientos where liga_id = p_liga and origen = 'multa'), 0),
      'manual', coalesce((select sum(importe) from bote_movimientos where liga_id = p_liga and origen = 'manual'), 0))
  );
end $$;

-- ───────── Micro-multa: borrarse el mismo día del partido (si la liga la activa)
create or replace function public.tras_baja_multa()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare p partidos; l ligas; v_mio boolean;
begin
  if not (old.estado = 'confirmado' and new.estado = 'baja') then return new; end if;
  select * into p from partidos where id = new.partido_id;
  select * into l from ligas where id = p.liga_id;
  if coalesce(l.multa_baja_tarde, 0) <= 0 then return new; end if;
  if p.fecha_hora < now() then return new; end if; -- ya empezado o jugado
  if (p.fecha_hora at time zone 'Europe/Madrid')::date <> (now() at time zone 'Europe/Madrid')::date then return new; end if;
  -- Solo si se borra él mismo (no si lo quita el admin)
  select exists (select 1 from miembros where id = new.miembro_id and perfil_id = auth.uid()) into v_mio;
  if not v_mio then return new; end if;
  if exists (select 1 from movimientos where partido_id = p.id and miembro_id = new.miembro_id and concepto like 'Multa%') then
    return new;
  end if;
  insert into movimientos (liga_id, miembro_id, partido_id, tipo, importe, concepto, registrado_por)
  values (p.liga_id, new.miembro_id, p.id, 'cargo', -l.multa_baja_tarde, 'Multa: baja el mismo día', new.miembro_id);
  insert into bote_movimientos (liga_id, importe, origen, partido_id, concepto, registrado_por)
  values (p.liga_id, l.multa_baja_tarde, 'multa', p.id, 'Multa por baja el mismo día', new.miembro_id);
  return new;
end $$;

drop trigger if exists t_baja_multa on convocatorias;
create trigger t_baja_multa after update of estado on convocatorias
  for each row execute function tras_baja_multa();

revoke execute on function public.tras_baja_multa() from public, anon, authenticated;
grant execute on function public.cobrar_cuota_mensual(uuid, date) to authenticated;
grant execute on function public.bote_crear_objetivo(uuid, text, numeric) to authenticated;
grant execute on function public.bote_borrar_objetivo(uuid) to authenticated;
grant execute on function public.bote_aportar(uuid, numeric, text) to authenticated;
grant execute on function public.bote_conseguir(uuid, numeric) to authenticated;
grant execute on function public.bote_resumen(uuid) to authenticated;

-- Tiempo real: el bote se actualiza en todas las pantallas
do $$ begin
  begin alter publication supabase_realtime add table bote_movimientos; exception when others then null; end;
  begin alter publication supabase_realtime add table bote_objetivos; exception when others then null; end;
end $$;
