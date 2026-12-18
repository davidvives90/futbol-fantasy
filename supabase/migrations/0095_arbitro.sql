-- 0095: modo árbitro (móvil y reloj) y vinculación del reloj.
--  · arbitro_eventos: goles y autogoles apuntados durante el partido (id generado en el dispositivo: sin duplicados
--    aunque se reenvíe sin conexión).
--  · Puede arbitrar: el admin, el árbitro del partido o de la liga, o cualquiera que pueda rellenar el acta.
--    «Oficial» (admin o árbitro designado): lo que apunta queda fijado en el acta (como si el admin lo corrigiera).
--    Si no, se envía como su parte, igual que si la rellenara a mano.
--  · arbitro_enviar: si el partido sigue en «equipos hechos», lo da por jugado (como marcar_jugado) y envía el acta.
--  · reloj_codigos: código de 8 cifras (10 min) que el móvil enseña y el reloj canjea en la función «acceso».

create table if not exists arbitro_eventos (
  id uuid primary key,
  partido_id uuid not null references partidos(id) on delete cascade,
  n smallint not null,
  equipo smallint not null,
  tipo text not null check (tipo in ('gol', 'autogol')),
  autor_id uuid references miembros(id) on delete set null,
  asistente_id uuid references miembros(id) on delete set null,
  minuto smallint,
  borrado boolean not null default false,
  creado_por uuid references miembros(id) on delete set null,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
create index if not exists arbitro_eventos_partido on arbitro_eventos (partido_id);
alter table arbitro_eventos enable row level security;
drop policy if exists arbitro_eventos_ver on arbitro_eventos;
create policy arbitro_eventos_ver on arbitro_eventos for select
  using (exists (select 1 from partidos p where p.id = partido_id and mi_miembro(p.liga_id) is not null));

create table if not exists reloj_codigos (
  codigo text primary key,
  perfil_id uuid not null,
  expira timestamptz not null
);
alter table reloj_codigos enable row level security;

-- ¿Su acta manda? Admin de la liga o árbitro del partido (o de la liga).
create or replace function _arbitro_oficial(p_partido uuid, p_miembro uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select p_miembro is not null and exists (
    select 1 from partidos p join ligas l on l.id = p.liga_id
     where p.id = p_partido
       and (p_miembro = coalesce(p.arbitro_id, l.arbitro_id)
            or exists (select 1 from miembros m where m.id = p_miembro and m.liga_id = l.id
                                                  and m.rol = 'admin' and m.estado = 'activo')))
$$;

create or replace function _arbitro_puede(p_partido uuid, p_miembro uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select p_miembro is not null and (_arbitro_oficial(p_partido, p_miembro) or puede_rellenar_acta(p_partido, p_miembro))
$$;

create or replace function arbitro_puedo(p_partido uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from partidos p where p.id = p_partido and p.estado in ('equipos_hechos', 'post_partido')
                   and _arbitro_puede(p_partido, mi_miembro(p.liga_id)))
$$;

-- Todo lo que necesita la pantalla del árbitro, en una llamada (el reloj tiene poca batería y poca red).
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
                                                             'minuto', a.minuto, 'borrado', a.borrado,
                                                             'creado', a.creado_en) order by a.creado_en)
                           from arbitro_eventos a where a.partido_id = p_partido), '[]'));
end $$;

-- Partidos de hoy (±18 h) que puedo arbitrar, de todas mis ligas: la primera pantalla del reloj.
create or replace function arbitro_mis_partidos()
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('partido_id', p.id, 'liga', l.nombre, 'fecha', p.fecha_hora,
                                               'estado', p.estado) order by p.fecha_hora), '[]')
    from partidos p join ligas l on l.id = p.liga_id
    join miembros m on m.liga_id = l.id and m.perfil_id = auth.uid() and m.estado = 'activo'
   where p.estado in ('equipos_hechos', 'post_partido')
     and p.fecha_hora between now() - interval '18 hours' and now() + interval '18 hours'
     and _arbitro_puede(p.id, m.id)
$$;

-- Guarda (o corrige) eventos. Idempotente: se puede reenviar la misma lista tras perder la conexión.
create or replace function arbitro_anotar(p_partido uuid, p_eventos jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare p partidos; v_m uuid; v_of boolean; x jsonb; e encuentros; v_id uuid; v_eq smallint; v_rival smallint;
        v_autor uuid; v_asis uuid; v_tipo text; v_prev arbitro_eventos; k int := 0;
begin
  select * into p from partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  v_m := mi_miembro(p.liga_id);
  if not _arbitro_puede(p_partido, v_m) then raise exception 'No puedes arbitrar este partido'; end if;
  if p.estado not in ('equipos_hechos', 'post_partido') then raise exception 'El acta de este partido ya está cerrada'; end if;
  v_of := _arbitro_oficial(p_partido, v_m);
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
    if v_tipo = 'gol' then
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

    insert into arbitro_eventos (id, partido_id, n, equipo, tipo, autor_id, asistente_id, minuto, borrado, creado_por, creado_en)
    values (v_id, p_partido, e.n, v_eq, v_tipo, v_autor, v_asis, (x ->> 'minuto')::smallint,
            coalesce((x ->> 'borrado')::boolean, false), v_m, coalesce((x ->> 'creado')::timestamptz, now()))
    on conflict (id) do update
      set n = excluded.n, equipo = excluded.equipo, tipo = excluded.tipo, autor_id = excluded.autor_id,
          asistente_id = excluded.asistente_id, minuto = excluded.minuto, borrado = excluded.borrado,
          actualizado_en = now();
    k := k + 1;
  end loop;
  return k;
end $$;

-- Fija un dato del acta como resuelto (lo mismo que hace fijar_dato, sin exigir admin: lo llama el árbitro oficial).
create or replace function _arbitro_fijar(p_partido uuid, p_tipo text, p_n smallint, p_sujeto uuid, p_campo text,
                                          p_valor smallint, p_por uuid)
returns void language plpgsql security definer set search_path = public as $$
declare d disputas;
begin
  select * into d from disputas
   where partido_id = p_partido and tipo = p_tipo and campo = p_campo
     and coalesce(n, 0) = coalesce(p_n, 0) and sujeto_id is not distinct from p_sujeto;
  delete from disputas
   where partido_id = p_partido and tipo = p_tipo and campo = p_campo
     and coalesce(n, 0) = coalesce(p_n, 0) and sujeto_id is not distinct from p_sujeto;
  insert into disputas (partido_id, tipo, n, sujeto_id, campo, valores, valor_propuesto, num_reportes,
                        resuelta, valor_final, resuelta_por, resuelta_en)
  values (p_partido, p_tipo, p_n, p_sujeto, p_campo, coalesce(d.valores, '{}'::jsonb), d.valor_propuesto,
          coalesce(d.num_reportes, 0), true, p_valor, p_por, now());
end $$;
revoke execute on function _arbitro_fijar(uuid, text, smallint, uuid, text, smallint, uuid) from public, anon, authenticated;

-- Fin del partido: lo da por jugado si hace falta y envía el acta.
-- [p_encuentros]: encuentros que ha seguido el árbitro (null = todos). Los demás los rellena la gente como siempre.
create or replace function arbitro_enviar(p_partido uuid, p_encuentros smallint[] default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare p partidos; l ligas; v_m uuid; v_of boolean; v_claims text; v_sub text; e record; j record;
        v_res jsonb := '[]'; v_jug jsonb := '[]'; v_todos boolean; v_sin_autor smallint[]; v_parte boolean := false;
begin
  select * into p from partidos where id = p_partido for update;
  if not found then raise exception 'Partido no encontrado'; end if;
  select * into l from ligas where id = p.liga_id;
  v_m := mi_miembro(p.liga_id);
  if not _arbitro_puede(p_partido, v_m) then raise exception 'No puedes arbitrar este partido'; end if;
  v_of := _arbitro_oficial(p_partido, v_m);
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
                  (select count(*) from arbitro_eventos a where a.partido_id = p_partido and a.n = en.n and not a.borrado
                      and a.equipo = en.equipo_local)::smallint gl,
                  (select count(*) from arbitro_eventos a where a.partido_id = p_partido and a.n = en.n and not a.borrado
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
   where partido_id = p_partido and not borrado and tipo = 'gol' and autor_id is null and n = any(p_encuentros);

  for j in select c.miembro_id, c.equipo,
                  (select count(*) from arbitro_eventos a where a.partido_id = p_partido and not a.borrado and a.n = any(p_encuentros)
                      and a.tipo = 'gol' and a.autor_id = c.miembro_id)::smallint g,
                  (select count(*) from arbitro_eventos a where a.partido_id = p_partido and not a.borrado and a.n = any(p_encuentros)
                      and a.tipo = 'gol' and a.asistente_id = c.miembro_id)::smallint a,
                  (select count(*) from arbitro_eventos a where a.partido_id = p_partido and not a.borrado and a.n = any(p_encuentros)
                      and a.tipo = 'autogol' and a.autor_id = c.miembro_id)::smallint ag
             from convocatorias c
            where c.partido_id = p_partido and c.estado = 'confirmado' and c.equipo is not null loop
    v_jug := v_jug || jsonb_build_object('sujeto_id', j.miembro_id,
                        'goles', case when j.g = 0 and j.equipo = any(v_sin_autor) then null else j.g end,
                        'asistencias', j.a, 'autogoles', j.ag);
    if v_of and v_todos then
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

-- Vincular el reloj: el móvil pide un código; el reloj lo canjea en la función «acceso» (con la clave de servicio).
create or replace function reloj_codigo()
returns text language plpgsql security definer set search_path = public, extensions as $$
declare v_uid uuid := auth.uid(); v_cod text;
begin
  if v_uid is null then raise exception 'Inicia sesión'; end if;
  delete from reloj_codigos where perfil_id = v_uid or expira < now();
  loop
    v_cod := lpad((('x' || encode(gen_random_bytes(4), 'hex'))::bit(32)::bigint % 100000000)::text, 8, '0');
    exit when not exists (select 1 from reloj_codigos where codigo = v_cod);
  end loop;
  insert into reloj_codigos (codigo, perfil_id, expira) values (v_cod, v_uid, now() + interval '10 minutes');
  return v_cod;
end $$;

create or replace function reloj_canjear(p_codigo text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  delete from reloj_codigos where codigo = regexp_replace(coalesce(p_codigo, ''), '\D', '', 'g') and expira > now()
  returning perfil_id into v;
  return v;
end $$;
revoke execute on function reloj_canjear(text) from public, anon, authenticated;
grant execute on function reloj_canjear(text) to service_role;
revoke execute on function arbitro_datos(uuid), arbitro_anotar(uuid, jsonb), arbitro_enviar(uuid, smallint[]),
  arbitro_mis_partidos(), arbitro_puedo(uuid), reloj_codigo() from anon;
