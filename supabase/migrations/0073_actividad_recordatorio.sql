-- 0073: último acceso REAL (cada vez que se abre la app, no solo al iniciar sesión) y usuarios activos por día.
-- El admin puede insistir también con los equipos ya hechos (si quedan fijos sin contestar).

alter table perfiles add column if not exists ultima_actividad timestamptz;

create table if not exists actividad_dias (
  perfil_id uuid not null references perfiles(id) on delete cascade,
  dia date not null default (now() at time zone 'Europe/Madrid')::date,
  primary key (perfil_id, dia)
);
alter table actividad_dias enable row level security;
-- Nadie la lee directamente: solo las funciones del máster

-- La app la llama al abrirse y al volver al primer plano (como mucho, una escritura cada 5 minutos)
create or replace function marcar_actividad() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return; end if;
  update perfiles set ultima_actividad = now()
   where id = auth.uid() and (ultima_actividad is null or ultima_actividad < now() - interval '5 minutes');
  insert into actividad_dias (perfil_id) values (auth.uid()) on conflict do nothing;
end $$;
revoke execute on function marcar_actividad() from public, anon;
grant execute on function marcar_actividad() to authenticated;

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
      'ligas', (select jsonb_agg(jsonb_build_object('liga', l.nombre, 'rol', m.rol, 'estado', m.estado))
                  from miembros m join ligas l on l.id = m.liga_id where m.perfil_id = u.id)) x
      from auth.users u left join perfiles p on p.id = u.id
     where p_buscar is null or u.email ilike '%' || p_buscar || '%' or p.nombre ilike '%' || p_buscar || '%'
     limit 200) t), '[]');
end $$;

-- Usuarios activos: hoy, 7 y 30 días, y la serie diaria de los últimos 30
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
                    on a.dia = d.dia::date), '[]'));
end $$;
revoke execute on function master_actividad() from public, anon;
grant execute on function master_actividad() to authenticated;

-- Insistir: también con los equipos hechos (antes de la hora del partido)
create or replace function insistir_convocatoria(p_partido uuid) returns int
language plpgsql security definer set search_path = public as $$
declare p partidos; v_ok int; v_perfiles uuid[];
begin
  select * into p from partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_admin(p.liga_id);
  if p.fecha_hora < now() or p.estado not in ('abierto', 'completo', 'equipos_hechos') then
    raise exception 'Este partido ya no admite respuestas';
  end if;
  insert into recordatorios_enviados (partido_id, tipo, creado_en) values (p_partido, 'insistir_manual', now())
  on conflict (partido_id, tipo) do update set creado_en = now()
   where recordatorios_enviados.creado_en < now() - interval '2 hours';
  get diagnostics v_ok = row_count;
  if v_ok = 0 then raise exception 'Ya se ha insistido hace poco: prueba dentro de un rato'; end if;
  select coalesce(array_agg(m.perfil_id), '{}') into v_perfiles
    from miembros m
   where m.liga_id = p.liga_id and m.estado = 'activo' and m.perfil_id is not null
     and not exists (select 1 from convocatorias c where c.partido_id = p.id and c.miembro_id = m.id
                       and c.estado in ('confirmado', 'baja', 'espera'));
  if cardinality(v_perfiles) = 0 then return 0; end if;
  return notificar(v_perfiles, p.liga_id, 'recordatorio_convocatoria', '¿Vienes al partido? ⚽',
                   'Partido del ' || fecha_corta(p.fecha_hora) || ': responde con un toque',
                   '/partidos/' || p_partido);
end $$;
