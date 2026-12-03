-- 0091 · Fijo de baja: se elige quién ocupa su plaza de fijo mientras dure la baja (se apunta solo como fijo
-- en esos partidos). Y nunca puede haber más fijos que plazas de fijo.
alter table ausencias add column if not exists sustituto_id uuid references miembros(id) on delete set null;

/** ¿Este miembro cubre la plaza de un fijo de baja en esa fecha? */
create or replace function actua_de_fijo(p_miembro uuid, p_cuando timestamptz) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from ausencias a join miembros f on f.id = a.miembro_id
     where a.sustituto_id = p_miembro and f.rango = 'fijo' and f.estado in ('activo', 'pendiente_registro')
       and (p_cuando at time zone 'Europe/Madrid')::date between a.desde and coalesce(a.hasta, 'infinity'::date))
$$;

/** El admin elige (o quita, con null) quién ocupa la plaza de fijo de un jugador de baja. */
create or replace function sustituto_baja(p_ausencia uuid, p_sustituto uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a ausencias; f miembros; s miembros; v_antes uuid;
begin
  select * into a from ausencias where id = p_ausencia for update;
  if not found then raise exception 'Baja no encontrada'; end if;
  perform exigir_admin(a.liga_id);
  select * into f from miembros where id = a.miembro_id;
  if f.rango <> 'fijo' then raise exception 'Solo los fijos tienen plaza que cubrir'; end if;
  if p_sustituto is not null then
    select * into s from miembros where id = p_sustituto and liga_id = a.liga_id and estado in ('activo', 'pendiente_registro');
    if not found then raise exception 'Jugador no válido'; end if;
    if s.rango = 'fijo' then raise exception '% ya es fijo', nombre_miembro(s.id); end if;
    if p_sustituto = a.miembro_id then raise exception 'No puede cubrirse a sí mismo'; end if;
    if exists (select 1 from ausencias x where x.sustituto_id = p_sustituto and x.id <> p_ausencia
                  and x.desde <= coalesce(a.hasta, 'infinity'::date) and coalesce(x.hasta, 'infinity'::date) >= a.desde) then
      raise exception '% ya cubre a otro fijo en esas fechas', nombre_miembro(s.id);
    end if;
  end if;
  v_antes := a.sustituto_id;
  update ausencias set sustituto_id = p_sustituto where id = p_ausencia;
  -- El anterior deja de estar apuntado de oficio en los próximos partidos que no haya confirmado
  if v_antes is not null and v_antes is distinct from p_sustituto then
    delete from convocatorias c using partidos p
     where p.id = c.partido_id and c.miembro_id = v_antes and c.estado = 'pendiente' and p.fecha_hora > now()
       and not actua_de_fijo(v_antes, p.fecha_hora);
    update convocatorias c set rango = (select rango from miembros where id = v_antes)
      from partidos p where p.id = c.partido_id and c.miembro_id = v_antes and p.fecha_hora > now()
       and not actua_de_fijo(v_antes, p.fecha_hora);
  end if;
  -- El nuevo: como fijo en los próximos partidos de la baja
  if p_sustituto is not null then
    update convocatorias c set rango = 'fijo'
      from partidos p where p.id = c.partido_id and c.miembro_id = p_sustituto and p.fecha_hora > now()
       and actua_de_fijo(p_sustituto, p.fecha_hora);
    perform inscribir_fijos(p.id) from partidos p
     where p.liga_id = a.liga_id and p.estado in ('abierto', 'completo') and p.fecha_hora > now();
  end if;
end $$;
revoke all on function sustituto_baja(uuid, uuid), actua_de_fijo(uuid, timestamptz) from public, anon;
grant execute on function sustituto_baja(uuid, uuid) to authenticated;

-- Cuando acaba (o se borra) la baja, quien la cubría deja de estar apuntado de oficio
create or replace function tras_baja_sustituto() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.sustituto_id is not null then
    delete from convocatorias c using partidos p
     where p.id = c.partido_id and c.miembro_id = old.sustituto_id and c.estado = 'pendiente' and p.fecha_hora > now()
       and not actua_de_fijo(old.sustituto_id, p.fecha_hora);
    update convocatorias c set rango = (select rango from miembros where id = old.sustituto_id)
      from partidos p where p.id = c.partido_id and c.miembro_id = old.sustituto_id and p.fecha_hora > now()
       and not actua_de_fijo(old.sustituto_id, p.fecha_hora);
  end if;
  return null;
end $$;
drop trigger if exists t_baja_sustituto on ausencias;
create trigger t_baja_sustituto after update of hasta, desde or delete on ausencias
  for each row execute function tras_baja_sustituto();

create or replace function inscribir_fijos(p_partido uuid) returns int
language plpgsql security definer set search_path = public as $$
declare k int;
begin
  insert into convocatorias (partido_id, miembro_id, estado)
  select p.id, m.id, 'pendiente'
    from partidos p join ligas l on l.id = p.liga_id join miembros m on m.liga_id = p.liga_id
   where p.id = p_partido and p.estado in ('abierto', 'completo') and p.fecha_hora > now()
     and l.modo_convocatoria in ('apertura', 'clasica')
     and m.estado in ('activo', 'pendiente_registro')
     and ((m.rango = 'fijo' and not esta_de_baja(m.id, p.fecha_hora))
          or actua_de_fijo(m.id, p.fecha_hora))   -- 0091: quien cubre a un fijo de baja
   order by m.unido_en, m.id
  on conflict (partido_id, miembro_id) do nothing;
  get diagnostics k = row_count;
  return k;
end $$;

create or replace function gestionar_cupo() returns trigger
language plpgsql security definer set search_path = public as $$
declare p partidos; v_admin boolean; v_abre timestamptz; v_ocupa_antes boolean; v_ocupa boolean;
begin
  select * into p from partidos where id = new.partido_id for update;   -- serializa altas simultáneas
  v_admin := auth.uid() is null or es_admin(p.liga_id);                 -- null = servidor / tareas internas

  if not v_admin then
    if p.estado not in ('abierto', 'completo', 'equipos_hechos') then
      raise exception 'La convocatoria de este partido ya está cerrada';
    end if;
    if new.estado <> 'baja' then
      v_abre := convocatoria_abre_para(p.id, new.miembro_id);
      if v_abre is not null and v_abre > now() then
        raise exception 'Podrás apuntarte a partir del %', fecha_corta(v_abre);
      end if;
    end if;
    if tg_op = 'UPDATE' and (new.equipo is distinct from old.equipo or new.capitan is distinct from old.capitan)
       and not es_capitan(p.id) then
      raise exception 'Solo el administrador o los capitanes pueden cambiar los equipos';
    end if;
    if tg_op = 'INSERT' then new.equipo := null; new.capitan := false; end if;
    -- «pendiente» lo pone solo la app (fijos apuntados solos)
    if new.estado = 'pendiente' and (tg_op = 'INSERT' or old.estado <> 'pendiente') then new.estado := 'confirmado'; end if;
  end if;

  if tg_op = 'INSERT' then
    -- 0091: quien cubre la plaza de un fijo de baja cuenta como fijo en ese partido
    new.rango := case when actua_de_fijo(new.miembro_id, p.fecha_hora) then 'fijo'::rango_jugador
                      else (select rango from miembros where id = new.miembro_id) end;
  end if;

  v_ocupa := new.estado in ('confirmado', 'pendiente', 'duda');
  v_ocupa_antes := tg_op = 'UPDATE' and old.estado in ('confirmado', 'pendiente', 'duda');

  if tg_op = 'UPDATE' and old.estado in ('baja', 'espera') and new.estado in ('espera', 'confirmado', 'duda') then
    if old.estado = 'baja' then new.inscrito_en := clock_timestamp(); end if;   -- volver = al final de la cola
  end if;

  if v_ocupa and not v_ocupa_antes and plazas_ocupadas(p.id, new.miembro_id) >= p.plazas then
    new.estado := 'espera';
  end if;

  if new.estado not in ('confirmado', 'pendiente', 'duda') then new.equipo := null; new.capitan := false; end if;
  return new;
end $$;

create or replace function rellenar_plazas(p_partido uuid) returns int
language plpgsql security definer set search_path = public as $$
declare p partidos; v_fijos_primero boolean; c record; k int := 0;
begin
  select * into p from partidos where id = p_partido;
  if p.estado not in ('abierto', 'completo', 'equipos_hechos') then return 0; end if;
  select modo_convocatoria not in ('libre', 'minimo') into v_fijos_primero from ligas where id = p.liga_id;
  loop
    exit when plazas_ocupadas(p_partido) >= p.plazas;
    select cv.miembro_id into c from convocatorias cv join miembros m on m.id = cv.miembro_id
     where cv.partido_id = p_partido and cv.estado = 'espera'
     order by (v_fijos_primero and (m.rango = 'fijo' or actua_de_fijo(m.id, p.fecha_hora))) desc, cv.inscrito_en, cv.miembro_id limit 1;
    exit when not found;
    update convocatorias set estado = 'confirmado' where partido_id = p_partido and miembro_id = c.miembro_id;
    k := k + 1;
    exit when k > 50;
  end loop;
  return k;
end $$;

create or replace function cambiar_rango(p_miembro uuid, p_rango text) returns void
language plpgsql security definer set search_path = public as $$
declare m miembros; v_r rango_jugador; v_plazas int; v_fijos int;
begin
  select * into m from miembros where id = p_miembro;
  if not found then raise exception 'Miembro no encontrado'; end if;
  perform exigir_admin(m.liga_id);
  if m.estado not in ('activo', 'pendiente_registro') then
    raise exception 'Solo se cambia el rango de jugadores activos o pre-creados';
  end if;
  begin
    v_r := lower(trim(p_rango))::rango_jugador;
  exception when invalid_text_representation then
    raise exception 'Rango no válido: usa fijo, reserva o invitado';
  end;
  if v_r = m.rango then return; end if;
  -- 0091: nunca más fijos que plazas de fijo
  if v_r = 'fijo' then
    select coalesce(l.plazas_fijas, l.plazas) into v_plazas from ligas l where l.id = m.liga_id;
    select count(*) into v_fijos from miembros
     where liga_id = m.liga_id and rango = 'fijo' and estado in ('activo', 'pendiente_registro');
    if v_plazas is not null and v_fijos >= v_plazas then
      raise exception 'Ya hay % fijos para % plazas de fijo. Pasa antes a otro a reserva o, si es por una lesión, elige quién cubre su plaza en la baja del fijo.', v_fijos, v_plazas;
    end if;
  end if;

  update miembros set rango = v_r where id = p_miembro;
  perform refrescar_no_habitual(p_miembro);

  -- Nuevo fijo: dentro de los próximos partidos (si no cabe, primero de la espera)
  if v_r = 'fijo' then
    insert into convocatorias (partido_id, miembro_id, estado)
    select p.id, p_miembro, 'confirmado'
      from partidos p
     where p.liga_id = m.liga_id and p.estado in ('abierto', 'completo') and p.fecha_hora > now()
     order by p.fecha_hora
    on conflict (partido_id, miembro_id) do nothing;
  end if;
end $$;
