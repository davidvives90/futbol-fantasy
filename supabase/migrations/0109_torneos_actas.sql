-- 0109 · Torneos: acta por jugador y sanciones
--  · En cada partido, por jugador: goles, asistencias, amarillas, roja, portero y MVP.
--    Tarjetas y MVP solo los apunta el árbitro, un juez o la organización (el delegado, goles y portero).
--  · Sanciones automáticas: una roja (o dos amarillas en un partido) = N partidos; cada X amarillas acumuladas = 1.
--  · Rankings: MVP, portería menos batida, tarjetas y sancionados.

alter table torneo_goles add column if not exists amarillas smallint not null default 0 check (amarillas between 0 and 2);
alter table torneo_goles add column if not exists roja boolean not null default false;
alter table torneo_goles add column if not exists mvp boolean not null default false;
alter table torneo_goles add column if not exists portero boolean not null default false;

alter table torneos add column if not exists sancion_roja smallint not null default 1 check (sancion_roja between 0 and 10);
alter table torneos add column if not exists amarillas_ciclo smallint not null default 3 check (amarillas_ciclo between 0 and 10);

create or replace function torneo_editar(p_torneo uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform exigir_organizador(p_torneo);
  update torneos set
    nombre = coalesce(trim(p ->> 'nombre'), nombre),
    estado = coalesce(p ->> 'estado', estado),
    inscripcion_hasta = case when p ? 'inscripcion_hasta' then (p ->> 'inscripcion_hasta')::date else inscripcion_hasta end,
    cuota_equipo = coalesce((p ->> 'cuota_equipo')::numeric, cuota_equipo),
    sancion_roja = coalesce((p ->> 'sancion_roja')::smallint, sancion_roja),
    amarillas_ciclo = coalesce((p ->> 'amarillas_ciclo')::smallint, amarillas_ciclo)
   where id = p_torneo;
end $$;

-- Clave de un jugador en el torneo: su miembro, o su nombre si es de un equipo suelto
create or replace function _torneo_clave_jugador(p_miembro uuid, p_nombre text) returns text
language sql immutable set search_path = '' as $$
  select coalesce(p_miembro::text, lower(trim(p_nombre)))
$$;

-- Acta de un equipo en un partido (sustituye la anterior).
-- p_filas: [{miembro_id?, nombre, goles, asistencias, amarillas, roja, mvp, portero}]
create or replace function torneo_guardar_goles(p_partido uuid, p_equipo uuid, p_filas jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare f jsonb; e torneo_equipos; v_m uuid; v_juez boolean; v_viejo jsonb; v_old jsonb; v_am smallint; v_roja boolean; v_mvp boolean;
        v_nombre text; v_tj int; p torneo_partidos;
begin
  if not _torneo_puede_goles(p_partido, p_equipo) then raise exception 'Solo el árbitro, la organización o el delegado del equipo'; end if;
  v_juez := _torneo_es_juez(p_partido);
  select * into e from torneo_equipos where id = p_equipo;
  select * into p from torneo_partidos where id = p_partido;
  select coalesce(jsonb_object_agg(k, jsonb_build_object('am', am, 'roja', roja, 'mvp', mvp)), '{}') into v_viejo
    from (select _torneo_clave_jugador(miembro_id, nombre) k, max(amarillas) am, bool_or(roja) roja, bool_or(mvp) mvp
            from torneo_goles where partido_id = p_partido and equipo_id = p_equipo group by 1) x;
  delete from torneo_goles where partido_id = p_partido and equipo_id = p_equipo;
  for f in select * from jsonb_array_elements(coalesce(p_filas, '[]')) loop
    v_m := nullif(f ->> 'miembro_id', '')::uuid;
    if v_m is not null and not exists (select 1 from miembros where id = v_m and liga_id = e.liga_id) then
      v_m := null;
    end if;
    v_nombre := left(trim(coalesce(case when v_m is not null then nombre_miembro(v_m) end, f ->> 'nombre')), 40);
    if v_juez then
      v_am := least(greatest(coalesce((f ->> 'amarillas')::smallint, 0), 0), 2)::smallint;
      v_roja := coalesce((f ->> 'roja')::boolean, false);
      v_mvp := coalesce((f ->> 'mvp')::boolean, false);
    else
      v_old := v_viejo -> _torneo_clave_jugador(v_m, v_nombre);
      v_am := coalesce((v_old ->> 'am')::smallint, 0); v_roja := coalesce((v_old ->> 'roja')::boolean, false);
      v_mvp := coalesce((v_old ->> 'mvp')::boolean, false);
    end if;
    if coalesce((f ->> 'goles')::int, 0) + coalesce((f ->> 'asistencias')::int, 0) + v_am > 0
       or v_roja or v_mvp or coalesce((f ->> 'portero')::boolean, false) then
      insert into torneo_goles (partido_id, equipo_id, miembro_id, nombre, goles, asistencias, amarillas, roja, mvp, portero)
      values (p_partido, p_equipo, v_m, v_nombre,
              coalesce((f ->> 'goles')::smallint, 0), coalesce((f ->> 'asistencias')::smallint, 0),
              v_am, v_roja, v_mvp, coalesce((f ->> 'portero')::boolean, false));
    end if;
  end loop;
  if v_juez then
    -- un solo MVP por partido
    if exists (select 1 from torneo_goles where partido_id = p_partido and equipo_id = p_equipo and mvp) then
      update torneo_goles set mvp = false where partido_id = p_partido and equipo_id <> p_equipo and mvp;
    end if;
    -- las tarjetas del acta cuentan para el juego limpio del equipo
    select coalesce(sum(amarillas + case when roja then 2 else 0 end), 0) into v_tj
      from torneo_goles where partido_id = p_partido and equipo_id = p_equipo;
    if v_tj > 0 then
      if p.local = p_equipo then update torneo_partidos set tarjetas_local = v_tj where id = p_partido;
      else update torneo_partidos set tarjetas_visitante = v_tj where id = p_partido; end if;
    end if;
  end if;
end $$;

-- Sanciones pendientes de cada jugador: recorre los partidos jugados de su equipo en orden.
create or replace function _torneo_sanciones(p_torneo uuid)
returns table (equipo_id uuid, clave text, nombre text, pendientes int, motivo text)
language plpgsql stable security definer set search_path = public as $$
declare t torneos; j record; pa record; v_pend int; v_am int; v_motivo text; v_g record;
begin
  select * into t from torneos where id = p_torneo;
  for j in select distinct g.equipo_id eq, _torneo_clave_jugador(g.miembro_id, g.nombre) k
             from torneo_goles g join torneo_partidos p on p.id = g.partido_id
            where p.torneo_id = p_torneo and (g.amarillas > 0 or g.roja) loop
    v_pend := 0; v_am := 0; v_motivo := null;
    for pa in select p.id from torneo_partidos p
               where p.torneo_id = p_torneo and p.goles_local is not null and j.eq in (p.local, p.visitante)
               order by p.fecha_hora nulls last, p.jornada, p.vuelta loop
      if v_pend > 0 then v_pend := v_pend - 1; end if;
      select coalesce(max(x.amarillas), 0) am, coalesce(bool_or(x.roja), false) roja into v_g
        from torneo_goles x where x.partido_id = pa.id and x.equipo_id = j.eq and _torneo_clave_jugador(x.miembro_id, x.nombre) = j.k;
      if v_g.roja or v_g.am >= 2 then
        v_pend := v_pend + t.sancion_roja; v_motivo := case when v_g.roja then 'roja' else 'doble_amarilla' end;
      elsif v_g.am > 0 then
        v_am := v_am + v_g.am;
        if t.amarillas_ciclo > 0 and v_am >= t.amarillas_ciclo then
          v_pend := v_pend + 1; v_am := v_am - t.amarillas_ciclo; v_motivo := 'amarillas';
        end if;
      end if;
    end loop;
    if v_pend > 0 then
      equipo_id := j.eq; clave := j.k; pendientes := v_pend; motivo := v_motivo;
      select max(x.nombre) into nombre from torneo_goles x join torneo_partidos p on p.id = x.partido_id
       where p.torneo_id = p_torneo and x.equipo_id = j.eq and _torneo_clave_jugador(x.miembro_id, x.nombre) = j.k;
      return next;
    end if;
  end loop;
end $$;

-- Ranking de jugadores: goles, asistencias, tarjetas, MVP, portería y sanción pendiente
create or replace function torneo_jugadores(p_torneo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not es_de_torneo(p_torneo) then raise exception 'Torneo no encontrado'; end if;
  return coalesce((
    with s as (select * from _torneo_sanciones(p_torneo))
    select jsonb_agg(jsonb_build_object('nombre', x.nombre, 'equipo', x.equipo, 'equipo_id', x.equipo_id,
                                        'goles', x.g, 'asistencias', x.a, 'partidos', x.pj,
                                        'amarillas', x.am, 'rojas', x.ro, 'mvp', x.mvp,
                                        'porteria_pj', x.ppj, 'porteria_gc', x.pgc,
                                        'sancion', coalesce(s.pendientes, 0), 'sancion_motivo', s.motivo)
                     order by x.g desc, x.a desc, x.nombre)
      from (select max(g.nombre) nombre, e.nombre equipo, e.id equipo_id, _torneo_clave_jugador(g.miembro_id, g.nombre) k,
                   sum(g.goles) g, sum(g.asistencias) a, count(distinct g.partido_id) pj,
                   sum(g.amarillas) am, count(*) filter (where g.roja or g.amarillas >= 2) ro,
                   count(*) filter (where g.mvp) mvp,
                   count(*) filter (where g.portero and p.goles_local is not null) ppj,
                   coalesce(sum(case when g.portero and p.goles_local is not null
                                     then case when p.local = e.id then p.goles_visitante else p.goles_local end end), 0) pgc
              from torneo_goles g join torneo_equipos e on e.id = g.equipo_id
              join torneo_partidos p on p.id = g.partido_id
             where p.torneo_id = p_torneo
             group by e.id, e.nombre, _torneo_clave_jugador(g.miembro_id, g.nombre)) x
      left join s on s.equipo_id = x.equipo_id and s.clave = x.k), '[]');
end $$;

-- Acta de un partido (con lo nuevo) y los sancionados de los dos equipos
create or replace function torneo_goles_partido(p_partido uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p torneo_partidos;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found or not es_de_torneo(p.torneo_id) then raise exception 'Partido no encontrado'; end if;
  return jsonb_build_object(
    'filas', coalesce((select jsonb_agg(jsonb_build_object('equipo_id', equipo_id, 'miembro_id', miembro_id, 'nombre', nombre,
                          'goles', goles, 'asistencias', asistencias, 'amarillas', amarillas, 'roja', roja, 'mvp', mvp,
                          'portero', portero) order by mvp desc, goles desc, nombre)
                         from torneo_goles where partido_id = p_partido), '[]'),
    'sancionados', case when p.goles_local is null then coalesce((
                     select jsonb_agg(jsonb_build_object('equipo_id', s.equipo_id, 'nombre', s.nombre, 'pendientes', s.pendientes,
                                                         'motivo', s.motivo))
                       from _torneo_sanciones(p.torneo_id) s where s.equipo_id in (p.local, p.visitante)), '[]') else '[]' end,
    'puedo_local', _torneo_puede_goles(p_partido, p.local),
    'puedo_visitante', _torneo_puede_goles(p_partido, p.visitante),
    'juez', _torneo_es_juez(p_partido));
end $$;

revoke execute on function _torneo_sanciones(uuid) from public, anon, authenticated;
revoke execute on function _torneo_clave_jugador(uuid, text) from public, anon, authenticated;
