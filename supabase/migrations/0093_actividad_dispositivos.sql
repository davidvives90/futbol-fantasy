-- 0093 · Actividad por plataforma (app o web) y dispositivos de cada cuenta. Por seguridad, cada cuenta puede
-- estar abierta como mucho en 1 móvil (app) y 1 navegador (web): al entrar en uno nuevo, el anterior se cierra.
create table if not exists actividad_plataforma (
  perfil_id  uuid not null references perfiles(id) on delete cascade,
  dia        date not null default (now() at time zone 'Europe/Madrid')::date,
  plataforma text not null check (plataforma in ('android', 'ios', 'web')),
  primary key (perfil_id, dia, plataforma)
);
alter table actividad_plataforma enable row level security;   -- solo las funciones del máster la leen

create table if not exists dispositivos_sesion (
  id          uuid primary key default gen_random_uuid(),
  perfil_id   uuid not null references perfiles(id) on delete cascade,
  dispositivo text not null,                                   -- identificador aleatorio guardado en el dispositivo
  plataforma  text not null check (plataforma in ('android', 'ios', 'web')),
  tipo        text not null check (tipo in ('movil', 'web')),
  nombre      text,
  creado_en   timestamptz not null default now(),
  ultima_vez  timestamptz not null default now(),
  activo      boolean not null default true,
  cerrado_en  timestamptz,
  unique (perfil_id, dispositivo)
);
alter table dispositivos_sesion enable row level security;
drop policy if exists dispositivos_mios on dispositivos_sesion;
create policy dispositivos_mios on dispositivos_sesion for select to authenticated using (perfil_id = auth.uid());

/** La app la llama al abrirse y al volver (como mucho cada 5 minutos). Devuelve 'ok' o 'cerrada' si esta sesión
 *  se ha cerrado porque la cuenta se abrió en otro móvil u otro navegador (la app cierra sesión). */
create or replace function registrar_actividad(p_dispositivo text, p_plataforma text, p_nombre text default null)
returns text language plpgsql security definer set search_path = public as $$
declare v_tipo text; d dispositivos_sesion;
begin
  if auth.uid() is null then return 'ok'; end if;
  if p_plataforma not in ('android', 'ios', 'web') or coalesce(length(p_dispositivo), 0) < 8 then
    raise exception 'Dispositivo no válido';
  end if;
  v_tipo := case when p_plataforma = 'web' then 'web' else 'movil' end;
  update perfiles set ultima_actividad = now()
   where id = auth.uid() and (ultima_actividad is null or ultima_actividad < now() - interval '5 minutes');
  insert into actividad_dias (perfil_id) values (auth.uid()) on conflict do nothing;
  insert into actividad_plataforma (perfil_id, plataforma) values (auth.uid(), p_plataforma) on conflict do nothing;

  select * into d from dispositivos_sesion where perfil_id = auth.uid() and dispositivo = p_dispositivo;
  if found and not d.activo then
    -- Esta sesión se cerró porque la cuenta se abrió en otro sitio: la app cierra sesión.
    -- Al volver a entrar con su cuenta, este dispositivo pasa a ser el activo (ver dispositivo_entrar).
    return 'cerrada';
  end if;
  if not found then
    insert into dispositivos_sesion (perfil_id, dispositivo, plataforma, tipo, nombre)
    values (auth.uid(), p_dispositivo, p_plataforma, v_tipo, left(p_nombre, 80));
  else
    update dispositivos_sesion set ultima_vez = now(), nombre = coalesce(left(p_nombre, 80), nombre)
     where id = d.id;
  end if;
  -- Como mucho un móvil y un navegador: los demás del mismo tipo se cierran
  update dispositivos_sesion set activo = false, cerrado_en = now()
   where perfil_id = auth.uid() and tipo = v_tipo and dispositivo <> p_dispositivo and activo;
  return 'ok';
end $$;

/** Tras iniciar sesión en un dispositivo: pasa a ser el activo de su tipo (aunque antes se hubiera cerrado). */
create or replace function dispositivo_entrar(p_dispositivo text, p_plataforma text, p_nombre text default null)
returns text language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return 'ok'; end if;
  update dispositivos_sesion set activo = true, cerrado_en = null, ultima_vez = now()
   where perfil_id = auth.uid() and dispositivo = p_dispositivo;
  return registrar_actividad(p_dispositivo, p_plataforma, p_nombre);
end $$;

revoke all on function registrar_actividad(text, text, text), dispositivo_entrar(text, text, text) from public, anon;
grant execute on function registrar_actividad(text, text, text), dispositivo_entrar(text, text, text) to authenticated;

-- Panel máster: activos por plataforma
create or replace function master_actividad() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare hoy date := (now() at time zone 'Europe/Madrid')::date;
begin
  perform exigir_master();
  return jsonb_build_object(
    'hoy', (select count(*) from actividad_dias where dia = hoy),
    'semana', (select count(distinct perfil_id) from actividad_dias where dia > hoy - 7),
    'mes', (select count(distinct perfil_id) from actividad_dias where dia > hoy - 30),
    'por_dia', coalesce((select jsonb_agg(jsonb_build_object('dia', d.dia, 'usuarios', coalesce(n, 0)) order by d.dia)
                  from generate_series(hoy - 29, hoy, interval '1 day') as d(dia)
                  left join (select dia, count(*) n from actividad_dias where dia > hoy - 30 group by dia) a
                    on a.dia = d.dia::date), '[]'),
    -- 0093: app (Android/iPhone) y web, por separado
    'plataformas', jsonb_build_object(
      'hoy', (select coalesce(jsonb_object_agg(plataforma, n), '{}') from (
                select plataforma, count(distinct perfil_id) n from actividad_plataforma where dia = hoy group by plataforma) x),
      'semana', (select coalesce(jsonb_object_agg(plataforma, n), '{}') from (
                select plataforma, count(distinct perfil_id) n from actividad_plataforma where dia > hoy - 7 group by plataforma) x),
      'mes', (select coalesce(jsonb_object_agg(plataforma, n), '{}') from (
                select plataforma, count(distinct perfil_id) n from actividad_plataforma where dia > hoy - 30 group by plataforma) x)),
    'varios_dispositivos', (select count(*) from (
        select perfil_id from dispositivos_sesion where ultima_vez > now() - interval '30 days'
         group by perfil_id having count(*) > 2) x));
end $$;

create or replace function master_usuarios(p_buscar text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform exigir_master();
  return coalesce((select jsonb_agg(x order by x ->> 'ultimo_acceso' desc nulls last) from (
    select jsonb_build_object(
      'id', u.id, 'email', u.email, 'nombre', p.nombre, 'creado_en', u.created_at,
      'ultimo_acceso', greatest(u.last_sign_in_at, p.ultima_actividad),
      'dias_activo_30', (select count(*) from actividad_dias a where a.perfil_id = u.id
                          and a.dia > (now() at time zone 'Europe/Madrid')::date - 30),
      'master', exists (select 1 from masters ma where ma.perfil_id = u.id),
      -- 0093: dónde usa la app (app y web) y desde qué dispositivos
      'plataformas_30', (select coalesce(jsonb_object_agg(plataforma, n), '{}') from (
                           select plataforma, count(*) n from actividad_plataforma a
                            where a.perfil_id = u.id and a.dia > (now() at time zone 'Europe/Madrid')::date - 30
                            group by plataforma) x),
      'dispositivos', (select coalesce(jsonb_agg(jsonb_build_object('tipo', d.tipo, 'plataforma', d.plataforma, 'nombre', d.nombre,
                                                                   'ultima_vez', d.ultima_vez, 'activo', d.activo)
                                                 order by d.activo desc, d.ultima_vez desc), '[]')
                         from dispositivos_sesion d where d.perfil_id = u.id),
      'ligas', (select jsonb_agg(jsonb_build_object('liga', l.nombre, 'rol', m.rol, 'estado', m.estado))
                  from miembros m join ligas l on l.id = m.liga_id where m.perfil_id = u.id)) x
      from auth.users u left join perfiles p on p.id = u.id
     where p_buscar is null or u.email ilike '%' || p_buscar || '%' or p.nombre ilike '%' || p_buscar || '%'
     limit 200) t), '[]');
end $$;
