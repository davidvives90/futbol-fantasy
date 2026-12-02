-- 0084: entrar con un enlace, sin contraseña.
--  · Cada jugador tiene un código corto (7 letras/números, sin los que se confunden: 0/O, 1/I/L).
--    Su enlace es pachangafantasy.com/i/<código>. Al abrirlo entra directamente como ese jugador.
--  · Cada partido puede tener un enlace para votar (pachangafantasy.com/v/<código>): quien lo abre elige su nombre
--    y vota. Queda registrado quién vota porque entra como ese jugador.
--  · Quien entra así tiene una «cuenta de enlace» (sin correo). Si el jugador ya tiene cuenta de verdad, el enlace
--    no sirve para entrar como él: tiene que entrar con su correo o con Google.
--  La función «acceso» (Edge Function con la clave de servicio) usa las funciones acceso_* de aquí; nadie más puede.

alter table miembros add column if not exists codigo_acceso text;
create unique index if not exists miembros_codigo_acceso on miembros (codigo_acceso) where codigo_acceso is not null;
alter table partidos add column if not exists codigo_voto text;
create unique index if not exists partidos_codigo_voto on partidos (codigo_voto) where codigo_voto is not null;

create table if not exists acceso_intentos (
  id bigserial primary key,
  ip text,
  creado_en timestamptz not null default now()
);
create index if not exists acceso_intentos_ip on acceso_intentos (ip, creado_en);
alter table acceso_intentos enable row level security;

create or replace function _codigo_corto(p_largo int default 7)
returns text language plpgsql volatile as $$
declare a text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; c text; i int;
begin
  loop
    c := '';
    for i in 1 .. p_largo loop
      c := c || substr(a, 1 + floor(random() * length(a))::int, 1);
    end loop;
    exit when not exists (select 1 from miembros where codigo_acceso = c)
          and not exists (select 1 from partidos where codigo_voto = c)
          and not exists (select 1 from ligas where codigo_invitacion = c);
  end loop;
  return c;
end $$;

create or replace function _poner_codigo_acceso()
returns trigger language plpgsql as $$
begin
  if new.codigo_acceso is null then new.codigo_acceso := _codigo_corto(7); end if;
  return new;
end $$;
drop trigger if exists t_codigo_acceso on miembros;
create trigger t_codigo_acceso before insert on miembros for each row execute function _poner_codigo_acceso();

update miembros set codigo_acceso = _codigo_corto(7) where codigo_acceso is null;

-- ¿Es una cuenta de verdad (con correo o Google) o una «cuenta de enlace»?
create or replace function es_cuenta_enlace(p_perfil uuid)
returns boolean language sql stable security definer set search_path = public, auth as $$
  select coalesce((select email like '%@jugador.pachangafantasy.com' from auth.users where id = p_perfil), false)
$$;
revoke all on function es_cuenta_enlace(uuid) from public, anon;
grant execute on function es_cuenta_enlace(uuid) to authenticated;

/** ¿Mi cuenta es de enlace? (para invitarle a guardar su enlace) */
create or replace function mi_cuenta_enlace()
returns boolean language sql stable security definer set search_path = public as $$
  select es_cuenta_enlace(auth.uid())
$$;
grant execute on function mi_cuenta_enlace() to authenticated;

-- ───────── Para la Edge Function «acceso» (solo con la clave de servicio)

create or replace function acceso_jugador(p_codigo text)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('miembro_id', m.id, 'liga_id', m.liga_id, 'liga', l.nombre,
                            'nombre', coalesce(pe.apodo, pe.nombre, m.nombre_provisional),
                            'perfil_id', m.perfil_id,
                            'cuenta_real', m.perfil_id is not null and not es_cuenta_enlace(m.perfil_id))
    from miembros m join ligas l on l.id = m.liga_id left join perfiles pe on pe.id = m.perfil_id
   where (m.codigo_acceso = upper(trim(p_codigo)) or (length(p_codigo) = 32 and m.token_invitacion = p_codigo))
     and m.estado in ('activo', 'pendiente_registro')
   limit 1
$$;

create or replace function acceso_votacion(p_codigo text)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'partido_id', p.id, 'liga_id', p.liga_id, 'liga', l.nombre, 'fecha', p.fecha_hora, 'estado', p.estado,
    'jugadores', coalesce((
      select jsonb_agg(jsonb_build_object('miembro_id', m.id,
                                          'nombre', coalesce(pe.apodo, pe.nombre, m.nombre_provisional),
                                          'cuenta_real', m.perfil_id is not null and not es_cuenta_enlace(m.perfil_id))
                       order by coalesce(pe.apodo, pe.nombre, m.nombre_provisional))
        from convocatorias c join miembros m on m.id = c.miembro_id left join perfiles pe on pe.id = m.perfil_id
       where c.partido_id = p.id and c.estado = 'confirmado' and m.estado in ('activo', 'pendiente_registro')), '[]'))
    from partidos p join ligas l on l.id = p.liga_id
   where p.codigo_voto = upper(trim(p_codigo))
$$;

-- Une la ficha a la cuenta de enlace recién creada (o ya existente)
create or replace function acceso_vincular(p_miembro uuid, p_perfil uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update miembros set perfil_id = p_perfil, estado = 'activo', unido_en = coalesce(unido_en, now()), token_invitacion = null
   where id = p_miembro and (perfil_id is null or perfil_id = p_perfil);
  if not found then raise exception 'Esta ficha ya tiene otra cuenta'; end if;
end $$;

-- Un poco de freno contra quien pruebe códigos al azar: 30 intentos por hora y conexión
create or replace function acceso_permitido(p_ip text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  delete from acceso_intentos where creado_en < now() - interval '1 day';
  insert into acceso_intentos (ip) values (coalesce(p_ip, '?'));
  return (select count(*) from acceso_intentos where ip = coalesce(p_ip, '?') and creado_en > now() - interval '1 hour') <= 30;
end $$;

revoke all on function acceso_jugador(text), acceso_votacion(text), acceso_vincular(uuid, uuid), acceso_permitido(text)
  from public, anon, authenticated;
grant execute on function acceso_jugador(text), acceso_votacion(text), acceso_vincular(uuid, uuid), acceso_permitido(text)
  to service_role;

-- ───────── Para la app

/** Enlaces para entrar de los jugadores sin cuenta de verdad (admin). */
create or replace function enlaces_acceso(p_liga uuid)
returns table (miembro_id uuid, nombre text, codigo text, pendiente boolean)
language plpgsql security definer set search_path = public as $$
begin
  perform exigir_admin(p_liga);
  return query
    select m.id, coalesce(pe.apodo, pe.nombre, m.nombre_provisional), m.codigo_acceso, m.perfil_id is null
      from miembros m left join perfiles pe on pe.id = m.perfil_id
     where m.liga_id = p_liga and m.estado in ('activo', 'pendiente_registro')
       and (m.perfil_id is null or es_cuenta_enlace(m.perfil_id))
     order by 2;
end $$;
grant execute on function enlaces_acceso(uuid) to authenticated;

/** Mi propio enlace para entrar (para guardarlo o abrirlo en otro móvil). */
create or replace function mi_enlace_acceso(p_liga uuid)
returns text language sql stable security definer set search_path = public as $$
  select codigo_acceso from miembros where liga_id = p_liga and perfil_id = auth.uid() and estado = 'activo'
$$;
grant execute on function mi_enlace_acceso(uuid) to authenticated;

/** Código del enlace para votar un partido (cualquiera de la liga puede compartirlo). */
create or replace function enlace_votacion(p_partido uuid)
returns text language plpgsql security definer set search_path = public as $$
declare v_liga uuid; v_c text;
begin
  select liga_id, codigo_voto into v_liga, v_c from partidos where id = p_partido;
  if v_liga is null or not es_miembro(v_liga) then raise exception 'No perteneces a esta liga'; end if;
  if v_c is null then
    v_c := _codigo_corto(7);
    update partidos set codigo_voto = v_c where id = p_partido;
  end if;
  return v_c;
end $$;
grant execute on function enlace_votacion(uuid) to authenticated;

-- «Unirse» con sesión iniciada también acepta el código corto de un jugador pendiente
do $$
declare s text; viejo text := 'where token_invitacion = p_codigo and estado = ''pendiente_registro'' and perfil_id is null';
begin
  select prosrc into s from pg_proc where proname = 'unirse' and pronamespace = 'public'::regnamespace;
  if position('codigo_acceso' in s) > 0 then return; end if;
  if position(viejo in s) = 0 then raise exception 'unirse: no se encuentra el punto de cambio'; end if;
  s := replace(s, viejo, 'where (token_invitacion = p_codigo or codigo_acceso = upper(trim(p_codigo))) '
                         'and estado = ''pendiente_registro'' and perfil_id is null');
  execute format('create or replace function unirse(p_codigo text) returns uuid language plpgsql security definer '
                 'set search_path = public as %L', s);
end $$;
