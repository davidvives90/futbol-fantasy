-- 0102 · Espectadores: juegan al Fantasy de la liga pero no al partido.
--  · miembros.espectador: no entra en convocatorias (ni equipos, ni caja) y nadie puede ficharlo.
--  · Cada liga decide si los admite, cuántos y si el admin aprueba a cada uno.
--  · Se entra con el código o enlace de la liga eligiendo «Solo Fantasy» (unirse_espectador).

alter table miembros add column if not exists espectador boolean not null default false;
alter table ligas add column if not exists espectadores_permitidos boolean not null default false;
alter table ligas add column if not exists espectadores_max smallint not null default 10 check (espectadores_max between 1 and 200);
alter table ligas add column if not exists espectadores_aprobacion boolean not null default true;

-- Un espectador no se apunta a partidos: las altas automáticas se saltan y apuntarse a mano da error
create or replace function convocatoria_sin_espectadores() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from miembros where id = new.miembro_id and espectador) then
    if tg_op = 'INSERT' then return null; end if;
    raise exception 'Los espectadores no juegan los partidos';
  end if;
  return new;
end $$;
drop trigger if exists convocatorias_sin_espectadores on convocatorias;
create trigger convocatorias_sin_espectadores before insert or update on convocatorias
  for each row execute function convocatoria_sin_espectadores();

-- Ni se le puede fichar en el Fantasy: no sale en el mercado
create or replace function mercado_sin_espectadores() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from miembros where id = new.miembro_id and espectador) then return null; end if;
  return new;
end $$;
drop trigger if exists mercado_jugador_sin_espectadores on mercado_jugador;
create trigger mercado_jugador_sin_espectadores before insert on mercado_jugador
  for each row execute function mercado_sin_espectadores();

create or replace function invitacion_info(p_codigo text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare m miembros; l ligas; v_dentro boolean;
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  select * into m from miembros
   where (token_invitacion = p_codigo or codigo_acceso = upper(trim(p_codigo)))
     and ((estado = 'pendiente_registro' and perfil_id is null)
          or (estado in ('activo', 'pendiente_registro') and perfil_id is not null and perfil_id <> auth.uid()
              and es_cuenta_enlace(perfil_id)))
   limit 1;
  if found then
    select * into l from ligas where id = m.liga_id;
    return jsonb_build_object('tipo', 'ficha', 'liga_id', l.id, 'liga', l.nombre, 'nombre', nombre_miembro(m.id),
                              'fichas', '[]'::jsonb);
  end if;
  select * into l from ligas where codigo_invitacion = upper(trim(p_codigo));
  if not found then raise exception 'Código no válido'; end if;
  v_dentro := exists (select 1 from miembros where liga_id = l.id and perfil_id = auth.uid() and estado = 'activo');
  return jsonb_build_object(
    'tipo', 'liga', 'liga_id', l.id, 'liga', l.nombre, 'ya_dentro', v_dentro,
    -- 0102: ¿se puede entrar como espectador (solo Fantasy)? y si hay que esperar a que el admin acepte
    'espectadores', l.espectadores_permitidos and l.fantasy_activo
                    and (select count(*) from miembros x where x.liga_id = l.id and x.espectador
                          and x.estado in ('activo', 'solicitud')) < l.espectadores_max,
    'espectadores_aprobacion', l.espectadores_aprobacion,
    'fichas', coalesce((select jsonb_agg(jsonb_build_object('miembro_id', x.id, 'nombre', x.nombre_provisional)
                                         order by lower(x.nombre_provisional))
                          from miembros x
                         where x.liga_id = l.id and x.estado = 'pendiente_registro' and x.perfil_id is null
                           and coalesce(trim(x.nombre_provisional), '') <> ''), '[]'));
end $$;

create or replace function unirse_espectador(p_codigo text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l ligas; v_estado text; v_id uuid; v_prev miembros;
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  if not exists (select 1 from perfiles where id = auth.uid()) then
    raise exception 'Completa tu perfil antes de unirte a una liga';
  end if;
  select * into l from ligas where codigo_invitacion = upper(trim(p_codigo));
  if not found then raise exception 'Código no válido'; end if;
  if not (l.espectadores_permitidos and l.fantasy_activo) then raise exception 'Esta liga no admite espectadores'; end if;
  select * into v_prev from miembros where liga_id = l.id and perfil_id = auth.uid();
  if found and v_prev.estado in ('expulsado', 'rechazado') then raise exception 'No puedes volver a esta liga'; end if;
  if found and v_prev.estado in ('activo', 'solicitud') then raise exception 'Ya estás en esta liga'; end if;
  if (select count(*) from miembros where liga_id = l.id and espectador and estado in ('activo', 'solicitud')) >= l.espectadores_max then
    raise exception 'La liga ya tiene todos los espectadores que admite';
  end if;
  v_estado := case when l.espectadores_aprobacion then 'solicitud' else 'activo' end;
  insert into miembros (liga_id, perfil_id, estado, espectador) values (l.id, auth.uid(), v_estado::estado_miembro, true)
  on conflict (liga_id, perfil_id) do update set estado = excluded.estado, espectador = true, unido_en = now()
  returning id into v_id;
  -- Fuera del mercado (por si ya estaba de antes)
  delete from mercado_jugador m where m.miembro_id = v_id
     and not exists (select 1 from plantillas p where p.jugador_id = v_id);
  return jsonb_build_object('liga_id', l.id, 'estado', v_estado);
end $$;
grant execute on function unirse_espectador(text) to authenticated;

-- Admin: pasar a alguien a espectador o devolverlo a jugador
create or replace function cambiar_espectador(p_miembro uuid, p_espectador boolean) returns void
language plpgsql security definer set search_path = public as $$
declare m miembros; v_precio numeric;
begin
  select * into m from miembros where id = p_miembro;
  if not found then raise exception 'Jugador no encontrado'; end if;
  perform exigir_admin(m.liga_id);
  if m.espectador = p_espectador then return; end if;
  update miembros set espectador = p_espectador where id = p_miembro;
  if p_espectador then
    -- Sale de los próximos partidos y del mercado (si nadie lo tiene fichado)
    delete from convocatorias c using partidos p
     where c.partido_id = p.id and c.miembro_id = p_miembro and p.estado in ('abierto', 'completo');
    delete from mercado_jugador where miembro_id = p_miembro
       and not exists (select 1 from plantillas pl where pl.jugador_id = p_miembro);
  elsif exists (select 1 from encuestas_valoracion where liga_id = m.liga_id and sujeto_id is null and estado = 'cerrada')
        and not exists (select 1 from mercado_jugador where miembro_id = p_miembro) then
    v_precio := redondear_005(precio_base(m.liga_id, 50));
    insert into mercado_jugador (liga_id, miembro_id, precio, rating, no_habitual)
    values (m.liga_id, p_miembro, v_precio, 50, m.rango = 'invitado');
    insert into historial_precios (liga_id, miembro_id, precio, rating) values (m.liga_id, p_miembro, v_precio, 50);
  end if;
end $$;
grant execute on function cambiar_espectador(uuid, boolean) to authenticated;
