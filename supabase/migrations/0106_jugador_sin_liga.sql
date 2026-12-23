-- 0106 · Jugador sin liga:
--  · Perfil «disponible para jugar»: ciudad, deportes (posición y nivel), días y hora.
--  · El admin publica plazas libres de un partido (solo ese día) y/o deja la liga abierta (pública).
--  · «Buscar»: partidos con plazas publicadas y ligas abiertas de tu ciudad.
--  · Quien entra desde «Buscar» entra siempre como reserva.
--  · Fiabilidad (vino / dijo que iba) solo la ven los administradores.
--  · Bloquear (por liga) y reportar. Con 3 reportes de personas distintas, deja de salir en «Buscar».

alter table perfiles add column if not exists ciudad text check (ciudad is null or length(trim(ciudad)) between 2 and 60);
alter table perfiles add column if not exists disponible boolean not null default false;
alter table perfiles add column if not exists disponibilidad jsonb not null default '{}'::jsonb;

alter table ligas add column if not exists nivel_juego text check (nivel_juego in ('tranquilo', 'medio', 'alto'));   -- «nivel» ya es el modo de la app

alter table partidos add column if not exists plazas_publicas smallint not null default 0 check (plazas_publicas between 0 and 20);
alter table partidos add column if not exists publico_hasta timestamptz;
alter table partidos add column if not exists publico_aprobar boolean not null default true;
alter table partidos add column if not exists publico_nivel text check (publico_nivel in ('tranquilo', 'medio', 'alto'));
alter table partidos add column if not exists publico_precio numeric(6,2) check (publico_precio is null or publico_precio >= 0);

create table if not exists solicitudes_plaza (
  id         uuid primary key default gen_random_uuid(),
  partido_id uuid not null references partidos(id) on delete cascade,
  perfil_id  uuid not null references perfiles(id) on delete cascade,
  estado     text not null default 'pendiente' check (estado in ('pendiente', 'aceptada', 'rechazada')),
  creada_en  timestamptz not null default now(),
  unique (partido_id, perfil_id)
);

create table if not exists bloqueos_liga (
  liga_id   uuid not null references ligas(id) on delete cascade,
  perfil_id uuid not null references perfiles(id) on delete cascade,
  creado_en timestamptz not null default now(),
  primary key (liga_id, perfil_id)
);

create table if not exists reportes_perfil (
  reportado  uuid not null references perfiles(id) on delete cascade,
  reportador uuid not null references perfiles(id) on delete cascade,
  liga_id    uuid references ligas(id) on delete set null,
  motivo     text check (motivo is null or length(motivo) <= 300),
  creado_en  timestamptz not null default now(),
  primary key (reportado, reportador)
);

alter table solicitudes_plaza enable row level security;
alter table bloqueos_liga enable row level security;
alter table reportes_perfil enable row level security;
revoke all on solicitudes_plaza, bloqueos_liga, reportes_perfil from anon, authenticated;

-- Normaliza una ciudad para comparar («L'Hospitalet », «l’hospitalet» → «l'hospitalet»)
create or replace function _ciudad(p text) returns text
language sql immutable as $$
  select nullif(lower(regexp_replace(translate(trim(coalesce(p, '')), '’ÁÀÄÉÈËÍÌÏÓÒÖÚÙÜáàäéèëíìïóòöúùü',
                                                               '''aaaeeeiiiooouuuaaaeeeiiiooouuu'), '\s+', ' ', 'g')), '')
$$;

-- ¿Puede salir en «Buscar»? (no si tiene 3 reportes de personas distintas)
create or replace function _puede_buscar(p_perfil uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select (select count(*) from reportes_perfil where reportado = p_perfil) < 3
$$;

-- Fiabilidad: partidos ya jugados en los que dijo «Voy» y cuántos de esos vino (sale en el acta)
create or replace function _fiabilidad(p_perfil uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'dijo', count(*),
    'vino', count(*) filter (where exists (select 1 from acta_jugador a where a.partido_id = c.partido_id and a.miembro_id = c.miembro_id)),
    'nuevo', (select creado_en > now() - interval '14 days' from perfiles where id = p_perfil),
    'ligas', (select count(*) from miembros where perfil_id = p_perfil and estado = 'activo'))
    from convocatorias c join miembros m on m.id = c.miembro_id join partidos p on p.id = c.partido_id
   where m.perfil_id = p_perfil and c.estado = 'confirmado'
     and p.estado not in ('abierto', 'completo', 'equipos_hechos') and p.fecha_hora < now()
     and exists (select 1 from acta_jugador a where a.partido_id = p.id)
$$;

-- Mi disponibilidad: {ciudad, disponible, disponibilidad: {deportes: [{deporte, posicion, nivel}], dias: [1..7], desde: "19:00"}}
create or replace function guardar_disponibilidad(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  update perfiles set
    ciudad = case when p ? 'ciudad' then nullif(trim(p ->> 'ciudad'), '') else ciudad end,
    disponible = coalesce((p ->> 'disponible')::boolean, disponible),
    disponibilidad = case when p ? 'disponibilidad' then coalesce(p -> 'disponibilidad', '{}') else disponibilidad end
   where id = auth.uid();
end $$;

create or replace function mi_disponibilidad() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('ciudad', ciudad, 'disponible', disponible, 'disponibilidad', disponibilidad)
    from perfiles where id = auth.uid()
$$;

-- Buscar en una ciudad: partidos con plazas publicadas y ligas abiertas (públicas)
create or replace function buscar_juego(p_ciudad text, p_deporte text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_c text := _ciudad(p_ciudad);
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  if v_c is null then raise exception 'Escribe tu ciudad'; end if;
  if not _puede_buscar(auth.uid()) then
    return jsonb_build_object('partidos', '[]'::jsonb, 'ligas', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'partidos', coalesce((
      select jsonb_agg(x order by x ->> 'fecha_hora') from (
        select jsonb_build_object(
          'id', p.id, 'liga', l.nombre, 'liga_id', l.id, 'deporte', l.deporte, 'fecha_hora', p.fecha_hora,
          'campo', coalesce(l.campo_nombre, ''), 'ciudad', l.ciudad,
          'precio', coalesce(p.publico_precio, l.precio_estimado),
          'nivel', coalesce(p.publico_nivel, l.nivel_juego),
          'faltan', least(p.plazas_publicas - (select count(*) from solicitudes_plaza s where s.partido_id = p.id and s.estado = 'aceptada'),
                          p.plazas - (select count(*) from convocatorias c where c.partido_id = p.id and c.estado = 'confirmado')),
          'aprobar', p.publico_aprobar,
          'mi_solicitud', (select s.estado from solicitudes_plaza s where s.partido_id = p.id and s.perfil_id = auth.uid())) x
          from partidos p join ligas l on l.id = p.liga_id
         where p.plazas_publicas > 0 and p.estado in ('abierto', 'completo')
           and p.fecha_hora > now() and (p.publico_hasta is null or p.publico_hasta > now())
           and _ciudad(l.ciudad) = v_c and (p_deporte is null or l.deporte = p_deporte)
           and not exists (select 1 from miembros m where m.liga_id = l.id and m.perfil_id = auth.uid()
                             and m.estado in ('activo', 'expulsado', 'rechazado'))
           and not exists (select 1 from bloqueos_liga b where b.liga_id = l.id and b.perfil_id = auth.uid())
      ) y where (x ->> 'faltan')::int > 0 or x ->> 'mi_solicitud' is not null), '[]'),
    'ligas', coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', l.id, 'nombre', l.nombre, 'deporte', l.deporte, 'ciudad', l.ciudad, 'campo', l.campo_nombre,
          'nivel', l.nivel_juego, 'precio', l.precio_estimado, 'descripcion', l.descripcion, 'fantasy', l.fantasy_activo,
          'jugadores', (select count(*) from miembros m where m.liga_id = l.id and m.estado = 'activo' and not m.espectador),
          'proximo', (select min(p.fecha_hora) from partidos p where p.liga_id = l.id and p.fecha_hora > now()),
          'aprobacion', l.requiere_aprobacion,
          'mi_estado', (select m.estado from miembros m where m.liga_id = l.id and m.perfil_id = auth.uid()))
          order by l.nombre)
        from ligas l
       where l.visibilidad = 'publica' and _ciudad(l.ciudad) = v_c and (p_deporte is null or l.deporte = p_deporte)
         and not exists (select 1 from miembros m where m.liga_id = l.id and m.perfil_id = auth.uid()
                           and m.estado in ('activo', 'expulsado', 'rechazado'))
         and not exists (select 1 from bloqueos_liga b where b.liga_id = l.id and b.perfil_id = auth.uid())), '[]'));
end $$;

-- Entra como reserva (activo) y se apunta al partido
create or replace function _entrar_reserva(p_partido uuid, p_perfil uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p partidos; v_m uuid;
begin
  select * into p from partidos where id = p_partido;
  insert into miembros (liga_id, perfil_id, estado, rango) values (p.liga_id, p_perfil, 'activo', 'reserva')
  on conflict (liga_id, perfil_id) do update set estado = 'activo', espectador = false, unido_en = now()
   where miembros.estado in ('abandonado', 'solicitud')
  returning id into v_m;
  if v_m is null then select id into v_m from miembros where liga_id = p.liga_id and perfil_id = p_perfil; end if;
  insert into convocatorias (partido_id, miembro_id, estado) values (p_partido, v_m, 'confirmado')
  on conflict (partido_id, miembro_id) do update set estado = 'confirmado';
end $$;

-- Pedir plaza en un partido publicado
create or replace function pedir_plaza(p_partido uuid) returns text
language plpgsql security definer set search_path = public as $$
declare p partidos; v_estado text;
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  select * into p from partidos where id = p_partido;
  if not found or p.plazas_publicas = 0 or p.estado not in ('abierto', 'completo') or p.fecha_hora <= now()
     or (p.publico_hasta is not null and p.publico_hasta <= now()) then
    raise exception 'Este partido ya no busca jugadores';
  end if;
  if not _puede_buscar(auth.uid()) then raise exception 'Ahora mismo no puedes pedir plaza'; end if;
  if exists (select 1 from bloqueos_liga where liga_id = p.liga_id and perfil_id = auth.uid())
     or exists (select 1 from miembros where liga_id = p.liga_id and perfil_id = auth.uid() and estado in ('expulsado', 'rechazado')) then
    raise exception 'No puedes pedir plaza en esta liga';
  end if;
  if exists (select 1 from miembros where liga_id = p.liga_id and perfil_id = auth.uid() and estado = 'activo') then
    raise exception 'Ya estás en esta liga: apúntate desde el partido';
  end if;
  if (select count(*) from solicitudes_plaza where partido_id = p_partido and estado = 'aceptada') >= p.plazas_publicas then
    raise exception 'Ya no quedan plazas';
  end if;
  v_estado := case when p.publico_aprobar then 'pendiente' else 'aceptada' end;
  insert into solicitudes_plaza (partido_id, perfil_id, estado) values (p_partido, auth.uid(), v_estado)
  on conflict (partido_id, perfil_id) do nothing;
  if not found then raise exception 'Ya la has pedido'; end if;
  if v_estado = 'aceptada' then perform _entrar_reserva(p_partido, auth.uid()); end if;
  return v_estado;
end $$;

-- Admin: publicar (o retirar con 0) plazas de un partido
create or replace function publicar_plazas(p_partido uuid, p_plazas smallint, p_hasta timestamptz default null,
                                           p_nivel text default null, p_precio numeric default null,
                                           p_aprobar boolean default true) returns void
language plpgsql security definer set search_path = public as $$
declare p partidos;
begin
  select * into p from partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_admin(p.liga_id);
  if p_plazas > 0 and (select ciudad from ligas where id = p.liga_id) is null then
    raise exception 'Pon antes la ciudad de la liga (Ajustes › Día, hora y campo)';
  end if;
  update partidos set plazas_publicas = greatest(coalesce(p_plazas, 0), 0), publico_hasta = p_hasta, publico_nivel = p_nivel,
         publico_precio = p_precio, publico_aprobar = coalesce(p_aprobar, true)
   where id = p_partido;
  if coalesce(p_plazas, 0) = 0 then
    update solicitudes_plaza set estado = 'rechazada' where partido_id = p_partido and estado = 'pendiente';
  end if;
end $$;

-- Admin: solicitudes de plaza de un partido, con la fiabilidad de cada uno
create or replace function solicitudes_plaza_partido(p_partido uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p partidos;
begin
  select * into p from partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_admin(p.liga_id);
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', s.id, 'perfil', s.perfil_id, 'estado', s.estado, 'creada_en', s.creada_en,
      'nombre', coalesce(nullif(trim(pf.apodo), ''), pf.nombre), 'avatar', pf.avatar_url, 'ciudad', pf.ciudad,
      'disponibilidad', pf.disponibilidad, 'fiabilidad', _fiabilidad(s.perfil_id))
      order by s.creada_en)
    from solicitudes_plaza s join perfiles pf on pf.id = s.perfil_id
   where s.partido_id = p_partido and s.estado = 'pendiente'), '[]');
end $$;

create or replace function responder_plaza(p_solicitud uuid, p_aceptar boolean) returns void
language plpgsql security definer set search_path = public as $$
declare s solicitudes_plaza; p partidos;
begin
  select * into s from solicitudes_plaza where id = p_solicitud;
  if not found then raise exception 'Solicitud no encontrada'; end if;
  select * into p from partidos where id = s.partido_id;
  perform exigir_admin(p.liga_id);
  if s.estado <> 'pendiente' then raise exception 'Ya está respondida'; end if;
  if p_aceptar then
    if (select count(*) from solicitudes_plaza where partido_id = p.id and estado = 'aceptada') >= p.plazas_publicas then
      raise exception 'Ya has cubierto las plazas que publicaste';
    end if;
    update solicitudes_plaza set estado = 'aceptada' where id = p_solicitud;
    perform _entrar_reserva(p.id, s.perfil_id);
  else
    update solicitudes_plaza set estado = 'rechazada' where id = p_solicitud;
  end if;
end $$;

-- Admin: fiabilidad de quien pide entrar en la liga (solicitudes de miembro)
create or replace function fiabilidad_solicitudes(p_liga uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform exigir_admin(p_liga);
  return coalesce((select jsonb_object_agg(m.id, _fiabilidad(m.perfil_id))
                     from miembros m where m.liga_id = p_liga and m.estado = 'solicitud' and m.perfil_id is not null), '{}');
end $$;

-- Admin: bloquear a alguien en su liga (no la verá en «Buscar» ni podrá pedir plaza)
create or replace function bloquear_en_liga(p_liga uuid, p_perfil uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform exigir_admin(p_liga);
  insert into bloqueos_liga (liga_id, perfil_id) values (p_liga, p_perfil) on conflict do nothing;
  update solicitudes_plaza s set estado = 'rechazada' from partidos p
   where p.id = s.partido_id and p.liga_id = p_liga and s.perfil_id = p_perfil and s.estado = 'pendiente';
  update miembros set estado = 'rechazado' where liga_id = p_liga and perfil_id = p_perfil and estado = 'solicitud';
end $$;

-- Reportar a alguien que ha pedido plaza o entrar en mi liga, o que juega en ella
create or replace function reportar_jugador(p_perfil uuid, p_liga uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or p_perfil = auth.uid() then raise exception 'No válido'; end if;
  if not es_miembro(p_liga) then raise exception 'No estás en esa liga'; end if;
  if not (exists (select 1 from miembros where liga_id = p_liga and perfil_id = p_perfil)
          or exists (select 1 from solicitudes_plaza s join partidos p on p.id = s.partido_id
                      where p.liga_id = p_liga and s.perfil_id = p_perfil)) then
    raise exception 'Solo puedes reportar a alguien de tu liga o que haya pedido plaza';
  end if;
  insert into reportes_perfil (reportado, reportador, liga_id, motivo) values (p_perfil, auth.uid(), p_liga, left(p_motivo, 300))
  on conflict (reportado, reportador) do update set motivo = excluded.motivo, creado_en = now();
end $$;

-- Mis solicitudes de plaza (para ver si me han aceptado)
create or replace function mis_solicitudes_plaza() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('partido', s.partido_id, 'estado', s.estado, 'liga', l.nombre,
                                               'liga_id', l.id, 'fecha_hora', p.fecha_hora) order by p.fecha_hora), '[]')
    from solicitudes_plaza s join partidos p on p.id = s.partido_id join ligas l on l.id = p.liga_id
   where s.perfil_id = auth.uid() and p.fecha_hora > now() - interval '1 day'
$$;

grant select (plazas_publicas, publico_hasta, publico_aprobar, publico_nivel, publico_precio) on partidos to authenticated;

do $$
declare f text;
begin
  foreach f in array array['guardar_disponibilidad(jsonb)', 'mi_disponibilidad()', 'buscar_juego(text,text)', 'pedir_plaza(uuid)',
    'publicar_plazas(uuid,smallint,timestamptz,text,numeric,boolean)', 'solicitudes_plaza_partido(uuid)',
    'responder_plaza(uuid,boolean)', 'fiabilidad_solicitudes(uuid)', 'bloquear_en_liga(uuid,uuid)',
    'reportar_jugador(uuid,uuid,text)', 'mis_solicitudes_plaza()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['_puede_buscar(uuid)', '_fiabilidad(uuid)', '_entrar_reserva(uuid,uuid)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
