-- 0130 · Ligas públicas con enlace (sin cuenta), tablas completas según el deporte y jugadas del árbitro en los rankings

-- ───────── Torneos: puntos de un partido, tabla y puesto de la jornada anterior ─────────
alter table torneos add column if not exists pts_ajustado boolean not null default false;
comment on column torneos.pts_ajustado is 'Voleibol: si se gana por un solo set (3-2), 2 puntos y 1';

create or replace function _pts_lado(t torneos, gf int, gc int) returns int
language sql immutable set search_path = public as $$
  select case when gf = gc then t.pts_empate
              when t.pts_ajustado and abs(gf - gc) = 1 then case when gf > gc then t.pts_victoria - 1 else t.pts_derrota + 1 end
              when gf > gc then t.pts_victoria else t.pts_derrota end::int
$$;

-- La tabla hasta una jornada (null = toda)
create or replace function _torneo_tabla(p_division uuid, p_hasta int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t torneos; v_pct boolean;
begin
  select tt.* into t from torneos tt join torneo_divisiones d on d.torneo_id = tt.id where d.id = p_division;
  -- En béisbol y fútbol americano manda el porcentaje de victorias
  v_pct := t.deporte in ('beisbol', 'futbol_americano');
  return coalesce((
    with jug as (
      select p.*, coalesce(p.fecha_hora, 'infinity') as orden from torneo_partidos p
       where p.division_id = p_division and p.goles_local is not null and (p_hasta is null or p.jornada <= p_hasta)
    ), lado as (
      select local as eq, visitante as rival, goles_local as gf, goles_visitante as gc, tarjetas_local as tj, orden, jornada from jug
      union all
      select visitante, local, goles_visitante, goles_local, tarjetas_visitante, orden, jornada from jug
    ), base as (
      select e.id, e.nombre, e.liga_id,
             count(l.eq) as pj,
             count(*) filter (where l.gf > l.gc) as g,
             count(*) filter (where l.gf = l.gc) as e_,
             count(*) filter (where l.gf < l.gc) as p_,
             coalesce(sum(l.gf), 0) as gf, coalesce(sum(l.gc), 0) as gc, coalesce(sum(l.tj), 0) as tj,
             coalesce(sum(_pts_lado(t, l.gf, l.gc)) filter (where l.eq is not null), 0) as pts
        from torneo_equipos e left join lado l on l.eq = e.id
       where e.division_id = p_division and e.estado = 'inscrito'
       group by e.id, e.nombre, e.liga_id
    ), pct as (
      select b.*, case when pj = 0 then 0 else round(100.0 * (g + e_ / 2.0) / pj, 1) end as pc from base b
    ), clave as (
      select p.*, case when v_pct then p.pc else p.pts end as k from pct p
    ), h2h as (
      select b.id, coalesce(sum(_pts_lado(t, l.gf, l.gc)) filter (where l.eq is not null), 0) as hp
        from clave b
        left join lado l on l.eq = b.id and l.rival in (select b2.id from clave b2 where b2.k = b.k and b2.id <> b.id)
       group by b.id
    ), ult as (
      select eq, string_agg(case when gf > gc then 'G' when gf = gc then 'E' else 'P' end, '' order by orden desc, jornada desc) as u
        from (select *, row_number() over (partition by eq order by orden desc, jornada desc) rn from lado) x
       where rn <= 5 group by eq
    ), crit as (
      select b.*, h.hp, u.u,
             case t.desempates[1] when 'directo' then h.hp when 'diferencia' then b.gf - b.gc
                                  when 'goles_favor' then b.gf when 'juego_limpio' then -b.tj end as c1,
             case t.desempates[2] when 'directo' then h.hp when 'diferencia' then b.gf - b.gc
                                  when 'goles_favor' then b.gf when 'juego_limpio' then -b.tj end as c2,
             case t.desempates[3] when 'directo' then h.hp when 'diferencia' then b.gf - b.gc
                                  when 'goles_favor' then b.gf when 'juego_limpio' then -b.tj end as c3,
             case t.desempates[4] when 'directo' then h.hp when 'diferencia' then b.gf - b.gc
                                  when 'goles_favor' then b.gf when 'juego_limpio' then -b.tj end as c4
        from clave b join h2h h on h.id = b.id left join ult u on u.eq = b.id
    )
    select jsonb_agg(jsonb_build_object(
             'equipo', id, 'nombre', nombre, 'liga_id', liga_id, 'pj', pj, 'g', g, 'e', e_, 'p', p_,
             'gf', gf, 'gc', gc, 'dif', gf - gc, 'pts', pts, 'pct', pc, 'tarjetas', tj, 'ultimos', coalesce(u, ''))
             order by k desc, c1 desc nulls last, c2 desc nulls last, c3 desc nulls last, c4 desc nulls last, nombre)
      from crit), '[]');
end $$;
revoke execute on function _torneo_tabla(uuid, int) from public, anon, authenticated;
revoke execute on function _pts_lado(torneos, int, int) from public, anon, authenticated;

create or replace function torneo_clasificacion(p_division uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_t uuid; v_j int; v_antes jsonb;
begin
  select torneo_id into v_t from torneo_divisiones where id = p_division;
  if not found then raise exception 'División no encontrada'; end if;
  if not es_de_torneo(v_t) then raise exception 'Torneo no encontrado'; end if;
  select max(jornada) into v_j from torneo_partidos where division_id = p_division and goles_local is not null;
  -- Puesto antes de la última jornada, para las flechas
  if v_j is not null and exists (select 1 from torneo_partidos where division_id = p_division and goles_local is not null and jornada < v_j) then
    select jsonb_object_agg(x ->> 'equipo', n) into v_antes
      from jsonb_array_elements(_torneo_tabla(p_division, v_j - 1)) with ordinality a(x, n);
  end if;
  return coalesce((select jsonb_agg(x || jsonb_build_object('antes', v_antes -> (x ->> 'equipo')) order by n)
                     from jsonb_array_elements(_torneo_tabla(p_division, null)) with ordinality a(x, n)), '[]');
end $$;

-- ───────── Rankings: lo que apunta el árbitro (rebotes, paradas, triples…) ─────────
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('torneo_jugadores(uuid)'::regprocedure);
  n := replace(d, 'with s as (select * from _torneo_sanciones(p_torneo, null))',
    'with s as (select * from _torneo_sanciones(p_torneo, null)),
    jj as (select eq, k, jsonb_object_agg(jugada, c) j
             from (select case when e.equipo = 1 then p.local else p.visitante end eq,
                          case when left(e.autor, 2) = ''n:'' then lower(trim(substr(e.autor, 3))) else e.autor end k, e.jugada, count(*) c
                     from torneo_arbitro_eventos e join torneo_partidos p on p.id = e.partido_id
                    where p.torneo_id = p_torneo and p.goles_local is not null and not e.borrado
                      and e.tipo = ''jugada'' and e.autor is not null and left(e.jugada, 1) <> ''_''
                    group by 1, 2, 3) y group by eq, k)');
  n := replace(n, '''sancion_motivo'', s.motivo)', '''sancion_motivo'', s.motivo, ''jugadas'', coalesce(jj.j, ''{}''::jsonb))');
  n := replace(n, 'left join s on s.equipo_id = x.equipo_id and s.clave = x.k)',
                  'left join s on s.equipo_id = x.equipo_id and s.clave = x.k left join jj on jj.eq = x.equipo_id and jj.k = x.k)');
  if n not like '%jj as (%' or n not like '%coalesce(jj.j%' or n not like '%left join jj on%' then raise exception 'No encaja torneo_jugadores'; end if;
  execute n;

  d := pg_get_functiondef('crear_torneo(jsonb)'::regprocedure);
  n := replace(d, '  returning id into v_id;
', '  returning id into v_id;
  update torneos set pts_ajustado = coalesce((p ->> ''pts_ajustado'')::boolean, false) where id = v_id;
');
  if n = d then raise exception 'No encaja crear_torneo'; end if;
  execute n;
  d := pg_get_functiondef('torneo_nueva_temporada(uuid, text)'::regprocedure);
  n := replace(d, '  returning id into v_id;
', '  returning id into v_id;
  update torneos set pts_ajustado = t.pts_ajustado where id = v_id;
');
  if n = d then raise exception 'No encaja torneo_nueva_temporada'; end if;
  execute n;
end $$;

-- ───────── Estadísticas de la liga: goles a favor y en contra de cada partido ─────────
create or replace function _filas_liga(p_liga uuid) returns table(partido_id uuid, miembro_id uuid, gf int, gc int)
language sql stable security definer set search_path = public as $$
  select c.partido_id, c.miembro_id,
         sum(case when e.equipo_local = c.equipo then e.goles_local else e.goles_visitante end)::int,
         sum(case when e.equipo_local = c.equipo then e.goles_visitante else e.goles_local end)::int
    from convocatorias c
    join partidos p on p.id = c.partido_id and p.liga_id = p_liga
    join encuentros e on e.partido_id = c.partido_id and c.equipo in (e.equipo_local, e.equipo_visitante) and e.goles_local is not null
   where c.estado = 'confirmado' and c.equipo is not null
   group by c.partido_id, c.miembro_id
$$;
revoke execute on function _filas_liga(uuid) from public, anon, authenticated;
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('estadisticas_partidos(uuid)'::regprocedure);
  n := replace(d, '''pts'', pf.total,', '''gf'', fl.gf, ''gc'', fl.gc, ''pts'', pf.total,');
  n := replace(n, 'aj.miembro_id = pf.miembro_id), ''[]'')', 'aj.miembro_id = pf.miembro_id
                         left join _filas_liga(p_liga) fl on fl.partido_id = pf.partido_id and fl.miembro_id = pf.miembro_id), ''[]'')');
  if n not like '%fl.gf%' or n not like '%left join _filas_liga%' then raise exception 'No encaja estadisticas_partidos'; end if;
  execute n;
end $$;

-- ───────── Liga pública por enlace ─────────
alter table ligas add column if not exists publico boolean not null default false;
alter table ligas add column if not exists token_publico text;
alter table ligas add column if not exists publico_nombres text not null default 'inicial';
alter table ligas add column if not exists publico_solicitudes boolean not null default true;
alter table ligas add constraint ligas_token_publico_key unique (token_publico);
alter table ligas add constraint ligas_token_publico_ck check (token_publico is null or token_publico ~ '^[a-z0-9]([a-z0-9-]{1,48})[a-z0-9]$');
alter table ligas add constraint ligas_publico_ck check (not publico or token_publico is not null);
alter table ligas add constraint ligas_publico_nombres_ck check (publico_nombres in ('inicial', 'completo'));

-- (admin) Enciende o apaga el enlace. La primera vez se pone un nombre legible: /l/los-jueves-del-poble
create or replace function liga_enlace_publico(p_liga uuid, p_publico boolean default null, p_nombres text default null,
                                               p_solicitudes boolean default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l ligas; v_base text; v_t text; i int := 1;
begin
  perform exigir_admin(p_liga);
  select * into l from ligas where id = p_liga for update;
  v_t := l.token_publico;
  if v_t is null and p_publico then
    v_base := translate(lower(l.nombre), 'áàäâãéèëêíìïîóòöôõúùüûçñ', 'aaaaaeeeeiiiiooooouuuucn');
    v_base := trim(both '-' from left(trim(both '-' from regexp_replace(v_base, '[^a-z0-9]+', '-', 'g')), 40));
    if length(v_base) < 3 then v_base := 'liga-' || lower(substr(md5(gen_random_uuid()::text), 1, 6)); end if;
    v_t := v_base;
    while exists (select 1 from ligas where token_publico = v_t) loop
      i := i + 1; v_t := v_base || '-' || i;
    end loop;
  end if;
  update ligas set token_publico = v_t, publico = coalesce(p_publico, publico),
         publico_nombres = coalesce(p_nombres, publico_nombres),
         publico_solicitudes = coalesce(p_solicitudes, publico_solicitudes)
   where id = p_liga returning * into l;
  return jsonb_build_object('publico', l.publico, 'token', l.token_publico, 'nombres', l.publico_nombres, 'solicitudes', l.publico_solicitudes);
end $$;
revoke execute on function liga_enlace_publico(uuid, boolean, text, boolean) from public, anon;
grant execute on function liga_enlace_publico(uuid, boolean, text, boolean) to authenticated;

-- «Marc Soler» → «Marc S.»
create or replace function _nombre_publico(p_nombre text, p_modo text) returns text
language sql immutable set search_path = '' as $$
  select case when p_modo = 'completo' or position(' ' in trim(p_nombre)) = 0 then trim(p_nombre)
              else split_part(trim(p_nombre), ' ', 1) || ' ' || upper(left(split_part(regexp_replace(trim(p_nombre), '\s+', ' ', 'g'), ' ', 2), 1)) || '.' end
$$;
revoke execute on function _nombre_publico(text, text) from public, anon, authenticated;

-- Lo que ve cualquiera con el enlace. Ni teléfonos, ni pagos, ni quién va, ni notas, ni identificadores de verdad.
create or replace function liga_publica(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l ligas; v_yo uuid := auth.uid();
begin
  select * into l from ligas where token_publico = lower(trim(p_token)) and publico;
  if not found then raise exception 'Esta liga no es pública'; end if;
  return (
    with gente as (
      select m.id, substr(md5(m.id::text || l.token_publico), 1, 10) k, _nombre_publico(nombre_miembro(m.id), l.publico_nombres) n
        from miembros m where m.liga_id = l.id and m.estado in ('activo', 'pendiente_registro') and not m.espectador
    ), jugados as (
      select p.id, substr(md5(p.id::text || l.token_publico), 1, 10) k, p.fecha_hora from partidos p
       where p.liga_id = l.id and exists (select 1 from puntos_fantasy pf where pf.partido_id = p.id)
    )
    select jsonb_build_object(
      'liga', jsonb_build_object('nombre', l.nombre, 'deporte', l.deporte, 'modalidad', l.modalidad, 'jugadores_por_equipo', l.jugadores_por_equipo,
                                 'num_equipos', l.num_equipos, 'ciudad', l.ciudad, 'color', l.color, 'equipaciones', l.equipaciones,
                                 'solicitudes', l.publico_solicitudes, 'token', l.token_publico,
                                 'dentro', v_yo is not null and exists (select 1 from miembros where liga_id = l.id and perfil_id = v_yo and estado in ('activo', 'solicitud'))),
      'duracion', l.duracion_partido_min, 'deporte', l.deporte, 'unidad', coalesce(reglas_deporte(l.id) ->> 'unidad', 'goles'),
      'jugadores', coalesce((select jsonb_object_agg(k, n) from gente), '{}'),
      'partidos', coalesce((select jsonb_agg(jsonb_build_object('id', k, 'fecha', fecha_hora) order by fecha_hora desc) from jugados), '[]'),
      'filas', coalesce((select jsonb_agg(jsonb_build_object('p', j.k, 'm', g.k, 'g', coalesce(aj.goles, 0), 'a', coalesce(aj.asistencias, 0),
                                  'v', pf.victorias, 'e', pf.empates, 'd', pf.derrotas, 'gf', fl.gf, 'gc', fl.gc, 'mvp', pf.es_mvp,
                                  'j', coalesce(aj.jugadas, '{}'::jsonb)))
                           from puntos_fantasy pf join jugados j on j.id = pf.partido_id join gente g on g.id = pf.miembro_id
                           left join acta_jugador aj on aj.partido_id = pf.partido_id and aj.miembro_id = pf.miembro_id
                           left join _filas_liga(l.id) fl on fl.partido_id = pf.partido_id and fl.miembro_id = pf.miembro_id), '[]'),
      'importado', coalesce((select jsonb_agg(jsonb_build_object('m', g.k, 'n', h.partidos, 'g', h.goles, 'a', h.asistencias,
                                     'v', h.victorias, 'e', h.empates, 'd', h.derrotas, 'mvp', h.mvps))
                               from historial_importado h join gente g on g.id = h.miembro_id where h.liga_id = l.id and h.partidos > 0), '[]'),
      'proximos', coalesce((select jsonb_agg(jsonb_build_object('fecha', x.fecha_hora, 'campo', l.campo_nombre) order by x.fecha_hora)
                              from (select fecha_hora from partidos where liga_id = l.id and fecha_hora > now()
                                       and estado in ('abierto', 'completo', 'equipos_hechos') order by fecha_hora limit 20) x), '[]'),
      'resultados', coalesce((select jsonb_agg(jsonb_build_object('fecha', j.fecha_hora,
                                 'encuentros', (select jsonb_agg(jsonb_build_object('a', e.equipo_local, 'b', e.equipo_visitante, 'ga', e.goles_local, 'gb', e.goles_visitante) order by e.n)
                                                  from encuentros e where e.partido_id = j.id and e.goles_local is not null),
                                 'mvp', (select string_agg(g.n, ' · ') from puntos_fantasy pf join gente g on g.id = pf.miembro_id where pf.partido_id = j.id and pf.es_mvp))
                                 order by j.fecha_hora desc) from jugados j), '[]')));
end $$;
revoke execute on function liga_publica(text) from public;
grant execute on function liga_publica(text) to anon, authenticated;

-- Pedir entrar desde el enlace público: siempre lo acepta un administrador (salvo que la liga sea abierta y sin aprobación)
create or replace function solicitar_unirse_publica(p_token text) returns estado_miembro
language plpgsql security definer set search_path = public as $$
declare l ligas; v estado_miembro;
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  if not exists (select 1 from perfiles where id = auth.uid()) then raise exception 'Completa tu perfil antes de unirte a una liga'; end if;
  select * into l from ligas where token_publico = lower(trim(p_token)) and publico and publico_solicitudes;
  if not found then raise exception 'Esta liga no admite solicitudes'; end if;
  if exists (select 1 from miembros where liga_id = l.id and perfil_id = auth.uid() and estado in ('expulsado', 'rechazado')) then
    raise exception 'No puedes volver a esta liga';
  end if;
  insert into miembros (liga_id, perfil_id, estado) values (l.id, auth.uid(), 'solicitud')
  on conflict (liga_id, perfil_id) do update set estado = 'solicitud' where miembros.estado = 'abandonado';
  select estado into v from miembros where liga_id = l.id and perfil_id = auth.uid();
  return v;
end $$;
revoke execute on function solicitar_unirse_publica(text) from public, anon;
grant execute on function solicitar_unirse_publica(text) to authenticated;

-- La página /i/<código>: a qué liga te invitan (null si el enlace ya no vale)
create or replace function invitacion_publica(p_codigo text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('liga', l.nombre, 'deporte', d.nombre, 'modalidad', l.modalidad, 'por_equipo', l.jugadores_por_equipo,
           'jugadores', (select count(*) from miembros m where m.liga_id = l.id and m.estado in ('activo', 'pendiente_registro') and not m.espectador),
           'proximo', (select min(p.fecha_hora) from partidos p where p.liga_id = l.id and p.fecha_hora > now() and p.estado in ('abierto', 'completo', 'equipos_hechos')))
    from ligas l join deportes d on d.id = l.deporte
   where l.codigo_invitacion = upper(trim(p_codigo))
$$;
revoke execute on function invitacion_publica(text) from public;
grant execute on function invitacion_publica(text) to anon, authenticated;
