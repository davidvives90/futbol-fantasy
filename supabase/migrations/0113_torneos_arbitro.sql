-- 0113 · Torneos: los sancionados no juegan, y modo árbitro en directo (móvil y reloj) en todos los deportes
--  · Un jugador sancionado no puede salir en el acta, decir «Voy» ni aparecer en el modo árbitro mientras dure la sanción.
--    Si ya había dicho «Voy», pasa a «No voy» y se le avisa.
--  · arbitro_datos / arbitro_anotar / arbitro_enviar / arbitro_puedo / arbitro_mis_partidos aceptan también partidos de
--    torneo: el móvil y el reloj usan las mismas llamadas para liga y torneo.
--  · Además de lo que puntúa, en torneo se apuntan amarillas, rojas (o expulsiones), portero y MVP.

-- ───────────── Sanciones ─────────────
-- Sin p_antes_de: las que quedan por cumplir ahora mismo (tras los partidos jugados).
-- Con p_antes_de: quién no puede jugar ESE partido (cuenta como cumplidos los que el equipo juega antes).
drop function if exists _torneo_sanciones(uuid);
create or replace function _torneo_sanciones(p_torneo uuid, p_antes_de uuid)
returns table (equipo_id uuid, clave text, nombre text, pendientes int, motivo text)
language plpgsql stable security definer set search_path = public as $$
declare t torneos; j record; pa record; v_pend int; v_am int; v_motivo text; v_g record; ref torneo_partidos;
begin
  select * into t from torneos where id = p_torneo;
  if p_antes_de is not null then select * into ref from torneo_partidos where id = p_antes_de; end if;
  for j in select distinct g.equipo_id eq, _torneo_clave_jugador(g.miembro_id, g.nombre) k
             from torneo_goles g join torneo_partidos p on p.id = g.partido_id
            where p.torneo_id = p_torneo and (g.amarillas > 0 or g.roja)
              and (p_antes_de is null or g.equipo_id in (ref.local, ref.visitante)) loop
    v_pend := 0; v_am := 0; v_motivo := null;
    for pa in select p.id from torneo_partidos p
               where p.torneo_id = p_torneo and j.eq in (p.local, p.visitante)
                 and (p.goles_local is not null or p_antes_de is not null)
               order by p.fecha_hora nulls last, p.jornada, p.vuelta, p.id loop
      exit when pa.id = p_antes_de;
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

-- Tras guardar un acta: el «Voy» de un sancionado pasa a «No voy» y se avisa (una vez por acta) a los que tienen cuenta
create or replace function _torneo_aplicar_sanciones(p_torneo uuid, p_partido uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s record; v_perfil uuid; k int;
begin
  update torneo_asistencia a set va = false
    from torneo_partidos p
   where p.id = a.partido_id and p.torneo_id = p_torneo and p.goles_local is null and a.va
     and exists (select 1 from _torneo_sanciones(p_torneo, p.id) x where x.equipo_id = a.equipo_id and x.clave = a.miembro_id::text);
  for s in select x.*, m.perfil_id from _torneo_sanciones(p_torneo, null) x join miembros m on m.id::text = x.clave
            where m.perfil_id is not null
              and exists (select 1 from torneo_goles g where g.partido_id = p_partido and g.miembro_id = m.id
                             and (g.amarillas > 0 or g.roja)) loop
    insert into torneo_avisos_enviados (torneo_id, clave) values (p_torneo, 'sancion:' || p_partido || ':' || s.clave)
    on conflict do nothing;
    get diagnostics k = row_count;
    if k > 0 then
      perform _torneo_avisar(p_torneo, array[s.perfil_id], 'Estás sancionado en ' || (select nombre from torneos where id = p_torneo),
        case when s.pendientes = 1 then 'No puedes jugar el próximo partido' else 'No puedes jugar los próximos ' || s.pendientes || ' partidos' end);
    end if;
  end loop;
end $$;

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
      -- 0113: un sancionado no puede salir en el acta mientras dure la sanción
      if exists (select 1 from _torneo_sanciones(e.torneo_id, p_partido) s
                  where s.equipo_id = p_equipo and s.clave = _torneo_clave_jugador(v_m, v_nombre)) then
        raise exception '% está sancionado y no puede jugar este partido', v_nombre;
      end if;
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
    perform _torneo_aplicar_sanciones(e.torneo_id, p_partido);
  end if;
end $$;

create or replace function torneo_jugadores(p_torneo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not es_de_torneo(p_torneo) then raise exception 'Torneo no encontrado'; end if;
  return coalesce((
    with s as (select * from _torneo_sanciones(p_torneo, null))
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
    'sancionados', coalesce((select jsonb_agg(jsonb_build_object('equipo_id', s.equipo_id, 'clave', s.clave, 'nombre', s.nombre,
                               'pendientes', s.pendientes, 'motivo', s.motivo,
                               'yo', exists (select 1 from miembros m where m.id::text = s.clave and m.perfil_id = auth.uid())))
                               from _torneo_sanciones(p.torneo_id, p_partido) s where s.equipo_id in (p.local, p.visitante)), '[]'),
    'puedo_local', _torneo_puede_goles(p_partido, p.local),
    'puedo_visitante', _torneo_puede_goles(p_partido, p.visitante),
    'juez', _torneo_es_juez(p_partido));
end $$;

create or replace function torneo_responder(p_partido uuid, p_va boolean) returns void
language plpgsql security definer set search_path = public as $$
declare p torneo_partidos; v_eq uuid; v_m uuid;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  if p.goles_local is not null then raise exception 'Este partido ya se jugó'; end if;
  select e.id, m.id into v_eq, v_m from torneo_equipos e
    join miembros m on m.liga_id = e.liga_id and m.perfil_id = auth.uid() and m.estado = 'activo' and not m.espectador
   where e.id in (p.local, p.visitante) limit 1;
  if v_m is null then raise exception 'No juegas en ninguno de estos equipos'; end if;
  if p_va and exists (select 1 from _torneo_sanciones(p.torneo_id, p_partido) s where s.equipo_id = v_eq and s.clave = v_m::text) then
    raise exception 'Estás sancionado: no puedes jugar este partido';
  end if;
  insert into torneo_asistencia (partido_id, equipo_id, miembro_id, va) values (p_partido, v_eq, v_m, p_va)
  on conflict (partido_id, miembro_id) do update set va = excluded.va;
end $$;

create or replace function partidos_torneo_liga(p_liga uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_m uuid;
begin
  select id into v_m from miembros where liga_id = p_liga and perfil_id = auth.uid() and estado = 'activo';
  if v_m is null then return '[]'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', p.id, 'torneo_id', t.id, 'torneo', t.nombre, 'fecha_hora', p.fecha_hora, 'campo', p.campo,
             'fase', p.fase, 'ronda', p.ronda, 'jornada', p.jornada,
             'equipo', e.id, 'rival', (select nombre from torneo_equipos where id = case when p.local = e.id then p.visitante else p.local end),
             'local', p.local = e.id,
             'sancion', (select jsonb_build_object('pendientes', s.pendientes, 'motivo', s.motivo)
                           from _torneo_sanciones(t.id, p.id) s where s.equipo_id = e.id and s.clave = v_m::text),
             'mi', (select va from torneo_asistencia where partido_id = p.id and miembro_id = v_m),
             'van', (select count(*) from torneo_asistencia where partido_id = p.id and equipo_id = e.id and va),
             'no_van', (select count(*) from torneo_asistencia where partido_id = p.id and equipo_id = e.id and not va))
             order by p.fecha_hora nulls last)
      from torneo_equipos e join torneos t on t.id = e.torneo_id
      join torneo_partidos p on p.torneo_id = t.id and e.id in (p.local, p.visitante)
     where e.liga_id = p_liga and e.estado = 'inscrito' and t.estado <> 'terminado' and p.goles_local is null
       and (p.fecha_hora is null or p.fecha_hora > now() - interval '3 hours')
       and (p.fecha_hora is null or p.fecha_hora < now() + interval '21 days')), '[]');
end $$;

-- ───────────── Modo árbitro ─────────────
-- Un jugador se identifica por su miembro (uuid) o, en equipos sueltos, por «n:Nombre».
create table if not exists torneo_arbitro_eventos (
  id             uuid primary key,
  partido_id     uuid not null references torneo_partidos(id) on delete cascade,
  equipo         smallint not null check (equipo in (1, 2)),   -- 1 = local, 2 = visitante
  tipo           text not null check (tipo in ('gol', 'autogol', 'jugada', 'set')),
  jugada         text,
  valor          smallint not null default 1,
  autor          text,
  asistente      text,
  minuto         smallint,
  borrado        boolean not null default false,
  creado_por     uuid references perfiles(id) on delete set null,
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
create index if not exists torneo_arbitro_eventos_partido on torneo_arbitro_eventos (partido_id);
alter table torneo_arbitro_eventos enable row level security;
revoke all on torneo_arbitro_eventos from anon, authenticated;

-- La ficha del deporte + lo propio de un torneo (ids con «_»): tarjetas, portero y MVP
create or replace function _torneo_reglas(p_deporte text) returns jsonb
language sql stable security definer set search_path = public as $$
  select d.ficha || jsonb_build_object('jugadas',
           coalesce((select jsonb_agg(j order by o) from jsonb_array_elements(coalesce(d.ficha -> 'jugadas', '[]')) with ordinality x(j, o)
                      where j ->> 'id' not in ('amarilla', 'tarjeta')), '[]')
           || case when d.id in ('futbol', 'balonmano', 'hockey', 'rugby', 'voleibol')
                   then '[{"id":"_amarilla","nombre":"Amarilla","marcador":0,"activa":true},{"id":"_roja","nombre":"Roja","marcador":0,"activa":true}]'::jsonb
                   else '[{"id":"_roja","nombre":"Expulsión","marcador":0,"activa":true}]'::jsonb end
           || case when d.ficha ->> 'portero' = 'true'
                   then '[{"id":"_portero","nombre":"Portero","marcador":0,"activa":true}]'::jsonb else '[]'::jsonb end)
    from deportes d where d.id = p_deporte
$$;

-- Plantilla de un equipo para el árbitro, sin los sancionados
create or replace function _torneo_plantilla_arbitro(p_partido uuid, p_equipo uuid)
returns table (id text, nombre text, dorsal smallint)
language sql stable security definer set search_path = public as $$
  with s as (select x.clave from torneo_partidos p, lateral _torneo_sanciones(p.torneo_id, p.id) x
              where p.id = p_partido and x.equipo_id = p_equipo)
  select m.id::text, nombre_miembro(m.id), pf.dorsal::smallint
    from torneo_equipos e join miembros m on m.liga_id = e.liga_id left join perfiles pf on pf.id = m.perfil_id
   where e.id = p_equipo and not m.espectador and m.estado in ('activo', 'pendiente_registro')
     and m.id::text not in (select clave from s)
  union
  select 'n:' || max(g.nombre), max(g.nombre), null::smallint
    from torneo_goles g
   where g.equipo_id = p_equipo and g.miembro_id is null and lower(trim(g.nombre)) not in (select clave from s)
   group by lower(trim(g.nombre))
$$;

create or replace function _torneo_arbitro_datos(p_partido uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p torneo_partidos; t torneos; ida torneo_partidos; v_decide boolean;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  if not _torneo_es_juez(p_partido) then raise exception 'No puedes arbitrar este partido'; end if;
  select * into t from torneos where id = p.torneo_id;
  -- ¿Este partido decide una eliminatoria? (único, o la vuelta: con lo que se trae de la ida)
  if p.fase in ('playoff', 'promocion') then
    if p.vuelta then
      select * into ida from torneo_partidos where torneo_id = p.torneo_id and fase = p.fase and ronda = p.ronda and llave = p.llave and not vuelta;
    end if;
    v_decide := p.vuelta or not exists (select 1 from torneo_partidos where torneo_id = p.torneo_id and fase = p.fase
                                          and ronda = p.ronda and llave = p.llave and vuelta);
  end if;
  return jsonb_build_object(
    'partido_id', p.id, 'liga', t.nombre, 'fecha', coalesce(p.fecha_hora, now()),
    'estado', case when p.goles_local is null then 'equipos_hechos' else 'post_partido' end,
    'oficial', true, 'torneo', true, 'torneo_id', t.id,
    'deporte', t.deporte, 'reglas', _torneo_reglas(t.deporte),
    'decide', coalesce(v_decide, false),
    'previo_local', coalesce(ida.goles_visitante, 0), 'previo_visitante', coalesce(ida.goles_local, 0),
    'equipaciones', jsonb_build_array(
        jsonb_build_object('nombre', (select nombre from torneo_equipos where id = p.local), 'color', '#F5F5F5'),
        jsonb_build_object('nombre', (select nombre from torneo_equipos where id = p.visitante), 'color', '#2F80ED')),
    'encuentros', '[{"n":1,"local":1,"visitante":2}]'::jsonb,
    'jugadores', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'nombre', x.nombre, 'dorsal', x.dorsal, 'equipo', x.eq)
                                            order by x.eq, x.dorsal nulls last, x.nombre)
                             from (select 1 eq, l.* from _torneo_plantilla_arbitro(p.id, p.local) l
                                   union all select 2, v.* from _torneo_plantilla_arbitro(p.id, p.visitante) v) x), '[]'),
    'sancionados', coalesce((select jsonb_agg(jsonb_build_object('nombre', s.nombre, 'equipo', case when s.equipo_id = p.local then 1 else 2 end))
                               from _torneo_sanciones(t.id, p.id) s where s.equipo_id in (p.local, p.visitante)), '[]'),
    'eventos', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'n', 1, 'equipo', a.equipo, 'tipo', a.tipo, 'autor_id', a.autor,
                             'asistente_id', a.asistente, 'jugada', a.jugada, 'valor', a.valor, 'minuto', a.minuto,
                             'borrado', a.borrado, 'creado', a.creado_en) order by a.creado_en)
                           from torneo_arbitro_eventos a where a.partido_id = p.id), '[]'));
end $$;

-- ¿Puede este jugador salir en el acta de su equipo en este partido? Normaliza «n:Nombre».
create or replace function _torneo_arbitro_jugador(p_partido uuid, p_equipo uuid, p_id text) returns text
language plpgsql stable security definer set search_path = public as $$
declare v_id text := nullif(trim(p_id), ''); v_nombre text; v_torneo uuid; v_clave text;
begin
  if v_id is null then return null; end if;
  select torneo_id into v_torneo from torneo_partidos where id = p_partido;
  if left(v_id, 2) = 'n:' then
    v_nombre := left(trim(substr(v_id, 3)), 40);
    if v_nombre = '' then return null; end if;
    v_clave := lower(v_nombre); v_id := 'n:' || v_nombre;
  else
    select nombre_miembro(m.id) into v_nombre from torneo_equipos e join miembros m on m.liga_id = e.liga_id
     where e.id = p_equipo and m.id::text = v_id;
    if v_nombre is null then raise exception 'El jugador no es de ese equipo'; end if;
    v_clave := v_id;
  end if;
  if exists (select 1 from _torneo_sanciones(v_torneo, p_partido) s where s.equipo_id = p_equipo and s.clave = v_clave) then
    raise exception '% está sancionado y no puede jugar este partido', v_nombre;
  end if;
  return v_id;
end $$;

create or replace function _torneo_arbitro_anotar(p_partido uuid, p_eventos jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare p torneo_partidos; v_dep text; x jsonb; v_id uuid; v_eq smallint; v_equipo uuid; v_rival uuid; v_tipo text; v_jug text; v_j jsonb;
        v_valor smallint; v_autor text; v_asis text; v_reglas jsonb; v_prev uuid; k int := 0;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  if not _torneo_es_juez(p_partido) then raise exception 'No puedes arbitrar este partido'; end if;
  if jsonb_typeof(p_eventos) <> 'array' then raise exception 'Formato no válido'; end if;
  select deporte into v_dep from torneos where id = p.torneo_id;
  v_reglas := _torneo_reglas(v_dep);
  for x in select value from jsonb_array_elements(p_eventos) loop
    v_id := (x ->> 'id')::uuid;
    select partido_id into v_prev from torneo_arbitro_eventos where id = v_id;
    if found and v_prev <> p_partido then raise exception 'Evento de otro partido'; end if;
    -- Borrar siempre se puede (aunque el jugador se haya sancionado o quitado después)
    if found and coalesce((x ->> 'borrado')::boolean, false) then
      update torneo_arbitro_eventos set borrado = true, actualizado_en = now() where id = v_id;
      k := k + 1; continue;
    end if;
    v_eq := (x ->> 'equipo')::smallint;
    if v_eq is null or v_eq not in (1, 2) then raise exception 'Equipo no válido'; end if;
    v_equipo := case when v_eq = 1 then p.local else p.visitante end;
    v_rival := case when v_eq = 1 then p.visitante else p.local end;
    v_tipo := x ->> 'tipo'; v_jug := null; v_valor := 1; v_autor := null; v_asis := null;
    if v_tipo = 'gol' then
      v_autor := _torneo_arbitro_jugador(p_partido, v_equipo, x ->> 'autor_id');
      v_asis := _torneo_arbitro_jugador(p_partido, v_equipo, x ->> 'asistente_id');
    elsif v_tipo = 'autogol' then
      v_autor := _torneo_arbitro_jugador(p_partido, v_rival, x ->> 'autor_id');
    elsif v_tipo = 'jugada' then
      v_jug := nullif(x ->> 'jugada', '');
      if v_jug = '_mvp' then v_valor := 0;
      elsif v_jug is not null then
        select j into v_j from jsonb_array_elements(v_reglas -> 'jugadas') j where j ->> 'id' = v_jug;
        if v_j is null then raise exception 'Jugada no válida: %', v_jug; end if;
        v_valor := coalesce((v_j ->> 'marcador')::numeric, 0)::smallint;
      end if;
      v_autor := _torneo_arbitro_jugador(p_partido, v_equipo, x ->> 'autor_id');
      if v_valor > 0 then v_asis := _torneo_arbitro_jugador(p_partido, v_equipo, x ->> 'asistente_id'); end if;
    elsif v_tipo is distinct from 'set' then
      raise exception 'Tipo no válido';
    end if;
    if v_asis is not null and v_asis = v_autor then raise exception 'La asistencia no es de un compañero'; end if;
    insert into torneo_arbitro_eventos (id, partido_id, equipo, tipo, jugada, valor, autor, asistente, minuto, borrado, creado_por, creado_en)
    values (v_id, p_partido, v_eq, v_tipo, v_jug, v_valor, v_autor, v_asis, (x ->> 'minuto')::smallint,
            coalesce((x ->> 'borrado')::boolean, false), auth.uid(), coalesce((x ->> 'creado')::timestamptz, now()))
    on conflict (id) do update
      set equipo = excluded.equipo, tipo = excluded.tipo, jugada = excluded.jugada, valor = excluded.valor, autor = excluded.autor,
          asistente = excluded.asistente, minuto = excluded.minuto, borrado = excluded.borrado, actualizado_en = now();
    k := k + 1;
  end loop;
  return k;
end $$;

-- Termina el partido: resultado y actas de los dos equipos desde lo apuntado. p_extra: {penaltis_local, penaltis_visitante}
create or replace function _torneo_arbitro_enviar(p_partido uuid, p_extra jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p torneo_partidos; v_dep text; v_sets boolean; gl int; gv int; i int; v_filas jsonb;
begin
  select * into p from torneo_partidos where id = p_partido for update;
  if not found then raise exception 'Partido no encontrado'; end if;
  if not _torneo_es_juez(p_partido) then raise exception 'No puedes arbitrar este partido'; end if;
  if p.goles_local is null and p.fecha_hora is not null and now() < p.fecha_hora - interval '15 minutes' then
    raise exception 'El partido aún no ha empezado';
  end if;
  select deporte into v_dep from torneos where id = p.torneo_id;
  v_sets := coalesce(_torneo_reglas(v_dep) ->> 'marcador', '') = 'sets';
  select coalesce(sum(m) filter (where equipo = 1), 0), coalesce(sum(m) filter (where equipo = 2), 0) into gl, gv
    from (select equipo, case when v_sets then (tipo = 'set')::int when tipo = 'set' then 0 else valor end m
            from torneo_arbitro_eventos where partido_id = p_partido and not borrado) x;
  perform torneo_resultado(p_partido, gl::smallint, gv::smallint, 0::smallint, 0::smallint,
                           (p_extra ->> 'penaltis_local')::smallint, (p_extra ->> 'penaltis_visitante')::smallint);
  for i in 1 .. 2 loop
    select coalesce(jsonb_agg(jsonb_build_object(
             'miembro_id', case when left(k, 2) <> 'n:' then k end, 'nombre', case when left(k, 2) = 'n:' then substr(k, 3) end,
             'goles', g, 'asistencias', a, 'amarillas', least(am, 2), 'roja', ro > 0, 'mvp', mvp > 0, 'portero', po > 0)), '[]') into v_filas
      from (select k, coalesce(sum(g), 0) g, coalesce(sum(a), 0) a, coalesce(sum(am), 0) am, coalesce(sum(ro), 0) ro,
                   coalesce(sum(mvp), 0) mvp, coalesce(sum(po), 0) po
              from (select autor k, case when tipo in ('gol', 'jugada') then valor else 0 end g,
                           (jugada = 'asistencia')::int a, (jugada = '_amarilla')::int am, (jugada = '_roja')::int ro,
                           (jugada = '_mvp')::int mvp, (jugada = '_portero')::int po
                      from torneo_arbitro_eventos where partido_id = p_partido and not borrado and equipo = i and autor is not null
                       and tipo in ('gol', 'jugada')
                    union all
                    select asistente, 0, 1, 0, 0, 0, 0
                      from torneo_arbitro_eventos where partido_id = p_partido and not borrado and equipo = i and asistente is not null) e
             group by k) y;
    perform torneo_guardar_goles(p_partido, case when i = 1 then p.local else p.visitante end, v_filas);
  end loop;
  return jsonb_build_object('oficial', true, 'estado', 'post_partido',
                            'resultados', jsonb_build_array(jsonb_build_object('n', 1, 'goles_local', gl, 'goles_visitante', gv)));
end $$;

create or replace function arbitro_datos(p_partido uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p partidos; l ligas; v_m uuid;
begin
  select * into p from partidos where id = p_partido;
  if not found then return _torneo_arbitro_datos(p_partido); end if;  -- 0113: partido de torneo
  select * into l from ligas where id = p.liga_id;
  v_m := mi_miembro(p.liga_id);
  if not _arbitro_puede(p_partido, v_m) then raise exception 'No puedes arbitrar este partido'; end if;
  return jsonb_build_object(
    'partido_id', p.id, 'liga', l.nombre, 'fecha', p.fecha_hora, 'estado', p.estado,
    'oficial', _arbitro_oficial(p_partido, v_m),
    'deporte', l.deporte,
    'reglas', reglas_deporte(l.id),
    'equipaciones', l.equipaciones,
    'encuentros', coalesce((select jsonb_agg(jsonb_build_object('n', e.n, 'local', e.equipo_local, 'visitante', e.equipo_visitante) order by e.n)
                              from encuentros e where e.partido_id = p_partido), '[]'),
    'jugadores', coalesce((select jsonb_agg(jsonb_build_object('id', c.miembro_id, 'nombre', nombre_miembro(c.miembro_id),
                                                               'dorsal', pf.dorsal, 'equipo', c.equipo)
                                            order by c.equipo, pf.dorsal nulls last, nombre_miembro(c.miembro_id))
                             from convocatorias c join miembros m on m.id = c.miembro_id
                             left join perfiles pf on pf.id = m.perfil_id
                            where c.partido_id = p_partido and c.equipo is not null
                              and c.estado in ('confirmado', 'pendiente', 'duda')), '[]'),
    'eventos', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'n', a.n, 'equipo', a.equipo, 'tipo', a.tipo,
                                                             'autor_id', a.autor_id, 'asistente_id', a.asistente_id,
                                                             'jugada', a.jugada, 'valor', a.valor,
                                                             'minuto', a.minuto, 'borrado', a.borrado,
                                                             'creado', a.creado_en) order by a.creado_en)
                           from arbitro_eventos a where a.partido_id = p_partido), '[]'));
end $$;

create or replace function arbitro_anotar(p_partido uuid, p_eventos jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare p partidos; v_m uuid; v_of boolean; x jsonb; e encuentros; v_id uuid; v_eq smallint; v_rival smallint;
        v_autor uuid; v_asis uuid; v_tipo text; v_prev arbitro_eventos; k int := 0;
        v_jug text; v_valor smallint; v_reglas jsonb; v_j jsonb;
begin
  select * into p from partidos where id = p_partido;
  if not found then return _torneo_arbitro_anotar(p_partido, p_eventos); end if;  -- 0113
  v_m := mi_miembro(p.liga_id);
  if not _arbitro_puede(p_partido, v_m) then raise exception 'No puedes arbitrar este partido'; end if;
  if p.estado not in ('equipos_hechos', 'post_partido') then raise exception 'El acta de este partido ya está cerrada'; end if;
  v_of := _arbitro_oficial(p_partido, v_m);
  v_reglas := reglas_deporte(p.liga_id);
  if jsonb_typeof(p_eventos) <> 'array' then raise exception 'Formato no válido'; end if;

  for x in select value from jsonb_array_elements(p_eventos) loop
    v_id := (x ->> 'id')::uuid;
    select * into v_prev from arbitro_eventos where id = v_id;
    if found then
      if v_prev.partido_id <> p_partido then raise exception 'Evento de otro partido'; end if;
      if not v_of and v_prev.creado_por is distinct from v_m then continue; end if;  -- no toco lo de otro árbitro
    end if;
    select * into e from encuentros where partido_id = p_partido and n = (x ->> 'n')::smallint;
    if not found then raise exception 'Encuentro no válido'; end if;
    v_eq := (x ->> 'equipo')::smallint;
    if v_eq not in (e.equipo_local, e.equipo_visitante) then raise exception 'Ese equipo no juega ese encuentro'; end if;
    v_rival := case when v_eq = e.equipo_local then e.equipo_visitante else e.equipo_local end;
    v_tipo := x ->> 'tipo';
    v_autor := nullif(x ->> 'autor_id', '')::uuid;
    v_asis := nullif(x ->> 'asistente_id', '')::uuid;
    v_jug := null;
    v_valor := 1;
    if v_tipo in ('jugada', 'set') then
      -- 0101: otros deportes. «jugada»: una de la ficha (su valor en el marcador lo pone el servidor) o, sin jugada,
      -- un punto sin especificar (vale 1). «set»: set ganado por [equipo] (deportes por sets).
      if v_tipo = 'set' then
        v_autor := null; v_asis := null;
      else
        v_jug := nullif(x ->> 'jugada', '');
        if v_jug is not null then
          select j into v_j from jsonb_array_elements(v_reglas -> 'jugadas') j where j ->> 'id' = v_jug;
          if v_j is null then raise exception 'Jugada no válida: %', v_jug; end if;
          v_valor := coalesce((v_j ->> 'marcador')::numeric, 0)::smallint;
        end if;
        if v_valor = 0 then v_asis := null; end if;
        if v_autor is not null and not exists (select 1 from convocatorias where partido_id = p_partido and miembro_id = v_autor and equipo = v_eq) then
          raise exception 'El jugador no es de ese equipo';
        end if;
        if v_asis is not null and (v_asis = v_autor or not exists (select 1 from convocatorias where partido_id = p_partido and miembro_id = v_asis and equipo = v_eq)) then
          raise exception 'La asistencia no es de un compañero';
        end if;
      end if;
    elsif v_tipo = 'gol' then
      if v_autor is not null and not exists (select 1 from convocatorias where partido_id = p_partido and miembro_id = v_autor and equipo = v_eq) then
        raise exception 'El goleador no es de ese equipo';
      end if;
      if v_asis is not null and (v_asis = v_autor or not exists (select 1 from convocatorias where partido_id = p_partido and miembro_id = v_asis and equipo = v_eq)) then
        raise exception 'La asistencia no es de un compañero';
      end if;
    elsif v_tipo = 'autogol' then
      v_asis := null;
      if v_autor is not null and not exists (select 1 from convocatorias where partido_id = p_partido and miembro_id = v_autor and equipo = v_rival) then
        raise exception 'El autogol es de un jugador del equipo rival';
      end if;
    else
      raise exception 'Tipo no válido';
    end if;

    insert into arbitro_eventos (id, partido_id, n, equipo, tipo, jugada, valor, autor_id, asistente_id, minuto, borrado, creado_por, creado_en)
    values (v_id, p_partido, e.n, v_eq, v_tipo, v_jug, v_valor, v_autor, v_asis, (x ->> 'minuto')::smallint,
            coalesce((x ->> 'borrado')::boolean, false), v_m, coalesce((x ->> 'creado')::timestamptz, now()))
    on conflict (id) do update
      set n = excluded.n, equipo = excluded.equipo, tipo = excluded.tipo, jugada = excluded.jugada, valor = excluded.valor,
          autor_id = excluded.autor_id,
          asistente_id = excluded.asistente_id, minuto = excluded.minuto, borrado = excluded.borrado,
          actualizado_en = now();
    k := k + 1;
  end loop;
  return k;
end $$;

drop function if exists arbitro_enviar(uuid, smallint[]);
create or replace function arbitro_enviar(p_partido uuid, p_encuentros smallint[] default null, p_extra jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare p partidos; l ligas; v_m uuid; v_of boolean; v_claims text; v_sub text; e record; j record;
        v_res jsonb := '[]'; v_jug jsonb := '[]'; v_todos boolean; v_sin_autor smallint[]; v_parte boolean := false;
        v_sets boolean;
begin
  select * into p from partidos where id = p_partido for update;
  if not found then return _torneo_arbitro_enviar(p_partido, p_extra); end if;  -- 0113
  select * into l from ligas where id = p.liga_id;
  v_m := mi_miembro(p.liga_id);
  if not _arbitro_puede(p_partido, v_m) then raise exception 'No puedes arbitrar este partido'; end if;
  v_of := _arbitro_oficial(p_partido, v_m);
  -- 0101: en los deportes por sets, el marcador son los sets ganados y los puntos de cada uno van en sus jugadas
  v_sets := coalesce(reglas_deporte(l.id) ->> 'marcador', '') = 'sets';
  if p_encuentros is null then
    select array_agg(n) into p_encuentros from encuentros where partido_id = p_partido;
  end if;
  v_todos := (select count(*) from encuentros where partido_id = p_partido) = coalesce(array_length(p_encuentros, 1), 0);

  -- Quien sale en el acta jugó: si estaba en el equipo pero sin confirmar, se confirma.
  update convocatorias c set estado = 'confirmado'
   where c.partido_id = p_partido and c.equipo is not null and c.estado <> 'confirmado'
     and c.miembro_id in (select autor_id from arbitro_eventos where partido_id = p_partido and not borrado and autor_id is not null
                          union select asistente_id from arbitro_eventos where partido_id = p_partido and not borrado and asistente_id is not null);

  if p.estado = 'equipos_hechos' then
    if now() < p.fecha_hora - interval '15 minutes' then raise exception 'El partido aún no ha empezado'; end if;
    -- Como marcar_jugado. generar_cargos exige admin si hay sesión: se llama sin ella.
    update partidos set estado = 'jugado' where id = p_partido;
    v_claims := current_setting('request.jwt.claims', true);
    v_sub := current_setting('request.jwt.claim.sub', true);
    perform set_config('request.jwt.claims', '', true);
    perform set_config('request.jwt.claim.sub', '', true);
    perform generar_cargos(p_partido);
    perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
    perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
    update partidos set estado = 'post_partido', votacion_cierra = now() + make_interval(hours => l.horas_post_partido)
     where id = p_partido;
  elsif p.estado <> 'post_partido' then
    raise exception 'El acta de este partido ya está cerrada';
  end if;

  -- Marcadores de los encuentros seguidos
  for e in select en.n, en.equipo_local, en.equipo_visitante,
                  (select coalesce(sum(case when v_sets then (a.tipo = 'set')::int
                                            when a.tipo = 'set' then 0 else a.valor end), 0)
                     from arbitro_eventos a where a.partido_id = p_partido and a.n = en.n and not a.borrado
                      and a.equipo = en.equipo_local)::smallint gl,
                  (select coalesce(sum(case when v_sets then (a.tipo = 'set')::int
                                            when a.tipo = 'set' then 0 else a.valor end), 0)
                     from arbitro_eventos a where a.partido_id = p_partido and a.n = en.n and not a.borrado
                      and a.equipo = en.equipo_visitante)::smallint gv
             from encuentros en where en.partido_id = p_partido and en.n = any(p_encuentros) order by en.n loop
    v_res := v_res || jsonb_build_object('n', e.n, 'goles_local', e.gl, 'goles_visitante', e.gv);
    if v_of then
      perform _arbitro_fijar(p_partido, 'encuentro', e.n, null, 'goles_local', e.gl, v_m);
      perform _arbitro_fijar(p_partido, 'encuentro', e.n, null, 'goles_visitante', e.gv, v_m);
    end if;
  end loop;

  -- Equipos con algún gol sin goleador conocido: sus goles a 0 quedan «no sé» (no se inventan ceros)
  select coalesce(array_agg(distinct equipo), '{}') into v_sin_autor from arbitro_eventos
   where partido_id = p_partido and not borrado and autor_id is null and n = any(p_encuentros)
     and (tipo = 'gol' or (tipo = 'jugada' and valor > 0));

  for j in select c.miembro_id, c.equipo,
                  (select coalesce(sum(a.valor), 0) from arbitro_eventos a where a.partido_id = p_partido and not a.borrado and a.n = any(p_encuentros)
                      and a.tipo in ('gol', 'jugada') and a.autor_id = c.miembro_id)::smallint g,
                  (select count(*) from arbitro_eventos a where a.partido_id = p_partido and not a.borrado and a.n = any(p_encuentros)
                      and a.tipo in ('gol', 'jugada') and a.asistente_id = c.miembro_id)::smallint a,
                  (select count(*) from arbitro_eventos a where a.partido_id = p_partido and not a.borrado and a.n = any(p_encuentros)
                      and a.tipo = 'autogol' and a.autor_id = c.miembro_id)::smallint ag
             from convocatorias c
            where c.partido_id = p_partido and c.estado = 'confirmado' and c.equipo is not null loop
    v_jug := v_jug || jsonb_build_object('sujeto_id', j.miembro_id,
                        'goles', case when v_sets or (j.g = 0 and j.equipo = any(v_sin_autor)) then null else j.g end,
                        'asistencias', case when v_sets then null else j.a end, 'autogoles', j.ag);
    if v_of and v_todos and not v_sets then
      if not (j.g = 0 and j.equipo = any(v_sin_autor)) then
        perform _arbitro_fijar(p_partido, 'jugador', null, j.miembro_id, 'goles', j.g, v_m);
      end if;
      perform _arbitro_fijar(p_partido, 'jugador', null, j.miembro_id, 'asistencias', j.a, v_m);
      perform _arbitro_fijar(p_partido, 'jugador', null, j.miembro_id, 'autogoles', j.ag, v_m);
    end if;
  end loop;

  -- Además, su parte (si le toca rellenar acta): así cuenta como «acta enviada» en el progreso
  if puede_rellenar_acta(p_partido, v_m) then
    perform enviar_parte(p_partido, v_res, v_jug);
    v_parte := true;
  end if;
  if not v_of and not v_parte then raise exception 'No puedes rellenar el acta de este partido'; end if;

  return jsonb_build_object('oficial', v_of, 'resultados', v_res, 'estado', 'post_partido');
end $$;

create or replace function arbitro_puedo(p_partido uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from partidos p where p.id = p_partido and p.estado in ('equipos_hechos', 'post_partido')
                   and _arbitro_puede(p_partido, mi_miembro(p.liga_id)))
      or _torneo_es_juez(p_partido)
$$;

-- Partidos de hoy (±18 h) que puedo arbitrar: los de mis ligas y los de torneo
create or replace function arbitro_mis_partidos()
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('partido_id', x.id, 'liga', x.titulo, 'fecha', x.fecha_hora, 'estado', x.estado)
                            order by x.fecha_hora), '[]')
    from (select p.id, l.nombre titulo, p.fecha_hora, p.estado::text estado
            from partidos p join ligas l on l.id = p.liga_id
            join miembros m on m.liga_id = l.id and m.perfil_id = auth.uid() and m.estado = 'activo'
           where p.estado in ('equipos_hechos', 'post_partido')
             and p.fecha_hora between now() - interval '18 hours' and now() + interval '18 hours'
             and _arbitro_puede(p.id, m.id)
          union all
          select p.id, el.nombre || ' – ' || ev.nombre, p.fecha_hora, case when p.goles_local is null then 'equipos_hechos' else 'post_partido' end
            from torneo_partidos p join torneo_equipos el on el.id = p.local join torneo_equipos ev on ev.id = p.visitante
           where p.fecha_hora between now() - interval '18 hours' and now() + interval '18 hours' and _torneo_es_juez(p.id)) x
$$;

insert into avisos_traducciones (orden, patron, idioma, plantilla)
select v.o, v.p, l.idioma, v.t[l.n]
  from (values
(-1070, '^Estás sancionado en (.+)$', array['Estàs sancionat a \1', 'Estás sancionado en \1', '\1: zigortuta zaude', 'You''re suspended in \1', 'Du bist gesperrt: \1', 'Sei squalificato in \1', 'Je bent geschorst: \1', 'Tu es suspendu : \1']),
(-1069, '^No puedes jugar el próximo partido$', array['No pots jugar el proper partit', 'Non podes xogar o próximo partido', 'Ezin duzu hurrengo partida jokatu', 'You can''t play the next match', 'Du darfst das nächste Spiel nicht spielen', 'Non puoi giocare la prossima partita', 'Je mag de volgende wedstrijd niet spelen', 'Tu ne peux pas jouer le prochain match']),
(-1068, '^No puedes jugar los próximos ([0-9]+) partidos$', array['No pots jugar els propers \1 partits', 'Non podes xogar os próximos \1 partidos', 'Ezin dituzu hurrengo \1 partidak jokatu', 'You can''t play the next \1 matches', 'Du darfst die nächsten \1 Spiele nicht spielen', 'Non puoi giocare le prossime \1 partite', 'Je mag de volgende \1 wedstrijden niet spelen', 'Tu ne peux pas jouer les \1 prochains matchs'])
) v(o, p, t)
  cross join unnest(array['ca','gl','eu','en','de','it','nl','fr']) with ordinality l(idioma, n);

do $$
declare f text;
begin
  foreach f in array array['arbitro_enviar(uuid,smallint[],jsonb)', 'arbitro_datos(uuid)', 'arbitro_anotar(uuid,jsonb)',
                           'arbitro_puedo(uuid)', 'arbitro_mis_partidos()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['_torneo_sanciones(uuid,uuid)', '_torneo_aplicar_sanciones(uuid,uuid)', '_torneo_reglas(text)',
    '_torneo_plantilla_arbitro(uuid,uuid)', '_torneo_arbitro_datos(uuid)', '_torneo_arbitro_jugador(uuid,uuid,text)',
    '_torneo_arbitro_anotar(uuid,jsonb)', '_torneo_arbitro_enviar(uuid,jsonb)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
