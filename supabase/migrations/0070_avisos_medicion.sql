-- 0070: preferencias de avisos por categoría (al momento · en el resumen diario · no) y medición anónima de uso.

-- ───────── Avisos: categoría de cada tipo
create or replace function categoria_aviso(p_tipo text) returns text
language sql immutable set search_path = '' as $$
  select case
    when p_tipo in ('recordatorio_convocatoria', 'admin_convocatoria', 'entras', 'cancelado', 'evento', 'equipos') then 'convocatoria'
    when p_tipo in ('post_partido', 'recordatorio_votar', 'puntos', 'disputas', 'votacion') then 'partido'
    when p_tipo in ('capitan', 'clausula', 'oferta', 'oferta_respuesta', 'subasta', 'recordatorio_alineacion',
                    'mercado', 'cesion', 'fantasy') then 'fantasy'
    when p_tipo = 'porra' then 'porra'
    when p_tipo in ('aviso_pago', 'pago', 'deudas') then 'pagos'
    when p_tipo = 'logro' then 'logros'
    else 'otros'
  end;
$$;

alter table notificaciones drop constraint if exists notificaciones_push_estado_check;
alter table notificaciones add constraint notificaciones_push_estado_check
  check (push_estado in ('pendiente', 'enviada', 'sin_dispositivo', 'error', 'no_push', 'resumen', 'resumida', 'silenciada'));

-- {categoria: 'push' | 'resumen' | 'no'}; lo que no esté, 'push'
alter table perfiles add column if not exists avisos_prefs jsonb not null default '{}'::jsonb;

-- Antes de guardar un aviso: si su categoría va al resumen o está silenciada, no se envía al momento
-- (sigue apareciendo en la campana de la app).
create or replace function antes_aviso_prefs() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_pref text;
begin
  if new.tipo in ('resumen_diario', 'prueba') then return new; end if;
  select avisos_prefs ->> categoria_aviso(new.tipo) into v_pref from perfiles where id = new.perfil_id;
  if v_pref = 'resumen' then new.push_estado := 'resumen';
  elsif v_pref = 'no' then new.push_estado := 'silenciada';
  end if;
  return new;
end $$;

revoke execute on function antes_aviso_prefs() from public, anon, authenticated;

drop trigger if exists t_aviso_prefs on notificaciones;
create trigger t_aviso_prefs before insert on notificaciones
  for each row execute function antes_aviso_prefs();

-- Resumen diario (20:00 en España): un solo aviso con lo acumulado
create or replace function enviar_resumen_diario() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in
    select perfil_id, count(*) as cuantos,
           string_agg(distinct titulo, ' · ') filter (where titulo is not null) as titulos,
           (array_agg(liga_id order by creado_en desc))[1] as liga
      from notificaciones
     where push_estado = 'resumen' and creado_en > now() - interval '36 hours'
     group by perfil_id
  loop
    insert into notificaciones (perfil_id, liga_id, tipo, titulo, cuerpo, ruta)
    values (r.perfil_id, r.liga, 'resumen_diario',
            case when r.cuantos = 1 then 'Tienes 1 novedad' else 'Tienes ' || r.cuantos || ' novedades' end,
            left(r.titulos, 180), '/avisos');
    update notificaciones set push_estado = 'resumida'
     where perfil_id = r.perfil_id and push_estado = 'resumen';
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function enviar_resumen_diario() from public, anon, authenticated;

-- 19:05 UTC = 20:05 en invierno y 21:05 en verano (hora peninsular). Solo donde exista pg_cron.
do $$ begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    begin perform cron.unschedule('ff_resumen_diario'); exception when others then null; end;
    perform cron.schedule('ff_resumen_diario', '5 19 * * *', 'select public.enviar_resumen_diario()');
  end if;
end $$;

-- ───────── Medición anónima: solo nombre del paso y día (sin usuario ni liga)
create table if not exists eventos_uso (
  dia date not null default (now() at time zone 'Europe/Madrid')::date,
  evento text not null,
  veces int not null default 0,
  primary key (dia, evento)
);
alter table eventos_uso enable row level security;
-- Nadie la lee directamente: solo la función de la cuenta máster

create or replace function registrar_evento(p_evento text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or p_evento !~ '^[a-z_]{3,40}$' then return; end if;
  insert into eventos_uso (evento, veces) values (p_evento, 1)
  on conflict (dia, evento) do update set veces = eventos_uso.veces + 1;
end $$;
revoke execute on function registrar_evento(text) from public, anon;
grant execute on function registrar_evento(text) to authenticated;

-- Embudo de los últimos N días (solo máster)
create or replace function embudo_uso(p_dias int default 30) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not es_master() then raise exception 'Solo para la cuenta máster'; end if;
  return coalesce((select jsonb_object_agg(evento, veces)
                     from (select evento, sum(veces)::int veces from eventos_uso
                            where dia > (now() at time zone 'Europe/Madrid')::date - p_dias
                            group by evento) x), '{}'::jsonb);
end $$;
revoke execute on function embudo_uso(int) from public, anon;
grant execute on function embudo_uso(int) to authenticated;

-- Borrar lo de más de un año
do $$ begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    begin perform cron.unschedule('ff_limpiar_eventos'); exception when others then null; end;
    perform cron.schedule('ff_limpiar_eventos', '23 4 * * 0', 'delete from public.eventos_uso where dia < current_date - 365');
  end if;
end $$;
