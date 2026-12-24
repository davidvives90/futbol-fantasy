-- 0108 · Torneos: personas, avisos y enlace público
--  · Co-organizadores (todo menos borrar el torneo y nombrar co-organizadores), árbitros y jueces
--    (entran con su propio código y apuntan resultados) y espectadores (siguen el torneo con el código).
--  · El resultado ya no lo apunta solo el organizador: también el árbitro del partido o un juez.
--  · Avisos de todo lo que pasa en el torneo (categoría «torneos») y recordatorio el día antes.
--  · Enlace público: cualquiera ve clasificación, partidos y goleadores sin cuenta.

alter table torneos add column if not exists codigo_staff text unique
  default upper(substr(md5(gen_random_uuid()::text), 1, 8));
update torneos set codigo_staff = upper(substr(md5(gen_random_uuid()::text), 1, 8)) where codigo_staff is null;
alter table torneos alter column codigo_staff set not null;
alter table torneos add column if not exists espectadores boolean not null default true;
alter table torneos add column if not exists publico boolean not null default false;
alter table torneos add column if not exists token_publico text unique
  default lower(substr(md5(gen_random_uuid()::text), 1, 10));
update torneos set token_publico = lower(substr(md5(gen_random_uuid()::text), 1, 10)) where token_publico is null;
alter table torneos alter column token_publico set not null;

alter table torneo_partidos add column if not exists arbitro uuid references perfiles(id) on delete set null;
alter table torneo_partidos add column if not exists recordado boolean not null default false;

create table if not exists torneo_personas (
  torneo_id uuid not null references torneos(id) on delete cascade,
  perfil_id uuid not null references perfiles(id) on delete cascade,
  rol       text not null check (rol in ('coorganizador', 'arbitro', 'juez', 'espectador')),
  creado_en timestamptz not null default now(),
  primary key (torneo_id, perfil_id)
);
alter table torneo_personas enable row level security;
revoke all on torneo_personas from anon, authenticated;

create table if not exists torneo_avisos_enviados (
  torneo_id uuid not null references torneos(id) on delete cascade,
  clave     text not null,
  enviado   timestamptz not null default now(),
  primary key (torneo_id, clave)
);
alter table torneo_avisos_enviados enable row level security;
revoke all on torneo_avisos_enviados from anon, authenticated;

-- ───────────── Quién es quién ─────────────
create or replace function _torneo_rol(p_torneo uuid) returns text
language sql stable security definer set search_path = public as $$
  select case
    when exists (select 1 from torneos where id = p_torneo and organizador = auth.uid()) then 'organizador'
    else coalesce(
      (select rol from torneo_personas where torneo_id = p_torneo and perfil_id = auth.uid() and rol <> 'espectador'),
      (select 'delegado' from torneo_equipos where torneo_id = p_torneo and delegado = auth.uid() limit 1),
      (select 'jugador' from torneo_equipos e join miembros m on m.liga_id = e.liga_id
        where e.torneo_id = p_torneo and m.perfil_id = auth.uid() and m.estado = 'activo' limit 1),
      (select rol from torneo_personas where torneo_id = p_torneo and perfil_id = auth.uid()))
  end
$$;

create or replace function es_de_torneo(p_torneo uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from torneos where id = p_torneo and organizador = auth.uid())
      or exists (select 1 from torneo_personas where torneo_id = p_torneo and perfil_id = auth.uid())
      or exists (select 1 from torneo_equipos e where e.torneo_id = p_torneo
                   and (e.delegado = auth.uid()
                        or exists (select 1 from miembros m where m.liga_id = e.liga_id
                                     and m.perfil_id = auth.uid() and m.estado = 'activo')))
      -- dentro de torneo_publico, que ya ha comprobado que el torneo es público
      or coalesce(current_setting('ff.torneo_ver', true), '') = p_torneo::text
$$;

-- Organizador o co-organizador
create or replace function exigir_organizador(p_torneo uuid) returns torneos
language plpgsql stable security definer set search_path = public as $$
declare t torneos;
begin
  select * into t from torneos where id = p_torneo;
  if not found then raise exception 'Torneo no encontrado'; end if;
  if t.organizador is distinct from auth.uid()
     and not exists (select 1 from torneo_personas where torneo_id = p_torneo and perfil_id = auth.uid()
                        and rol = 'coorganizador') then
    raise exception 'Solo la organización del torneo puede hacerlo';
  end if;
  return t;
end $$;

create or replace function exigir_organizador_principal(p_torneo uuid) returns torneos
language plpgsql stable security definer set search_path = public as $$
declare t torneos;
begin
  select * into t from torneos where id = p_torneo;
  if not found then raise exception 'Torneo no encontrado'; end if;
  if t.organizador is distinct from auth.uid() then raise exception 'Solo quien creó el torneo puede hacerlo'; end if;
  return t;
end $$;

-- ¿Puedo apuntar el resultado de este partido? Organización, un juez, o el árbitro del partido
-- (un árbitro sin partidos asignados puede apuntar los que no tienen árbitro).
create or replace function _torneo_es_juez(p_partido uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from torneo_partidos p join torneos t on t.id = p.torneo_id
     where p.id = p_partido
       and (t.organizador = auth.uid()
            or p.arbitro = auth.uid()
            or exists (select 1 from torneo_personas tp where tp.torneo_id = t.id and tp.perfil_id = auth.uid()
                         and (tp.rol in ('coorganizador', 'juez') or (tp.rol = 'arbitro' and p.arbitro is null)))))
$$;

create or replace function _torneo_puede_goles(p_partido uuid, p_equipo uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from torneo_partidos p
                  where p.id = p_partido and p_equipo in (p.local, p.visitante)
                    and (_torneo_es_juez(p_partido)
                         or exists (select 1 from torneo_equipos e where e.id = p_equipo and e.delegado = auth.uid())))
$$;

-- ───────────── Entrar con un código ─────────────
-- Con el código de equipos: lo de siempre (+ seguir como espectador). Con el de árbitros: entrar como árbitro.
create or replace function torneo_info(p_codigo text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t torneos; v_c text := upper(trim(p_codigo));
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  select * into t from torneos where codigo_staff = v_c;
  if found then
    return jsonb_build_object('id', t.id, 'nombre', t.nombre, 'deporte', t.deporte, 'tipo', 'staff',
                              'ya_dentro', _torneo_rol(t.id) in ('organizador', 'coorganizador', 'arbitro', 'juez'));
  end if;
  select * into t from torneos where codigo = v_c;
  if not found then raise exception 'Código no válido'; end if;
  return jsonb_build_object(
    'id', t.id, 'nombre', t.nombre, 'deporte', t.deporte, 'tipo', 'equipos', 'formato', t.formato,
    'cuota_equipo', t.cuota_equipo,
    'jugadores_min', t.jugadores_min, 'jugadores_max', t.jugadores_max, 'inscripcion_hasta', t.inscripcion_hasta,
    'abierta', t.estado = 'inscripcion' and (t.inscripcion_hasta is null or t.inscripcion_hasta >= current_date),
    'equipos', (select count(*) from torneo_equipos e where e.torneo_id = t.id),
    'ya_dentro', es_de_torneo(t.id),
    'puedo_seguir', t.espectadores and not es_de_torneo(t.id),
    'mis_ligas', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'nombre', l.nombre) order by l.nombre)
                             from ligas l join miembros m on m.liga_id = l.id
                            where m.perfil_id = auth.uid() and m.rol = 'admin' and m.estado = 'activo'
                              and l.deporte = t.deporte
                              and not exists (select 1 from torneo_equipos e where e.torneo_id = t.id and e.liga_id = l.id)),
                          '[]'));
end $$;

create or replace function unirse_torneo(p_codigo text) returns uuid
language plpgsql security definer set search_path = public as $$
declare t torneos; v_c text := upper(trim(p_codigo));
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  if not exists (select 1 from perfiles where id = auth.uid()) then raise exception 'Completa tu perfil antes'; end if;
  select * into t from torneos where codigo_staff = v_c;
  if found then
    if t.organizador = auth.uid() then return t.id; end if;
    insert into torneo_personas (torneo_id, perfil_id, rol) values (t.id, auth.uid(), 'arbitro')
    on conflict (torneo_id, perfil_id) do update set rol = 'arbitro' where torneo_personas.rol = 'espectador';
    perform _torneo_avisar(t.id, array[t.organizador], 'Nuevo árbitro en ' || t.nombre,
                           (select coalesce(nullif(trim(apodo), ''), nombre) from perfiles where id = auth.uid()) || ' ha entrado como árbitro');
    return t.id;
  end if;
  select * into t from torneos where codigo = v_c;
  if not found then raise exception 'Código no válido'; end if;
  if es_de_torneo(t.id) then return t.id; end if;
  if not t.espectadores then raise exception 'Este torneo no admite espectadores'; end if;
  insert into torneo_personas (torneo_id, perfil_id, rol) values (t.id, auth.uid(), 'espectador')
  on conflict do nothing;
  return t.id;
end $$;

-- La organización gestiona a una persona: coorganizador · arbitro · juez · quitar
create or replace function torneo_persona_accion(p_torneo uuid, p_perfil uuid, p_accion text) returns void
language plpgsql security definer set search_path = public as $$
declare v_rol text;
begin
  perform exigir_organizador(p_torneo);
  select rol into v_rol from torneo_personas where torneo_id = p_torneo and perfil_id = p_perfil;
  if not found then raise exception 'Esa persona no está en el torneo'; end if;
  if (p_accion = 'coorganizador' or v_rol = 'coorganizador') then
    perform exigir_organizador_principal(p_torneo);
  end if;
  case p_accion
    when 'coorganizador', 'arbitro', 'juez' then
      update torneo_personas set rol = p_accion where torneo_id = p_torneo and perfil_id = p_perfil;
      perform _torneo_avisar(p_torneo, array[p_perfil],
        case p_accion when 'coorganizador' then 'Ahora organizas ' when 'juez' then 'Ahora eres juez de ' else 'Ahora eres árbitro de ' end
          || (select nombre from torneos where id = p_torneo), '');
    when 'quitar' then
      delete from torneo_personas where torneo_id = p_torneo and perfil_id = p_perfil;
      update torneo_partidos set arbitro = null where torneo_id = p_torneo and arbitro = p_perfil and goles_local is null;
    else raise exception 'Acción no válida';
  end case;
end $$;

-- Salir yo de un torneo (espectador, árbitro…)
create or replace function dejar_torneo(p_torneo uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from torneo_personas where torneo_id = p_torneo and perfil_id = auth.uid();
  update torneo_partidos set arbitro = null where torneo_id = p_torneo and arbitro = auth.uid() and goles_local is null;
end $$;

create or replace function torneo_asignar_arbitro(p_partido uuid, p_perfil uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p torneo_partidos;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_organizador(p.torneo_id);
  if p_perfil is not null and not exists (select 1 from torneo_personas where torneo_id = p.torneo_id
                                             and perfil_id = p_perfil and rol in ('arbitro', 'juez', 'coorganizador'))
     and p_perfil <> (select organizador from torneos where id = p.torneo_id) then
    raise exception 'Esa persona no es árbitro del torneo';
  end if;
  update torneo_partidos set arbitro = p_perfil where id = p_partido;
  if p_perfil is not null and p_perfil is distinct from p.arbitro then
    perform _torneo_avisar(p.torneo_id, array[p_perfil], 'Te toca arbitrar',
      _torneo_texto_partido(p_partido));
  end if;
end $$;

create or replace function torneo_compartir(p_torneo uuid, p_publico boolean default null, p_espectadores boolean default null,
                                            p_nuevo_codigo boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t torneos;
begin
  perform exigir_organizador(p_torneo);
  update torneos set publico = coalesce(p_publico, publico), espectadores = coalesce(p_espectadores, espectadores),
         codigo_staff = case when p_nuevo_codigo then upper(substr(md5(gen_random_uuid()::text), 1, 8)) else codigo_staff end
   where id = p_torneo returning * into t;
  return jsonb_build_object('publico', t.publico, 'token_publico', t.token_publico, 'espectadores', t.espectadores,
                            'codigo_staff', t.codigo_staff);
end $$;

-- ───────────── Avisos ─────────────
create or replace function _torneo_texto_partido(p_partido uuid) returns text
language sql stable security definer set search_path = public as $$
  select l.nombre || ' – ' || v.nombre
         || coalesce(' · ' || to_char(p.fecha_hora at time zone 'Europe/Madrid', 'DD/MM HH24:MI'), '')
         || coalesce(' · ' || p.campo, '')
    from torneo_partidos p join torneo_equipos l on l.id = p.local join torneo_equipos v on v.id = p.visitante
   where p.id = p_partido
$$;

-- Destinatarios: con p_equipos, la gente de esos equipos (delegado y jugadores de su liga);
-- sin p_equipos, todo el torneo. p_todos añade organización, árbitros y espectadores.
create or replace function _torneo_destinatarios(p_torneo uuid, p_equipos uuid[] default null, p_todos boolean default true)
returns uuid[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(distinct u) filter (where u is not null), '{}') from (
    select e.delegado u from torneo_equipos e
     where e.torneo_id = p_torneo and e.estado = 'inscrito' and (p_equipos is null or e.id = any(p_equipos))
    union all
    select m.perfil_id from torneo_equipos e join miembros m on m.liga_id = e.liga_id
     where e.torneo_id = p_torneo and e.estado = 'inscrito' and (p_equipos is null or e.id = any(p_equipos))
       and m.estado = 'activo' and not m.espectador
    union all
    select organizador from torneos where id = p_torneo and p_todos
    union all
    select perfil_id from torneo_personas where torneo_id = p_torneo and p_todos
  ) x
$$;

create or replace function _torneo_avisar(p_torneo uuid, p_perfiles uuid[], p_titulo text, p_cuerpo text) returns int
language plpgsql security definer set search_path = public as $$
begin
  return notificar(array(select u from unnest(p_perfiles) u where u is distinct from auth.uid()), null, 'torneo',
                   p_titulo, coalesce(p_cuerpo, ''), '/torneos/' || p_torneo);
end $$;

-- Un aviso por clave cada 10 minutos (el calendario y las rondas se crean partido a partido)
create or replace function _torneo_avisar_una_vez(p_torneo uuid, p_clave text, p_perfiles uuid[], p_titulo text, p_cuerpo text)
returns void language plpgsql security definer set search_path = public as $$
declare k int;
begin
  insert into torneo_avisos_enviados (torneo_id, clave) values (p_torneo, p_clave)
  on conflict (torneo_id, clave) do update set enviado = now()
   where torneo_avisos_enviados.enviado < now() - interval '10 minutes';
  get diagnostics k = row_count;
  if k > 0 then perform _torneo_avisar(p_torneo, p_perfiles, p_titulo, p_cuerpo); end if;
end $$;

create or replace function _torneo_nombre_ronda(r int) returns text
language sql immutable set search_path = '' as $$
  select case r when 2 then 'la final' when 0 then 'el 3.er puesto' when 4 then 'semifinales' when 8 then 'cuartos'
                when 16 then 'octavos' else 'dieciseisavos' end
$$;

create or replace function _torneo_campeon(p_torneo uuid) returns text
language plpgsql security definer set search_path = public as $$
declare g uuid; v_div uuid;
begin
  perform set_config('ff.torneo_ver', p_torneo::text, true);
  if exists (select 1 from torneo_partidos where torneo_id = p_torneo and fase = 'playoff' and ronda = 2) then
    select x.ganador into g from _torneo_llave(p_torneo, 2, (select min(llave) from torneo_partidos
                                   where torneo_id = p_torneo and fase = 'playoff' and ronda = 2)::int) x;
    return (select nombre from torneo_equipos where id = g);
  end if;
  select id into v_div from torneo_divisiones where torneo_id = p_torneo order by orden limit 1;
  return torneo_clasificacion(v_div) -> 0 ->> 'nombre';
end $$;

create or replace function t_torneo_equipo_aviso() returns trigger
language plpgsql security definer set search_path = public as $$
declare t torneos;
begin
  select * into t from torneos where id = new.torneo_id;
  if tg_op = 'INSERT' and new.estado = 'pendiente' then
    perform _torneo_avisar(t.id, array[t.organizador] || array(select perfil_id from torneo_personas
                                   where torneo_id = t.id and rol = 'coorganizador'),
                           new.nombre || ' quiere jugar ' || t.nombre, 'Acéptalo en Equipos');
  elsif tg_op = 'UPDATE' and old.estado = 'pendiente' and new.estado = 'inscrito' then
    perform _torneo_avisar(t.id, _torneo_destinatarios(t.id, array[new.id], false),
                           'Tu equipo ya está inscrito', new.nombre || ' · ' || t.nombre);
  end if;
  return new;
end $$;
drop trigger if exists torneo_equipo_aviso on torneo_equipos;
create trigger torneo_equipo_aviso after insert or update of estado on torneo_equipos
  for each row execute function t_torneo_equipo_aviso();

create or replace function t_torneo_partido_aviso() returns trigger
language plpgsql security definer set search_path = public as $$
declare t torneos; v_l text; v_v text; v_marcador text;
begin
  select * into t from torneos where id = new.torneo_id;
  if tg_op = 'INSERT' then
    if new.fase = 'liga' then
      perform _torneo_avisar_una_vez(t.id, 'calendario', _torneo_destinatarios(t.id), 'Ya está el calendario de ' || t.nombre,
                                     'Mira cuándo juega tu equipo');
    else
      perform _torneo_avisar_una_vez(t.id, 'ronda' || new.ronda, _torneo_destinatarios(t.id),
                                     'Ya hay ' || _torneo_nombre_ronda(new.ronda) || ' en ' || t.nombre,
                                     'Mira el cuadro');
    end if;
    return new;
  end if;
  select nombre into v_l from torneo_equipos where id = new.local;
  select nombre into v_v from torneo_equipos where id = new.visitante;
  if new.goles_local is not null and (old.goles_local is distinct from new.goles_local
                                      or old.goles_visitante is distinct from new.goles_visitante) then
    v_marcador := v_l || ' ' || new.goles_local || ' – ' || new.goles_visitante || ' ' || v_v
                  || case when new.penaltis_local is not null then ' (' || new.penaltis_local || '-' || new.penaltis_visitante || ' pen.)' else '' end;
    perform _torneo_avisar(t.id,
      _torneo_destinatarios(t.id, array[new.local, new.visitante], false)
        || array(select perfil_id from torneo_personas where torneo_id = t.id and rol = 'espectador'),
      'Resultado: ' || v_marcador, t.nombre);
  elsif new.goles_local is null and old.fecha_hora is not null
        and (old.fecha_hora is distinct from new.fecha_hora or old.campo is distinct from new.campo) then
    update torneo_partidos set recordado = false where id = new.id and recordado;
    perform _torneo_avisar(t.id, _torneo_destinatarios(t.id, array[new.local, new.visitante], false),
      'Partido cambiado', _torneo_texto_partido(new.id));
  end if;
  return new;
end $$;
drop trigger if exists torneo_partido_aviso on torneo_partidos;
create trigger torneo_partido_aviso after insert or update of goles_local, goles_visitante, fecha_hora, campo
  on torneo_partidos for each row execute function t_torneo_partido_aviso();

create or replace function t_torneo_aviso_fin() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_c text;
begin
  if new.estado = 'terminado' and old.estado <> 'terminado' then
    v_c := _torneo_campeon(new.id);
    perform _torneo_avisar_una_vez(new.id, 'fin', _torneo_destinatarios(new.id),
      new.nombre || ' ha terminado', coalesce('Campeón: ' || v_c, ''));
  end if;
  return new;
end $$;
drop trigger if exists torneo_aviso_fin on torneos;
create trigger torneo_aviso_fin after update of estado on torneos for each row execute function t_torneo_aviso_fin();

-- Recordatorio: partidos en las próximas 24 h
create or replace function torneo_recordatorios() returns int
language plpgsql security definer set search_path = public as $$
declare p record; n int := 0;
begin
  for p in select * from torneo_partidos
            where goles_local is null and not recordado and fecha_hora between now() and now() + interval '24 hours'
  loop
    perform _torneo_avisar(p.torneo_id, _torneo_destinatarios(p.torneo_id, array[p.local, p.visitante], false)
                                        || array(select p.arbitro where p.arbitro is not null),
      case when (p.fecha_hora at time zone 'Europe/Madrid')::date = (now() at time zone 'Europe/Madrid')::date
           then 'Hoy juegas en ' else 'Mañana juegas en ' end || (select nombre from torneos where id = p.torneo_id),
      _torneo_texto_partido(p.id));
    update torneo_partidos set recordado = true where id = p.id;
    n := n + 1;
  end loop;
  return n;
end $$;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('ff_torneo_recordatorios', '41 * * * *', 'select public.torneo_recordatorios()');
  end if;
end $$;

-- Categoría de avisos «torneos»
create or replace function categoria_aviso(p_tipo text) returns text
language sql immutable set search_path = '' as $$
  select case
    when p_tipo in ('recordatorio_convocatoria', 'admin_convocatoria', 'entras', 'cancelado', 'evento', 'equipos') then 'convocatoria'
    when p_tipo in ('post_partido', 'recordatorio_votar', 'puntos', 'disputas', 'votacion') then 'partido'
    when p_tipo in ('capitan', 'clausula', 'clausulazo', 'oferta', 'oferta_respuesta', 'subasta', 'recordatorio_alineacion',
                    'mercado', 'cesion', 'fantasy') then 'fantasy'
    when p_tipo = 'porra' then 'porra'
    when p_tipo in ('aviso_pago', 'pago', 'deudas') then 'pagos'
    when p_tipo = 'logro' then 'logros'
    when p_tipo = 'torneo' then 'torneos'
    else 'otros'
  end;
$$;

-- ───────────── Resultado: árbitro, juez u organización ─────────────
create or replace function torneo_resultado(p_partido uuid, p_local smallint default null, p_visitante smallint default null,
                                            p_tarjetas_local smallint default 0, p_tarjetas_visitante smallint default 0,
                                            p_penaltis_local smallint default null, p_penaltis_visitante smallint default null)
returns void language plpgsql security definer set search_path = public as $$
declare p torneo_partidos;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  if not _torneo_es_juez(p_partido) then raise exception 'Solo el árbitro, un juez o la organización'; end if;
  if p.fase = 'playoff' and p.ronda > 0 then
    if exists (select 1 from torneo_partidos where torneo_id = p.torneo_id and fase = 'playoff'
                and (ronda between 2 and p.ronda - 1 or (ronda = 0 and p.ronda = 4)) and goles_local is not null) then
      raise exception 'La ronda siguiente ya se ha jugado: no se puede cambiar este resultado';
    end if;
    delete from torneo_partidos where torneo_id = p.torneo_id and fase = 'playoff'
       and (ronda between 2 and p.ronda - 1 or (ronda = 0 and p.ronda >= 4));
    update torneos set estado = 'en_curso' where id = p.torneo_id and estado = 'terminado';
  end if;
  update torneo_partidos set goles_local = p_local, goles_visitante = p_visitante,
         tarjetas_local = coalesce(p_tarjetas_local, 0), tarjetas_visitante = coalesce(p_tarjetas_visitante, 0),
         penaltis_local = case when p_local is not null and p.fase = 'playoff' then p_penaltis_local end,
         penaltis_visitante = case when p_local is not null and p.fase = 'playoff' then p_penaltis_visitante end
   where id = p_partido;
  if p.fase = 'playoff' then perform _torneo_avanzar(p.torneo_id); end if;
end $$;

create or replace function torneo_borrar(p_torneo uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform exigir_organizador_principal(p_torneo);
  delete from torneos where id = p_torneo;
end $$;

-- ───────────── Mis torneos y detalle ─────────────
create or replace function mis_torneos() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', t.id, 'nombre', t.nombre, 'deporte', t.deporte, 'estado', t.estado,
           'organizo', _torneo_rol(t.id) in ('organizador', 'coorganizador'),
           'rol', _torneo_rol(t.id),
           'equipos', (select count(*) from torneo_equipos e where e.torneo_id = t.id and e.estado = 'inscrito'),
           'mi_equipo', (select e.nombre from torneo_equipos e where e.torneo_id = t.id
                           and (e.delegado = auth.uid() or exists (select 1 from miembros m where m.liga_id = e.liga_id
                                 and m.perfil_id = auth.uid() and m.estado = 'activo')) limit 1))
           order by t.creado_en desc), '[]')
    from torneos t where es_de_torneo(t.id)
$$;

create or replace function torneo_detalle(p_torneo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t torneos; v_rol text; v_org boolean;
begin
  select * into t from torneos where id = p_torneo;
  if not found or not es_de_torneo(p_torneo) then raise exception 'Torneo no encontrado'; end if;
  v_rol := _torneo_rol(p_torneo);
  v_org := v_rol in ('organizador', 'coorganizador');
  return jsonb_build_object(
    'torneo', to_jsonb(t) - 'organizador' - 'codigo_staff' - 'token_publico'
              || jsonb_build_object('organizo', v_org, 'principal', v_rol = 'organizador', 'rol', v_rol,
                   'juez', v_org or v_rol in ('arbitro', 'juez'),
                   'codigo_staff', case when v_org then t.codigo_staff end,
                   'token_publico', case when v_org or t.publico then t.token_publico end,
                   'organizador_nombre', (select coalesce(nullif(trim(apodo), ''), nombre) from perfiles where id = t.organizador),
                   'espectadores_n', (select count(*) from torneo_personas where torneo_id = p_torneo and rol = 'espectador')),
    'personas', coalesce((select jsonb_agg(jsonb_build_object('perfil', tp.perfil_id, 'rol', tp.rol,
                    'nombre', coalesce(nullif(trim(pf.apodo), ''), pf.nombre), 'yo', tp.perfil_id = auth.uid(),
                    'partidos', (select count(*) from torneo_partidos p where p.torneo_id = p_torneo and p.arbitro = tp.perfil_id))
                    order by case tp.rol when 'coorganizador' then 1 when 'juez' then 2 when 'arbitro' then 3 else 4 end,
                             lower(pf.nombre))
                    from torneo_personas tp join perfiles pf on pf.id = tp.perfil_id
                   where tp.torneo_id = p_torneo and (v_org or tp.rol <> 'espectador')), '[]'),
    'divisiones', coalesce((select jsonb_agg(to_jsonb(d) order by d.orden) from torneo_divisiones d where d.torneo_id = p_torneo), '[]'),
    'equipos', coalesce((select jsonb_agg(jsonb_build_object(
                  'id', e.id, 'nombre', e.nombre, 'division_id', e.division_id, 'liga_id', e.liga_id,
                  'estado', e.estado, 'pagado', e.pagado, 'jugadores', e.jugadores,
                  'delegado_yo', e.delegado = auth.uid(),
                  'mio', e.delegado = auth.uid() or exists (select 1 from miembros m where m.liga_id = e.liga_id
                           and m.perfil_id = auth.uid() and m.estado = 'activo'),
                  'juego', exists (select 1 from miembros m where m.liga_id = e.liga_id and m.perfil_id = auth.uid()
                           and m.estado = 'activo' and not m.espectador),
                  'delegado', (select coalesce(nullif(trim(apodo), ''), nombre) from perfiles where id = e.delegado))
                  order by e.creado_en) from torneo_equipos e where e.torneo_id = p_torneo), '[]'),
    'partidos', coalesce((select jsonb_agg(to_jsonb(p) || jsonb_build_object(
                   'arbitro_nombre', (select coalesce(nullif(trim(apodo), ''), nombre) from perfiles where id = p.arbitro),
                   'arbitro_yo', p.arbitro = auth.uid(), 'puedo_resultado', _torneo_es_juez(p.id))
                   order by p.jornada, p.fecha_hora nulls last)
                   from torneo_partidos p where p.torneo_id = p_torneo), '[]'),
    'asistencia', coalesce((select jsonb_agg(jsonb_build_object('partido', x.partido_id, 'equipo', x.equipo_id,
                                                               'van', x.van, 'no_van', x.no_van, 'mi', x.mi))
                     from (select a.partido_id, a.equipo_id, count(*) filter (where a.va) van, count(*) filter (where not a.va) no_van,
                                  bool_or(a.va) filter (where m.perfil_id = auth.uid()) mi
                             from torneo_asistencia a join miembros m on m.id = a.miembro_id
                             join torneo_partidos p on p.id = a.partido_id
                            where p.torneo_id = p_torneo
                              and exists (select 1 from miembros yo where yo.liga_id = m.liga_id and yo.perfil_id = auth.uid()
                                            and yo.estado = 'activo')
                            group by a.partido_id, a.equipo_id) x), '[]'));
end $$;

-- ───────────── Enlace público (sin cuenta) ─────────────
create or replace function torneo_publico(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t torneos;
begin
  select * into t from torneos where token_publico = lower(trim(p_token)) and publico;
  if not found then raise exception 'Este torneo no es público'; end if;
  perform set_config('ff.torneo_ver', t.id::text, true);
  return jsonb_build_object(
    'torneo', jsonb_build_object('id', t.id, 'nombre', t.nombre, 'deporte', t.deporte, 'estado', t.estado,
                                 'formato', t.formato, 'codigo', case when t.espectadores then t.codigo end),
    'divisiones', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'nombre', d.nombre, 'orden', d.orden,
                     'clasificacion', torneo_clasificacion(d.id)) order by d.orden)
                     from torneo_divisiones d where d.torneo_id = t.id), '[]'),
    'equipos', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'nombre', e.nombre, 'division_id', e.division_id))
                          from torneo_equipos e where e.torneo_id = t.id and e.estado = 'inscrito'), '[]'),
    'partidos', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'jornada', p.jornada, 'fase', p.fase, 'ronda', p.ronda,
                     'llave', p.llave, 'vuelta', p.vuelta, 'division_id', p.division_id,
                     'local', p.local, 'visitante', p.visitante, 'fecha_hora', p.fecha_hora, 'campo', p.campo,
                     'goles_local', p.goles_local, 'goles_visitante', p.goles_visitante,
                     'penaltis_local', p.penaltis_local, 'penaltis_visitante', p.penaltis_visitante)
                     order by p.jornada, p.fecha_hora nulls last)
                     from torneo_partidos p where p.torneo_id = t.id), '[]'),
    'jugadores', torneo_jugadores(t.id));
end $$;

do $$
declare f text;
begin
  foreach f in array array['unirse_torneo(text)', 'torneo_persona_accion(uuid,uuid,text)', 'dejar_torneo(uuid)',
    'torneo_asignar_arbitro(uuid,uuid)', 'torneo_compartir(uuid,boolean,boolean,boolean)',
    'exigir_organizador_principal(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  revoke execute on function torneo_publico(text) from public;
  grant execute on function torneo_publico(text) to anon, authenticated;
  foreach f in array array['_torneo_rol(uuid)', '_torneo_es_juez(uuid)', '_torneo_texto_partido(uuid)',
    '_torneo_destinatarios(uuid,uuid[],boolean)', '_torneo_avisar(uuid,uuid[],text,text)',
    '_torneo_avisar_una_vez(uuid,text,uuid[],text,text)', '_torneo_campeon(uuid)', 't_torneo_equipo_aviso()',
    't_torneo_partido_aviso()', 't_torneo_aviso_fin()', 'torneo_recordatorios()'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
