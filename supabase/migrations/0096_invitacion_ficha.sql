-- 0096:
--  · Ligas nuevas sin Fantasy: se activa en las opciones al crearla o después, en Ajustes.
--  · Invitación: quien entra con el enlace/código de la LIGA puede decir «soy este» y quedarse con la ficha que el
--    admin creó a mano (sus partidos, pagos y estadísticas), en vez de salir duplicado. Si ya estaba duplicado,
--    se fusionan las dos fichas.
--  · Enlace PERSONAL: también vale si esa ficha se abrió antes sin cuenta (cuenta de enlace) y ahora entra con su
--    cuenta de verdad.

alter table ligas alter column fantasy_activo set default false;

-- ¿Qué es este código y qué fichas sin cuenta tiene la liga? (para preguntar «¿ya estás en la lista?»)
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
    'fichas', coalesce((select jsonb_agg(jsonb_build_object('miembro_id', x.id, 'nombre', x.nombre_provisional)
                                         order by lower(x.nombre_provisional))
                          from miembros x
                         where x.liga_id = l.id and x.estado = 'pendiente_registro' and x.perfil_id is null
                           and coalesce(trim(x.nombre_provisional), '') <> ''), '[]'));
end $$;

-- Entrar en la liga (con su código) quedándose con una ficha creada a mano.
create or replace function unirse_ficha(p_codigo text, p_ficha uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare l ligas; m miembros; v_yo miembros;
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  if not exists (select 1 from perfiles where id = auth.uid()) then
    raise exception 'Completa tu perfil antes de unirte a una liga';
  end if;
  select * into l from ligas where codigo_invitacion = upper(trim(p_codigo));
  if not found then raise exception 'Código no válido'; end if;
  select * into m from miembros where id = p_ficha and liga_id = l.id and estado = 'pendiente_registro' and perfil_id is null
     for update;
  if not found then raise exception 'Ese jugador ya tiene cuenta. Elige otro o entra como nuevo.'; end if;
  select * into v_yo from miembros where liga_id = l.id and perfil_id = auth.uid();
  if found then
    if v_yo.estado in ('expulsado', 'rechazado') then raise exception 'No puedes volver a esta liga'; end if;
    -- Ya estaba (duplicado): lo suyo pasa a la ficha creada a mano
    perform _fusionar_miembros(m.id, v_yo.id);
    if v_yo.rol = 'admin' then update miembros set rol = 'admin' where id = m.id; end if;
  end if;
  update miembros set perfil_id = auth.uid(), estado = 'activo', token_invitacion = null, unido_en = coalesce(unido_en, now())
   where id = m.id;
  return l.id;
end $$;
revoke execute on function invitacion_info(text), unirse_ficha(text, uuid) from anon;

-- Enlace personal: además de fichas sin cuenta, las que solo se habían abierto con una cuenta de enlace
create or replace function unirse(p_codigo text) returns uuid
language plpgsql security definer set search_path = public as $$
declare m miembros; l ligas; v_yo uuid;
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  if not exists (select 1 from perfiles where id = auth.uid()) then
    raise exception 'Completa tu perfil antes de unirte a una liga';
  end if;

  select * into m from miembros
   where (token_invitacion = p_codigo or codigo_acceso = upper(trim(p_codigo)))
     and ((estado = 'pendiente_registro' and perfil_id is null)
          or (estado in ('activo', 'pendiente_registro') and perfil_id is not null and perfil_id <> auth.uid()
              and es_cuenta_enlace(perfil_id) and not es_cuenta_enlace(auth.uid())))
   limit 1;
  if found then
    select id into v_yo from miembros where liga_id = m.liga_id and perfil_id = auth.uid();
    if v_yo is not null then
      if exists (select 1 from miembros where id = v_yo and estado in ('expulsado', 'rechazado')) then
        raise exception 'No puedes volver a esta liga';
      end if;
      perform _fusionar_miembros(m.id, v_yo);
    end if;
    update miembros set perfil_id = auth.uid(), estado = 'activo', token_invitacion = null, unido_en = coalesce(unido_en, now())
     where id = m.id;
    return m.liga_id;
  end if;

  select * into l from ligas where codigo_invitacion = upper(trim(p_codigo));
  if not found then raise exception 'Código no válido'; end if;
  if exists (select 1 from miembros where liga_id = l.id and perfil_id = auth.uid()
               and estado in ('expulsado', 'rechazado')) then
    raise exception 'No puedes volver a esta liga';
  end if;
  insert into miembros (liga_id, perfil_id, estado) values (l.id, auth.uid(), 'activo')
  on conflict (liga_id, perfil_id) do update set estado = 'activo', unido_en = now()
   where miembros.estado in ('abandonado', 'solicitud');
  return l.id;
end $$;
