-- 0101 · Modo árbitro y reloj para todos los deportes.
--  · arbitro_eventos.tipo: además de gol/autogol (fútbol), «jugada» (una de la ficha del deporte, con su valor en el
--    marcador; sin jugada = punto sin especificar, vale 1) y «set» (set ganado, deportes por sets).
--  · arbitro_datos devuelve el deporte y sus reglas; arbitro_enviar suma el marcador con el valor de cada jugada
--    (o cuenta sets) y los puntos de cada jugador.
--  · Al guardarse el acta de un jugador (acta_jugador), sus jugadas se cuentan desde los eventos del árbitro:
--    así el Fantasy (calcular_puntos, 0100) y las estadísticas las tienen.
--  · estadisticas_partidos (0099) devuelve también las jugadas y la unidad del marcador.

alter table arbitro_eventos drop constraint if exists arbitro_eventos_tipo_check;
alter table arbitro_eventos add constraint arbitro_eventos_tipo_check check (tipo in ('gol', 'autogol', 'jugada', 'set'));
alter table arbitro_eventos add column if not exists jugada text;
alter table arbitro_eventos add column if not exists valor smallint not null default 1;

create or replace function arbitro_datos(p_partido uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p partidos; l ligas; v_m uuid;
begin
  select * into p from partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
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
  if not found then raise exception 'Partido no encontrado'; end if;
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

create or replace function arbitro_enviar(p_partido uuid, p_encuentros smallint[] default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare p partidos; l ligas; v_m uuid; v_of boolean; v_claims text; v_sub text; e record; j record;
        v_res jsonb := '[]'; v_jug jsonb := '[]'; v_todos boolean; v_sin_autor smallint[]; v_parte boolean := false;
        v_sets boolean;
begin
  select * into p from partidos where id = p_partido for update;
  if not found then raise exception 'Partido no encontrado'; end if;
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

-- Las jugadas de cada jugador, contadas desde los eventos del árbitro (solo en deportes que no son fútbol)
create or replace function contar_jugadas() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select l.deporte from partidos p join ligas l on l.id = p.liga_id where p.id = new.partido_id) <> 'futbol' then
    select coalesce(jsonb_object_agg(k, n), '{}'::jsonb) into new.jugadas from (select k, sum(n) n from (
      select jugada k, count(*) n from arbitro_eventos
       where partido_id = new.partido_id and not borrado and tipo = 'jugada' and jugada is not null and autor_id = new.miembro_id
       group by jugada
      union all
      select 'asistencia', count(*) from arbitro_eventos
       where partido_id = new.partido_id and not borrado and tipo = 'jugada' and asistente_id = new.miembro_id
      having count(*) > 0) y group by k) x;
  end if;
  return new;
end $$;
drop trigger if exists acta_jugador_jugadas on acta_jugador;
create trigger acta_jugador_jugadas before insert on acta_jugador for each row execute function contar_jugadas();

-- estadisticas_partidos (0099) + deporte, unidad y jugadas de cada jugador
create or replace function estadisticas_partidos(p_liga uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l ligas;
begin
  select * into l from ligas where id = p_liga;
  if not found or not es_miembro(p_liga) then raise exception 'Liga no encontrada'; end if;
  return jsonb_build_object(
    'duracion', l.duracion_partido_min,
    'deporte', l.deporte,
    'unidad', coalesce(reglas_deporte(l.id) ->> 'unidad', 'goles'),
    -- partidos ya calculados, del más reciente al más antiguo
    'partidos', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'fecha', p.fecha_hora) order by p.fecha_hora desc)
                            from partidos p
                           where p.liga_id = p_liga and exists (select 1 from puntos_fantasy pf where pf.partido_id = p.id)), '[]'),
    'filas', coalesce((select jsonb_agg(jsonb_build_object(
                         'p', pf.partido_id, 'm', pf.miembro_id,
                         'g', coalesce(aj.goles, 0), 'a', coalesce(aj.asistencias, 0),
                         'v', pf.victorias, 'e', pf.empates, 'd', pf.derrotas,
                         'pts', pf.total, 'mvp', pf.es_mvp, 'nota', pf.nota_media,
                         'j', coalesce(aj.jugadas, '{}'::jsonb)))
                         from puntos_fantasy pf
                         join partidos p on p.id = pf.partido_id and p.liga_id = p_liga
                         left join acta_jugador aj on aj.partido_id = pf.partido_id and aj.miembro_id = pf.miembro_id), '[]'),
    'importado', coalesce((select jsonb_agg(jsonb_build_object(
                             'm', h.miembro_id, 'n', h.partidos, 'g', h.goles, 'a', h.asistencias,
                             'v', h.victorias, 'e', h.empates, 'd', h.derrotas, 'mvp', h.mvps))
                             from historial_importado h where h.liga_id = p_liga and h.partidos > 0), '[]'));
end $$;
