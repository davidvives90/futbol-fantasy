-- 0103 · Torneos (primera versión): un organizador crea un torneo con divisiones, los equipos se inscriben
-- (una liga de la app o un equipo suelto), se genera el calendario y se apuntan resultados.
-- La clasificación es completa: PJ, G, E, P, goles, diferencia, puntos, tarjetas y últimos 5,
-- con los desempates en el orden que elige el organizador.
-- Todo va por funciones: las tablas no se leen directamente.

create table if not exists torneos (
  id                uuid primary key default gen_random_uuid(),
  nombre            text not null check (length(trim(nombre)) between 3 and 60),
  deporte           text not null default 'futbol' references deportes(id),
  organizador       uuid not null references perfiles(id) on delete cascade,
  codigo            text unique not null default upper(substr(md5(gen_random_uuid()::text), 1, 6)),
  vueltas           smallint not null default 1 check (vueltas between 1 and 2),
  pts_victoria      smallint not null default 3 check (pts_victoria between 0 and 10),
  pts_empate        smallint not null default 1 check (pts_empate between 0 and 10),
  pts_derrota       smallint not null default 0 check (pts_derrota between 0 and 10),
  desempates        text[] not null default '{directo,diferencia,goles_favor,juego_limpio}',
  cuota_equipo      numeric(8,2) not null default 0 check (cuota_equipo >= 0),
  jugadores_min     smallint not null default 5 check (jugadores_min between 1 and 60),
  jugadores_max     smallint not null default 20 check (jugadores_max between 1 and 60),
  inscripcion_hasta date,
  estado            text not null default 'inscripcion' check (estado in ('inscripcion', 'en_curso', 'terminado')),
  creado_en         timestamptz not null default now(),
  check (jugadores_min <= jugadores_max),
  check (desempates <@ array['directo', 'diferencia', 'goles_favor', 'juego_limpio'])
);

create table if not exists torneo_divisiones (
  id        uuid primary key default gen_random_uuid(),
  torneo_id uuid not null references torneos(id) on delete cascade,
  nombre    text not null check (length(trim(nombre)) between 1 and 40),
  orden     smallint not null,
  suben     smallint not null default 0 check (suben between 0 and 10),
  bajan     smallint not null default 0 check (bajan between 0 and 10),
  unique (torneo_id, orden)
);

create table if not exists torneo_equipos (
  id          uuid primary key default gen_random_uuid(),
  torneo_id   uuid not null references torneos(id) on delete cascade,
  division_id uuid references torneo_divisiones(id) on delete set null,
  nombre      text not null check (length(trim(nombre)) between 2 and 40),
  liga_id     uuid references ligas(id) on delete set null,
  delegado    uuid references perfiles(id) on delete set null,
  estado      text not null default 'pendiente' check (estado in ('pendiente', 'inscrito')),
  pagado      boolean not null default false,
  jugadores   smallint not null default 0,
  creado_en   timestamptz not null default now(),
  unique (torneo_id, liga_id)
);

create table if not exists torneo_partidos (
  id              uuid primary key default gen_random_uuid(),
  torneo_id       uuid not null references torneos(id) on delete cascade,
  division_id     uuid references torneo_divisiones(id) on delete cascade,
  jornada         smallint not null,
  local           uuid not null references torneo_equipos(id) on delete cascade,
  visitante       uuid not null references torneo_equipos(id) on delete cascade,
  fecha_hora      timestamptz,
  campo           text,
  goles_local     smallint check (goles_local >= 0),
  goles_visitante smallint check (goles_visitante >= 0),
  tarjetas_local     smallint not null default 0 check (tarjetas_local >= 0),
  tarjetas_visitante smallint not null default 0 check (tarjetas_visitante >= 0),
  check (local <> visitante),
  check ((goles_local is null) = (goles_visitante is null))
);
create index if not exists torneo_partidos_torneo on torneo_partidos (torneo_id, jornada);

alter table torneos enable row level security;
alter table torneo_divisiones enable row level security;
alter table torneo_equipos enable row level security;
alter table torneo_partidos enable row level security;
revoke all on torneos, torneo_divisiones, torneo_equipos, torneo_partidos from anon, authenticated;

-- ¿Puedo ver el torneo? El organizador, los delegados y los jugadores de las ligas inscritas.
create or replace function es_de_torneo(p_torneo uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from torneos where id = p_torneo and organizador = auth.uid())
      or exists (select 1 from torneo_equipos e where e.torneo_id = p_torneo
                   and (e.delegado = auth.uid()
                        or exists (select 1 from miembros m where m.liga_id = e.liga_id
                                     and m.perfil_id = auth.uid() and m.estado = 'activo')))
$$;

create or replace function exigir_organizador(p_torneo uuid) returns torneos
language plpgsql stable security definer set search_path = public as $$
declare t torneos;
begin
  select * into t from torneos where id = p_torneo;
  if not found then raise exception 'Torneo no encontrado'; end if;
  if t.organizador is distinct from auth.uid() then raise exception 'Solo el organizador puede hacerlo'; end if;
  return t;
end $$;

-- Crear: p = {nombre, deporte, vueltas, pts_victoria, pts_empate, pts_derrota, desempates[], cuota_equipo,
--             jugadores_min, jugadores_max, inscripcion_hasta, divisiones: [{nombre, suben, bajan}]}
create or replace function crear_torneo(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; d jsonb; i int := 0;
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  if not exists (select 1 from perfiles where id = auth.uid()) then raise exception 'Completa tu perfil antes'; end if;
  insert into torneos (nombre, deporte, organizador, vueltas, pts_victoria, pts_empate, pts_derrota, desempates,
                       cuota_equipo, jugadores_min, jugadores_max, inscripcion_hasta)
  values (trim(p ->> 'nombre'), coalesce(p ->> 'deporte', 'futbol'), auth.uid(),
          coalesce((p ->> 'vueltas')::smallint, 1),
          coalesce((p ->> 'pts_victoria')::smallint, 3), coalesce((p ->> 'pts_empate')::smallint, 1),
          coalesce((p ->> 'pts_derrota')::smallint, 0),
          coalesce((select array_agg(x) from jsonb_array_elements_text(p -> 'desempates') x),
                   '{directo,diferencia,goles_favor,juego_limpio}'),
          coalesce((p ->> 'cuota_equipo')::numeric, 0),
          coalesce((p ->> 'jugadores_min')::smallint, 5), coalesce((p ->> 'jugadores_max')::smallint, 20),
          (p ->> 'inscripcion_hasta')::date)
  returning id into v_id;
  for d in select * from jsonb_array_elements(coalesce(p -> 'divisiones', '[]')) loop
    i := i + 1;
    insert into torneo_divisiones (torneo_id, nombre, orden, suben, bajan)
    values (v_id, trim(d ->> 'nombre'), i, coalesce((d ->> 'suben')::smallint, 0), coalesce((d ->> 'bajan')::smallint, 0));
  end loop;
  if i = 0 then
    insert into torneo_divisiones (torneo_id, nombre, orden) values (v_id, 'Única', 1);
  end if;
  return v_id;
end $$;

-- Mis torneos: los que organizo y en los que juega mi equipo
create or replace function mis_torneos() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', t.id, 'nombre', t.nombre, 'deporte', t.deporte, 'estado', t.estado,
           'organizo', t.organizador = auth.uid(),
           'equipos', (select count(*) from torneo_equipos e where e.torneo_id = t.id and e.estado = 'inscrito'),
           'mi_equipo', (select e.nombre from torneo_equipos e where e.torneo_id = t.id
                           and (e.delegado = auth.uid() or exists (select 1 from miembros m where m.liga_id = e.liga_id
                                 and m.perfil_id = auth.uid() and m.estado = 'activo')) limit 1))
           order by t.creado_en desc), '[]')
    from torneos t where es_de_torneo(t.id)
$$;

-- Con el código: lo que se ve antes de inscribirse y qué ligas mías (soy admin) pueden apuntarse
create or replace function torneo_info(p_codigo text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t torneos;
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  select * into t from torneos where codigo = upper(trim(p_codigo));
  if not found then raise exception 'Código no válido'; end if;
  return jsonb_build_object(
    'id', t.id, 'nombre', t.nombre, 'deporte', t.deporte, 'cuota_equipo', t.cuota_equipo,
    'jugadores_min', t.jugadores_min, 'jugadores_max', t.jugadores_max, 'inscripcion_hasta', t.inscripcion_hasta,
    'abierta', t.estado = 'inscripcion' and (t.inscripcion_hasta is null or t.inscripcion_hasta >= current_date),
    'equipos', (select count(*) from torneo_equipos e where e.torneo_id = t.id),
    'ya_dentro', es_de_torneo(t.id),
    'mis_ligas', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'nombre', l.nombre) order by l.nombre)
                             from ligas l join miembros m on m.liga_id = l.id
                            where m.perfil_id = auth.uid() and m.rol = 'admin' and m.estado = 'activo'
                              and l.deporte = t.deporte
                              and not exists (select 1 from torneo_equipos e where e.torneo_id = t.id and e.liga_id = l.id)),
                          '[]'));
end $$;

-- Inscribir un equipo: una liga mía (me traigo la plantilla) o un equipo suelto con nombre
create or replace function inscribir_equipo(p_codigo text, p_nombre text, p_liga uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare t torneos; l ligas; v_id uuid; v_nombre text := trim(coalesce(p_nombre, '')); v_jug int := 0;
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  select * into t from torneos where codigo = upper(trim(p_codigo));
  if not found then raise exception 'Código no válido'; end if;
  if t.estado <> 'inscripcion' or (t.inscripcion_hasta is not null and t.inscripcion_hasta < current_date) then
    raise exception 'La inscripción está cerrada';
  end if;
  if p_liga is not null then
    perform exigir_admin(p_liga);
    select * into l from ligas where id = p_liga;
    if l.deporte <> t.deporte then raise exception 'Tu liga es de otro deporte'; end if;
    if exists (select 1 from torneo_equipos where torneo_id = t.id and liga_id = p_liga) then
      raise exception 'Esta liga ya está inscrita';
    end if;
    if v_nombre = '' then v_nombre := l.nombre; end if;
    select count(*) into v_jug from miembros
     where liga_id = p_liga and not espectador and estado in ('activo', 'pendiente_registro');
  end if;
  if length(v_nombre) < 2 then raise exception 'Pon un nombre al equipo'; end if;
  if exists (select 1 from torneo_equipos where torneo_id = t.id and lower(nombre) = lower(v_nombre)) then
    raise exception 'Ya hay un equipo con ese nombre';
  end if;
  insert into torneo_equipos (torneo_id, nombre, liga_id, delegado, jugadores,
                              division_id, estado)
  values (t.id, left(v_nombre, 40), p_liga, auth.uid(), v_jug,
          (select id from torneo_divisiones where torneo_id = t.id order by orden limit 1),
          case when t.organizador = auth.uid() then 'inscrito' else 'pendiente' end)
  returning id into v_id;
  return v_id;
end $$;

-- El organizador gestiona un equipo: aceptar · pagado · no_pagado · division · quitar
create or replace function torneo_equipo_accion(p_equipo uuid, p_accion text, p_division uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare e torneo_equipos;
begin
  select * into e from torneo_equipos where id = p_equipo;
  if not found then raise exception 'Equipo no encontrado'; end if;
  perform exigir_organizador(e.torneo_id);
  case p_accion
    when 'aceptar' then update torneo_equipos set estado = 'inscrito' where id = p_equipo;
    when 'pagado' then update torneo_equipos set pagado = true where id = p_equipo;
    when 'no_pagado' then update torneo_equipos set pagado = false where id = p_equipo;
    when 'division' then
      if not exists (select 1 from torneo_divisiones where id = p_division and torneo_id = e.torneo_id) then
        raise exception 'División no encontrada';
      end if;
      if exists (select 1 from torneo_partidos where local = p_equipo or visitante = p_equipo) then
        raise exception 'Ya tiene partidos: vuelve a generar el calendario antes de cambiarlo';
      end if;
      update torneo_equipos set division_id = p_division where id = p_equipo;
    when 'quitar' then
      if exists (select 1 from torneo_partidos where (local = p_equipo or visitante = p_equipo) and goles_local is not null) then
        raise exception 'Ya ha jugado partidos: no se puede quitar';
      end if;
      delete from torneo_equipos where id = p_equipo;
    else raise exception 'Acción no válida';
  end case;
end $$;

-- Calendario automático (todos contra todos, método del círculo) por división.
-- p_inicio: día de la 1.ª jornada; cada jornada, p_dias después. Los partidos de una jornada llenan
-- las franjas (hora × campo) en orden; si no caben, quedan sin hora para moverlos a mano.
create or replace function torneo_generar_calendario(p_torneo uuid, p_inicio date, p_campos text[],
                                                     p_horas text[], p_dias smallint default 7) returns int
language plpgsql security definer set search_path = public as $$
declare t torneos; d record; eq uuid[]; n int; r int; k int; a uuid; b uuid; v int; j int;
        slot int; total int := 0; ncampos int; nhoras int; v_rondas int;
begin
  t := exigir_organizador(p_torneo);
  if exists (select 1 from torneo_partidos where torneo_id = p_torneo and goles_local is not null) then
    raise exception 'Ya hay resultados: el calendario no se puede rehacer';
  end if;
  ncampos := greatest(coalesce(array_length(p_campos, 1), 0), 1);
  nhoras := coalesce(array_length(p_horas, 1), 0);
  delete from torneo_partidos where torneo_id = p_torneo;
  create temp table if not exists _cal (jornada int, division uuid, l uuid, v uuid) on commit drop;
  delete from _cal;
  for d in select * from torneo_divisiones where torneo_id = p_torneo order by orden loop
    select array_agg(id order by random()) into eq from torneo_equipos
     where torneo_id = p_torneo and division_id = d.id and estado = 'inscrito';
    n := coalesce(array_length(eq, 1), 0);
    if n < 2 then continue; end if;
    if n % 2 = 1 then eq := eq || null::uuid; n := n + 1; end if;
    v_rondas := n - 1;
    for v in 1 .. t.vueltas loop
      for r in 0 .. v_rondas - 1 loop
        for k in 0 .. n / 2 - 1 loop
          a := eq[1 + k]; b := eq[n - k];
          if a is not null and b is not null then
            -- alterna casa y fuera; en la vuelta, al revés
            if ((r + k) % 2 = 0) = (v = 1) then
              insert into _cal values ((v - 1) * v_rondas + r + 1, d.id, a, b);
            else
              insert into _cal values ((v - 1) * v_rondas + r + 1, d.id, b, a);
            end if;
          end if;
        end loop;
        -- rota todos menos el primero
        eq := array[eq[1]] || eq[n:n] || eq[2:n - 1];
      end loop;
    end loop;
  end loop;
  for j in select distinct jornada from _cal order by 1 loop
    slot := 0;
    insert into torneo_partidos (torneo_id, division_id, jornada, local, visitante, fecha_hora, campo)
    select p_torneo, c.division, c.jornada, c.l, c.v,
           case when nhoras > 0 and (c.rn - 1) / ncampos < nhoras
                then ((p_inicio + (j - 1) * coalesce(p_dias, 7))::text || ' ' ||
                      p_horas[1 + ((c.rn - 1) / ncampos)::int])::timestamp at time zone 'Europe/Madrid' end,
           case when array_length(p_campos, 1) > 0 then p_campos[1 + ((c.rn - 1) % ncampos)::int] end
      from (select x.*, row_number() over (order by d2.orden, x.l) as rn
              from _cal x join torneo_divisiones d2 on d2.id = x.division where x.jornada = j) c;
    get diagnostics slot = row_count;
    total := total + slot;
  end loop;
  update torneos set estado = 'en_curso' where id = p_torneo and total > 0;
  return total;
end $$;

-- Resultado (o borrarlo con nulls), y mover fecha / campo
create or replace function torneo_resultado(p_partido uuid, p_local smallint, p_visitante smallint,
                                            p_tarjetas_local smallint default 0, p_tarjetas_visitante smallint default 0)
returns void language plpgsql security definer set search_path = public as $$
declare p torneo_partidos;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_organizador(p.torneo_id);
  update torneo_partidos set goles_local = p_local, goles_visitante = p_visitante,
         tarjetas_local = coalesce(p_tarjetas_local, 0), tarjetas_visitante = coalesce(p_tarjetas_visitante, 0)
   where id = p_partido;
end $$;

create or replace function torneo_mover_partido(p_partido uuid, p_fecha timestamptz, p_campo text) returns void
language plpgsql security definer set search_path = public as $$
declare p torneo_partidos;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_organizador(p.torneo_id);
  update torneo_partidos set fecha_hora = p_fecha, campo = nullif(trim(p_campo), '') where id = p_partido;
end $$;

-- Clasificación de una división, ya ordenada con los desempates del torneo.
-- «directo» = puntos entre los equipos empatados a puntos (mini-liga).
create or replace function torneo_clasificacion(p_division uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t torneos; dv torneo_divisiones;
begin
  select * into dv from torneo_divisiones where id = p_division;
  if not found then raise exception 'División no encontrada'; end if;
  select * into t from torneos where id = dv.torneo_id;
  if not es_de_torneo(t.id) then raise exception 'Torneo no encontrado'; end if;
  return coalesce((
    with jug as (
      select p.*, coalesce(p.fecha_hora, 'infinity') as orden from torneo_partidos p
       where p.division_id = p_division and p.goles_local is not null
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
             coalesce(sum(case when l.gf > l.gc then t.pts_victoria when l.gf = l.gc then t.pts_empate
                               when l.gf < l.gc then t.pts_derrota end), 0) as pts
        from torneo_equipos e left join lado l on l.eq = e.id
       where e.division_id = p_division and e.estado = 'inscrito'
       group by e.id, e.nombre, e.liga_id
    ), h2h as (
      select b.id, coalesce(sum(case when l.gf > l.gc then t.pts_victoria when l.gf = l.gc then t.pts_empate
                                     else t.pts_derrota end), 0) as hp
        from base b
        left join lado l on l.eq = b.id and l.rival in (select b2.id from base b2 where b2.pts = b.pts and b2.id <> b.id)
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
        from base b join h2h h on h.id = b.id left join ult u on u.eq = b.id
    )
    select jsonb_agg(jsonb_build_object(
             'equipo', id, 'nombre', nombre, 'liga_id', liga_id, 'pj', pj, 'g', g, 'e', e_, 'p', p_,
             'gf', gf, 'gc', gc, 'dif', gf - gc, 'pts', pts, 'tarjetas', tj, 'ultimos', coalesce(u, ''))
             order by pts desc, c1 desc nulls last, c2 desc nulls last, c3 desc nulls last, c4 desc nulls last, nombre)
      from crit), '[]');
end $$;

-- Todo el torneo de una vez (cabecera, divisiones, equipos y partidos)
create or replace function torneo_detalle(p_torneo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t torneos;
begin
  select * into t from torneos where id = p_torneo;
  if not found or not es_de_torneo(p_torneo) then raise exception 'Torneo no encontrado'; end if;
  return jsonb_build_object(
    'torneo', to_jsonb(t) - 'organizador' || jsonb_build_object('organizo', t.organizador = auth.uid(),
               'organizador_nombre', (select coalesce(nullif(trim(apodo), ''), nombre) from perfiles where id = t.organizador)),
    'divisiones', coalesce((select jsonb_agg(to_jsonb(d) order by d.orden) from torneo_divisiones d where d.torneo_id = p_torneo), '[]'),
    'equipos', coalesce((select jsonb_agg(jsonb_build_object(
                  'id', e.id, 'nombre', e.nombre, 'division_id', e.division_id, 'liga_id', e.liga_id,
                  'estado', e.estado, 'pagado', e.pagado, 'jugadores', e.jugadores,
                  'mio', e.delegado = auth.uid() or exists (select 1 from miembros m where m.liga_id = e.liga_id
                           and m.perfil_id = auth.uid() and m.estado = 'activo'),
                  'delegado', (select coalesce(nullif(trim(apodo), ''), nombre) from perfiles where id = e.delegado))
                  order by e.creado_en) from torneo_equipos e where e.torneo_id = p_torneo), '[]'),
    'partidos', coalesce((select jsonb_agg(to_jsonb(p) order by p.jornada, p.fecha_hora nulls last)
                            from torneo_partidos p where p.torneo_id = p_torneo), '[]'));
end $$;

create or replace function torneo_editar(p_torneo uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform exigir_organizador(p_torneo);
  update torneos set
    nombre = coalesce(trim(p ->> 'nombre'), nombre),
    estado = coalesce(p ->> 'estado', estado),
    inscripcion_hasta = case when p ? 'inscripcion_hasta' then (p ->> 'inscripcion_hasta')::date else inscripcion_hasta end,
    cuota_equipo = coalesce((p ->> 'cuota_equipo')::numeric, cuota_equipo)
   where id = p_torneo;
end $$;

create or replace function torneo_borrar(p_torneo uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform exigir_organizador(p_torneo);
  delete from torneos where id = p_torneo;
end $$;

do $$
declare f text;
begin
  foreach f in array array['es_de_torneo(uuid)', 'exigir_organizador(uuid)', 'crear_torneo(jsonb)', 'mis_torneos()',
    'torneo_info(text)', 'inscribir_equipo(text,text,uuid)', 'torneo_equipo_accion(uuid,text,uuid)',
    'torneo_generar_calendario(uuid,date,text[],text[],smallint)', 'torneo_resultado(uuid,smallint,smallint,smallint,smallint)',
    'torneo_mover_partido(uuid,timestamptz,text)', 'torneo_clasificacion(uuid)', 'torneo_detalle(uuid)',
    'torneo_editar(uuid,jsonb)', 'torneo_borrar(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
