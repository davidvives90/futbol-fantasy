-- 0074: coste de la pista claro y con desglose por partido
--  · La liga apunta lo que cobra el campo: por partido o al mes, y el suplemento de luz.
--  · Cada partido puede llevar luz y un extra (con nota). Su coste estimado se calcula solo:
--      por partido → pista + luz + extra;   al mes → pista del mes / partidos del mes + luz + extra.
--    Mientras el admin no ponga un coste a mano (coste_auto), partidos.coste_total sigue a la estimación,
--    así la cuota por jugador sale sola y, al llegar la factura, se compara con lo estimado.
--  · costes_liga(): estimado frente a facturas reales por mes y previsión de los próximos meses.
-- Además: master_guardar_publicidad no guardaba (UPDATE sin WHERE bloqueado por la API).

alter table ligas
  add column if not exists pista_importe numeric(8,2) check (pista_importe is null or pista_importe >= 0),
  add column if not exists pista_periodo text not null default 'partido' check (pista_periodo in ('partido', 'mes')),
  add column if not exists luz_importe   numeric(6,2) check (luz_importe is null or luz_importe >= 0);

alter table partidos
  add column if not exists con_luz     boolean not null default false,
  add column if not exists coste_extra numeric(6,2) not null default 0 check (coste_extra >= 0),
  add column if not exists coste_nota  text check (char_length(coste_nota) <= 80),
  add column if not exists coste_auto  boolean not null default true;

-- Los partidos que ya tenían un coste puesto lo conservan
update partidos set coste_auto = false where coste_total > 0 and coste_auto;

-- Coste estimado de un partido según la liga
create or replace function coste_estimado_partido(p_partido uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select round(case when l.pista_importe is null then 0
                    when l.pista_periodo = 'mes' then
                      l.pista_importe / greatest(1, (select count(*) from partidos o
                         where o.liga_id = p.liga_id and o.estado <> 'cancelado'
                           and date_trunc('month', o.fecha_hora at time zone 'Europe/Madrid')
                             = date_trunc('month', p.fecha_hora at time zone 'Europe/Madrid')))
                    else l.pista_importe end
               + case when p.con_luz then coalesce(l.luz_importe, 0) else 0 end
               + p.coste_extra, 2)
    from partidos p join ligas l on l.id = p.liga_id
   where p.id = p_partido
$$;

-- Recalcula los partidos «automáticos» aún sin cobrar de una liga (opcionalmente de un mes)
create or replace function recalcular_costes(p_liga uuid, p_mes date default null) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  update partidos p set coste_total = coste_estimado_partido(p.id)
   where p.liga_id = p_liga and p.coste_auto and not p.cargos_generados and p.estado <> 'cancelado'
     and (p_mes is null or date_trunc('month', p.fecha_hora at time zone 'Europe/Madrid') = date_trunc('month', p_mes::timestamp))
     and p.coste_total is distinct from coste_estimado_partido(p.id);
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function recalcular_costes(uuid, date) from public, anon, authenticated;

-- Si el coste se pone a mano (al crear el partido o editándolo), deja de seguir a la estimación
create or replace function _trg_coste_manual() returns trigger
language plpgsql as $$
begin
  if pg_trigger_depth() > 1 then return new; end if;
  if tg_op = 'INSERT' then
    if new.coste_total > 0 then new.coste_auto := false; end if;
  elsif new.coste_total is distinct from old.coste_total and new.coste_auto = old.coste_auto then
    new.coste_auto := false;
  end if;
  return new;
end $$;
drop trigger if exists partidos_coste_manual on partidos;
create trigger partidos_coste_manual before insert or update of coste_total on partidos
  for each row execute function _trg_coste_manual();

-- Al crear, mover, cancelar o cambiar luz/extra de un partido; y al cambiar los precios de la liga
create or replace function _trg_costes_partido() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if pg_trigger_depth() > 1 then return null; end if;
  perform recalcular_costes(new.liga_id, (new.fecha_hora at time zone 'Europe/Madrid')::date);
  if tg_op = 'UPDATE' and date_trunc('month', old.fecha_hora) <> date_trunc('month', new.fecha_hora) then
    perform recalcular_costes(old.liga_id, (old.fecha_hora at time zone 'Europe/Madrid')::date);
  end if;
  return null;
end $$;
drop trigger if exists partidos_costes on partidos;
create trigger partidos_costes after insert or update of fecha_hora, estado, con_luz, coste_extra, coste_auto on partidos
  for each row execute function _trg_costes_partido();

create or replace function _trg_costes_liga() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform recalcular_costes(new.id);
  return null;
end $$;
drop trigger if exists ligas_costes on ligas;
create trigger ligas_costes after update of pista_importe, pista_periodo, luz_importe on ligas
  for each row execute function _trg_costes_liga();

-- El admin cambia la luz / el extra de un partido, o pone un coste a mano (p_coste) o lo devuelve a automático (p_auto)
create or replace function costes_partido(p_partido uuid, p_con_luz boolean, p_extra numeric default 0,
                                          p_nota text default null, p_coste numeric default null) returns numeric
language plpgsql security definer set search_path = public as $$
declare p partidos;
begin
  select * into p from partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_admin(p.liga_id);
  if p.cargos_generados then raise exception 'Este partido ya se ha cobrado: cambia el coste con una factura'; end if;
  if coalesce(p_extra, 0) < 0 or coalesce(p_coste, 0) < 0 then raise exception 'Importe no válido'; end if;
  update partidos set con_luz = coalesce(p_con_luz, false), coste_extra = coalesce(p_extra, 0),
         coste_nota = nullif(trim(coalesce(p_nota, '')), ''),
         coste_auto = p_coste is null,
         coste_total = coalesce(p_coste, coste_total)
   where id = p_partido;
  return (select coste_total from partidos where id = p_partido);
end $$;
revoke execute on function costes_partido(uuid, boolean, numeric, text, numeric) from public, anon;
grant execute on function costes_partido(uuid, boolean, numeric, text, numeric) to authenticated;

-- Histórico por mes: partidos, con luz, estimado, facturado de verdad y diferencia; media real por partido
-- y previsión de los meses con partidos programados (con la media real si la hay; si no, con lo estimado).
create or replace function costes_liga(p_liga uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_meses jsonb; v_media numeric; v_media_luz numeric;
begin
  if not exists (select 1 from miembros where liga_id = p_liga and perfil_id = auth.uid() and estado = 'activo')
     and not es_master() then
    raise exception 'No eres de esta liga';
  end if;
  with pa as (
    select date_trunc('month', fecha_hora at time zone 'Europe/Madrid')::date mes, id, con_luz, coste_total,
           estado in ('jugado', 'post_partido', 'en_revision', 'cerrado') jugado
      from partidos where liga_id = p_liga and estado <> 'cancelado'
  ), fa as (
    select coalesce(date_trunc('month', pp.fecha_hora at time zone 'Europe/Madrid')::date,
                    date_trunc('month', f.periodo_desde)::date, date_trunc('month', f.fecha)::date) mes,
           sum(coalesce(f.importe, 0)) real
      from facturas f left join partidos pp on pp.id = f.partido_id
     where f.liga_id = p_liga group by 1
  ), m as (
    select pa.mes, count(*) partidos, count(*) filter (where pa.jugado) jugados,
           count(*) filter (where pa.con_luz) con_luz, sum(pa.coste_total) estimado
      from pa group by pa.mes
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'mes', m.mes, 'partidos', m.partidos, 'jugados', m.jugados, 'con_luz', m.con_luz,
           'estimado', round(m.estimado, 2), 'real', fa.real,
           'diferencia', case when fa.real is null then null else round(fa.real - m.estimado, 2) end,
           'futuro', m.mes > date_trunc('month', now() at time zone 'Europe/Madrid')::date)
           order by m.mes desc), '[]')
    into v_meses
    from m left join fa on fa.mes = m.mes;

  -- Media real por partido jugado en los meses con factura
  select round(sum(fa.real) / nullif(sum(m.jugados), 0), 2) into v_media
    from (select date_trunc('month', fecha_hora at time zone 'Europe/Madrid')::date mes,
                 count(*) filter (where estado in ('jugado', 'post_partido', 'en_revision', 'cerrado')) jugados
            from partidos where liga_id = p_liga group by 1) m
    join (select coalesce(date_trunc('month', pp.fecha_hora at time zone 'Europe/Madrid')::date,
                          date_trunc('month', f.periodo_desde)::date, date_trunc('month', f.fecha)::date) mes,
                 sum(coalesce(f.importe, 0)) real
            from facturas f left join partidos pp on pp.id = f.partido_id where f.liga_id = p_liga group by 1) fa
      on fa.mes = m.mes;

  return jsonb_build_object(
    'meses', v_meses,
    'media_real_partido', v_media,
    'pista_importe', (select pista_importe from ligas where id = p_liga),
    'pista_periodo', (select pista_periodo from ligas where id = p_liga),
    'luz_importe', (select luz_importe from ligas where id = p_liga));
end $$;
revoke execute on function costes_liga(uuid) from public, anon;
grant execute on function costes_liga(uuid) to authenticated;

-- Publicidad: el UPDATE necesita WHERE (la API bloquea los que no lo llevan)
create or replace function master_guardar_publicidad(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_master() then raise exception 'Solo para la cuenta máster'; end if;
  if jsonb_typeof(p) <> 'object' then raise exception 'Configuración no válida'; end if;
  update config_app set publicidad = p, actualizado_en = now() where true;
end $$;

-- Calcular ya los partidos pendientes de las ligas que pongan precio (de momento ninguna lo tiene)
