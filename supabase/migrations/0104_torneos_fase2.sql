-- 0104 · Torneos, segunda parte:
--  · Formatos: liga, grupos + eliminatorias y eliminatoria directa.
--  · Playoffs / cuadro: 2, 4, 8 o 16 equipos, ida y vuelta (menos la final), 3.er puesto y penaltis.
--    Cuando se completa una ronda, la siguiente se crea sola.
--  · Nueva temporada: copia el torneo aplicando ascensos y descensos según la clasificación.
--  · Voy / No voy de los jugadores de las ligas inscritas en cada partido del torneo.
--  · Goleadores y asistentes (los apunta el organizador o el delegado de cada equipo) y su ranking.

alter table torneos add column if not exists formato text not null default 'liga'
  check (formato in ('liga', 'grupos', 'eliminatoria'));

alter table torneos add column if not exists playoff_ida_vuelta boolean not null default false;
alter table torneos add column if not exists playoff_tercer boolean not null default false;

alter table torneo_partidos add column if not exists fase text not null default 'liga' check (fase in ('liga', 'playoff'));
alter table torneo_partidos add column if not exists ronda smallint;          -- equipos que quedan: 16, 8, 4, 2; 0 = 3.er puesto
alter table torneo_partidos add column if not exists llave smallint;          -- posición en el cuadro
alter table torneo_partidos add column if not exists vuelta boolean not null default false;
alter table torneo_partidos add column if not exists penaltis_local smallint check (penaltis_local >= 0);
alter table torneo_partidos add column if not exists penaltis_visitante smallint check (penaltis_visitante >= 0);

create table if not exists torneo_asistencia (
  partido_id uuid not null references torneo_partidos(id) on delete cascade,
  equipo_id  uuid not null references torneo_equipos(id) on delete cascade,
  miembro_id uuid not null references miembros(id) on delete cascade,
  va         boolean not null,
  primary key (partido_id, miembro_id)
);

create table if not exists torneo_goles (
  id          uuid primary key default gen_random_uuid(),
  partido_id  uuid not null references torneo_partidos(id) on delete cascade,
  equipo_id   uuid not null references torneo_equipos(id) on delete cascade,
  miembro_id  uuid references miembros(id) on delete set null,
  nombre      text not null check (length(trim(nombre)) between 1 and 40),
  goles       smallint not null default 0 check (goles between 0 and 50),
  asistencias smallint not null default 0 check (asistencias between 0 and 50)
);
create index if not exists torneo_goles_partido on torneo_goles (partido_id);

alter table torneo_asistencia enable row level security;
alter table torneo_goles enable row level security;
revoke all on torneo_asistencia, torneo_goles from anon, authenticated;

-- El calendario de liga ya no toca los partidos de playoff
create or replace function torneo_generar_calendario(p_torneo uuid, p_inicio date, p_campos text[],
                                                     p_horas text[], p_dias smallint default 7) returns int
language plpgsql security definer set search_path = public as $$
declare t torneos; d record; eq uuid[]; n int; r int; k int; a uuid; b uuid; v int; j int;
        slot int; total int := 0; ncampos int; nhoras int; v_rondas int;
begin
  t := exigir_organizador(p_torneo);
  if t.formato = 'eliminatoria' then raise exception 'En una eliminatoria se crea el cuadro, no la liga'; end if;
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
            if ((r + k) % 2 = 0) = (v = 1) then
              insert into _cal values ((v - 1) * v_rondas + r + 1, d.id, a, b);
            else
              insert into _cal values ((v - 1) * v_rondas + r + 1, d.id, b, a);
            end if;
          end if;
        end loop;
        eq := array[eq[1]] || eq[n:n] || eq[2:n - 1];
      end loop;
    end loop;
  end loop;
  for j in select distinct jornada from _cal order by 1 loop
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

-- Crea las llaves de una ronda: pares (a, b) en orden; ida (y vuelta si toca)
create or replace function _torneo_crear_ronda(p_torneo uuid, p_ronda int, p_pares uuid[], p_ida_vuelta boolean,
                                               p_fecha timestamptz, p_campo text) returns void
language plpgsql security definer set search_path = public as $$
declare k int; v_jornada int;
begin
  select coalesce(max(jornada), 0) + 1 into v_jornada from torneo_partidos where torneo_id = p_torneo;
  for k in 1 .. coalesce(array_length(p_pares, 1), 0) / 2 loop
    insert into torneo_partidos (torneo_id, jornada, fase, ronda, llave, local, visitante, fecha_hora, campo)
    values (p_torneo, v_jornada, 'playoff', p_ronda, k, p_pares[2 * k - 1], p_pares[2 * k], p_fecha, p_campo);
    if p_ida_vuelta and p_ronda > 2 then
      insert into torneo_partidos (torneo_id, jornada, fase, ronda, llave, vuelta, local, visitante, fecha_hora, campo)
      values (p_torneo, v_jornada + 1, 'playoff', p_ronda, k, true, p_pares[2 * k], p_pares[2 * k - 1],
              p_fecha + interval '7 days', p_campo);
    end if;
  end loop;
end $$;

-- Playoffs / cuadro. p_por_division: cuántos pasan de cada división o grupo (en eliminatoria, todos).
-- Los cruces: 1.º contra último, y los grupos se cruzan (1.º A contra 2.º B).
create or replace function torneo_generar_playoffs(p_torneo uuid, p_por_division smallint, p_ida_vuelta boolean,
                                                   p_tercer boolean, p_fecha timestamptz, p_campo text) returns int
language plpgsql security definer set search_path = public as $$
declare t torneos; d record; v_cl jsonb; sembrados uuid[] := '{}'; n int; orden int[] := array[1, 2];
        nuevo int[]; x int; pares uuid[] := '{}'; pos int;
begin
  t := exigir_organizador(p_torneo);
  if exists (select 1 from torneo_partidos where torneo_id = p_torneo and fase = 'playoff' and goles_local is not null) then
    raise exception 'Los playoffs ya han empezado';
  end if;
  if t.formato <> 'eliminatoria' and exists (select 1 from torneo_partidos where torneo_id = p_torneo and fase = 'liga'
                                                and goles_local is null) then
    raise exception 'Faltan resultados de la liga';
  end if;
  delete from torneo_partidos where torneo_id = p_torneo and fase = 'playoff';
  if t.formato = 'eliminatoria' then
    select array_agg(id order by random()) into sembrados from torneo_equipos where torneo_id = p_torneo and estado = 'inscrito';
  else
    -- por puesto: todos los 1.º (en orden de división), luego todos los 2.º…
    for pos in 0 .. greatest(p_por_division, 1) - 1 loop
      for d in select * from torneo_divisiones where torneo_id = p_torneo order by orden loop
        v_cl := torneo_clasificacion(d.id);
        if jsonb_array_length(v_cl) > pos then
          sembrados := sembrados || (v_cl -> pos ->> 'equipo')::uuid;
        end if;
      end loop;
    end loop;
  end if;
  n := coalesce(array_length(sembrados, 1), 0);
  if n not in (2, 4, 8, 16, 32) then
    raise exception 'Para el cuadro hacen falta 2, 4, 8, 16 o 32 equipos (ahora salen %)', n;
  end if;
  -- orden del cuadro para que 1.º y 2.º solo se crucen en la final: 1-8, 4-5, 2-7, 3-6…
  while array_length(orden, 1) < n loop
    nuevo := '{}';
    foreach x in array orden loop
      nuevo := nuevo || x || (2 * array_length(orden, 1) + 1 - x);
    end loop;
    orden := nuevo;
  end loop;
  foreach x in array orden loop
    pares := pares || sembrados[x];
  end loop;
  update torneos set estado = 'en_curso', playoff_ida_vuelta = p_ida_vuelta, playoff_tercer = p_tercer where id = p_torneo;
  perform _torneo_crear_ronda(p_torneo, n, pares, p_ida_vuelta, p_fecha, p_campo);
  return n;
end $$;

-- Ganador y perdedor de una llave (null si falta algo: resultado o penaltis)
create or replace function _torneo_llave(p_torneo uuid, p_ronda int, p_llave int)
returns table (ganador uuid, perdedor uuid)
language plpgsql stable security definer set search_path = public as $$
declare ida torneo_partidos; vta torneo_partidos; ga int; gb int; ult torneo_partidos;
begin
  select * into ida from torneo_partidos where torneo_id = p_torneo and fase = 'playoff' and ronda = p_ronda and llave = p_llave and not vuelta;
  select * into vta from torneo_partidos where torneo_id = p_torneo and fase = 'playoff' and ronda = p_ronda and llave = p_llave and vuelta;
  if ida.id is null or ida.goles_local is null or (vta.id is not null and vta.goles_local is null) then return; end if;
  ga := ida.goles_local + coalesce(vta.goles_visitante, 0);   -- equipo A = local de la ida
  gb := ida.goles_visitante + coalesce(vta.goles_local, 0);
  if vta.id is null then ult := ida; else ult := vta; end if;
  if ga > gb then ganador := ida.local; perdedor := ida.visitante;
  elsif gb > ga then ganador := ida.visitante; perdedor := ida.local;
  elsif ult.penaltis_local is not null and ult.penaltis_local <> ult.penaltis_visitante then
    if ult.penaltis_local > ult.penaltis_visitante then ganador := ult.local; perdedor := ult.visitante;
    else ganador := ult.visitante; perdedor := ult.local; end if;
  else return;
  end if;
  return next;
end $$;

-- Si una ronda está completa, crea la siguiente (y el 3.er puesto tras semifinales). Si la final está, termina.
create or replace function _torneo_avanzar(p_torneo uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t torneos; r int; k int; g uuid; p uuid; ganadores uuid[] := '{}'; perdedores uuid[] := '{}'; v_fecha timestamptz;
        v_campo text;
begin
  select * into t from torneos where id = p_torneo;
  select min(ronda) into r from torneo_partidos where torneo_id = p_torneo and fase = 'playoff' and ronda >= 2;
  if r is null then return; end if;
  for k in select distinct llave from torneo_partidos where torneo_id = p_torneo and fase = 'playoff' and ronda = r order by 1 loop
    select x.ganador, x.perdedor into g, p from _torneo_llave(p_torneo, r, k) x;
    if g is null then return; end if;
    ganadores := ganadores || g; perdedores := perdedores || p;
  end loop;
  if r = 2 then
    if not exists (select 1 from torneo_partidos where torneo_id = p_torneo and fase = 'playoff' and ronda = 0 and goles_local is null) then
      update torneos set estado = 'terminado' where id = p_torneo;
    end if;
    return;
  end if;
  select max(fecha_hora) + interval '7 days', max(campo) into v_fecha, v_campo
    from torneo_partidos where torneo_id = p_torneo and fase = 'playoff';
  perform _torneo_crear_ronda(p_torneo, r / 2, ganadores, t.playoff_ida_vuelta, v_fecha, v_campo);
  if r = 4 and t.playoff_tercer then
    insert into torneo_partidos (torneo_id, jornada, fase, ronda, llave, local, visitante, fecha_hora, campo)
    select p_torneo, max(jornada), 'playoff', 0, 1, perdedores[1], perdedores[2], v_fecha, v_campo
      from torneo_partidos where torneo_id = p_torneo;
  end if;
end $$;

-- Resultado con penaltis. En playoffs: no se puede tocar si la ronda siguiente ya tiene resultados;
-- si no, se rehace lo que viene después.
drop function if exists torneo_resultado(uuid, smallint, smallint, smallint, smallint);
create or replace function torneo_resultado(p_partido uuid, p_local smallint default null, p_visitante smallint default null,
                                            p_tarjetas_local smallint default 0, p_tarjetas_visitante smallint default 0,
                                            p_penaltis_local smallint default null, p_penaltis_visitante smallint default null)
returns void language plpgsql security definer set search_path = public as $$
declare p torneo_partidos;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_organizador(p.torneo_id);
  if p.fase = 'playoff' and p.ronda > 0 then
    if exists (select 1 from torneo_partidos where torneo_id = p.torneo_id and fase = 'playoff'
                and (ronda between 2 and p.ronda - 1 or (ronda = 0 and p.ronda = 4)) and goles_local is not null) then
      raise exception 'La ronda siguiente ya se ha jugado: no se puede cambiar este resultado';
    end if;
    delete from torneo_partidos where torneo_id = p.torneo_id and fase = 'playoff'
       and (ronda between 2 and p.ronda - 1 or (ronda = 0 and p.ronda >= 4));
    update torneos set estado = 'en_curso' where id = p.torneo_id and estado = 'terminado';
  end if;
  update torneo_partidos set goles_local = p_local, goles_visitante = p_visitante,
         tarjetas_local = coalesce(p_tarjetas_local, 0), tarjetas_visitante = coalesce(p_tarjetas_visitante, 0),
         penaltis_local = case when p_local is not null and p.fase = 'playoff' then p_penaltis_local end,
         penaltis_visitante = case when p_local is not null and p.fase = 'playoff' then p_penaltis_visitante end
   where id = p_partido;
  if p.fase = 'playoff' then perform _torneo_avanzar(p.torneo_id); end if;
end $$;

-- Nueva temporada: mismo torneo con los equipos movidos según suben / bajan. El actual se da por terminado.
create or replace function torneo_nueva_temporada(p_torneo uuid, p_nombre text) returns uuid
language plpgsql security definer set search_path = public as $$
declare t torneos; v_id uuid; d record; v_cl jsonb; n int; i int; destino int; v_div uuid; e torneo_equipos;
        v_max int;
begin
  t := exigir_organizador(p_torneo);
  if exists (select 1 from torneo_partidos where torneo_id = p_torneo and fase = 'liga' and goles_local is null) then
    raise exception 'Faltan resultados de la liga';
  end if;
  insert into torneos (nombre, deporte, organizador, vueltas, pts_victoria, pts_empate, pts_derrota, desempates,
                       cuota_equipo, jugadores_min, jugadores_max, formato, playoff_ida_vuelta, playoff_tercer)
  values (left(trim(coalesce(nullif(trim(p_nombre), ''), t.nombre)), 60), t.deporte, t.organizador, t.vueltas,
          t.pts_victoria, t.pts_empate, t.pts_derrota, t.desempates, t.cuota_equipo, t.jugadores_min, t.jugadores_max,
          t.formato, t.playoff_ida_vuelta, t.playoff_tercer)
  returning id into v_id;
  insert into torneo_divisiones (torneo_id, nombre, orden, suben, bajan)
  select v_id, nombre, orden, suben, bajan from torneo_divisiones where torneo_id = p_torneo;
  select max(orden) into v_max from torneo_divisiones where torneo_id = p_torneo;
  for d in select * from torneo_divisiones where torneo_id = p_torneo order by orden loop
    v_cl := torneo_clasificacion(d.id);
    n := jsonb_array_length(v_cl);
    for i in 0 .. n - 1 loop
      destino := d.orden;
      if t.formato = 'liga' then
        if d.orden > 1 and i < d.suben then destino := d.orden - 1;
        elsif d.orden < v_max and i >= n - d.bajan then destino := d.orden + 1;
        end if;
      end if;
      select id into v_div from torneo_divisiones where torneo_id = v_id and orden = destino;
      select * into e from torneo_equipos where id = (v_cl -> i ->> 'equipo')::uuid;
      insert into torneo_equipos (torneo_id, division_id, nombre, liga_id, delegado, estado, jugadores)
      values (v_id, v_div, e.nombre, e.liga_id, e.delegado, 'inscrito', e.jugadores);
    end loop;
  end loop;
  update torneos set estado = 'terminado' where id = p_torneo;
  return v_id;
end $$;

-- Voy / No voy: un jugador de una liga inscrita, en un partido de su equipo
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
  insert into torneo_asistencia (partido_id, equipo_id, miembro_id, va) values (p_partido, v_eq, v_m, p_va)
  on conflict (partido_id, miembro_id) do update set va = excluded.va;
end $$;

-- Quién puede apuntar los goles de un equipo en un partido: el organizador o el delegado del equipo
create or replace function _torneo_puede_goles(p_partido uuid, p_equipo uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from torneo_partidos p join torneos t on t.id = p.torneo_id
                  where p.id = p_partido and p_equipo in (p.local, p.visitante)
                    and (t.organizador = auth.uid()
                         or exists (select 1 from torneo_equipos e where e.id = p_equipo and e.delegado = auth.uid())))
$$;

-- Plantilla de un equipo (para elegir goleadores): jugadores de su liga, o los nombres ya usados si es suelto
create or replace function torneo_plantilla(p_equipo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e torneo_equipos;
begin
  select * into e from torneo_equipos where id = p_equipo;
  if not found or not es_de_torneo(e.torneo_id) then raise exception 'Equipo no encontrado'; end if;
  if e.liga_id is not null then
    return coalesce((select jsonb_agg(jsonb_build_object('miembro_id', m.id, 'nombre', nombre_miembro(m.id))
                                      order by lower(nombre_miembro(m.id)))
                       from miembros m where m.liga_id = e.liga_id and not m.espectador
                        and m.estado in ('activo', 'pendiente_registro')), '[]');
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('miembro_id', null, 'nombre', n) order by lower(n))
                     from (select distinct nombre n from torneo_goles where equipo_id = p_equipo) x), '[]');
end $$;

-- Guardar los goles de un equipo en un partido (sustituye lo anterior). p_filas: [{miembro_id?, nombre, goles, asistencias}]
create or replace function torneo_guardar_goles(p_partido uuid, p_equipo uuid, p_filas jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare f jsonb; e torneo_equipos; v_m uuid;
begin
  if not _torneo_puede_goles(p_partido, p_equipo) then raise exception 'Solo el organizador o el delegado del equipo'; end if;
  select * into e from torneo_equipos where id = p_equipo;
  delete from torneo_goles where partido_id = p_partido and equipo_id = p_equipo;
  for f in select * from jsonb_array_elements(coalesce(p_filas, '[]')) loop
    v_m := nullif(f ->> 'miembro_id', '')::uuid;
    if v_m is not null and not exists (select 1 from miembros where id = v_m and liga_id = e.liga_id) then
      v_m := null;
    end if;
    if coalesce((f ->> 'goles')::int, 0) + coalesce((f ->> 'asistencias')::int, 0) > 0 then
      insert into torneo_goles (partido_id, equipo_id, miembro_id, nombre, goles, asistencias)
      values (p_partido, p_equipo, v_m,
              left(trim(coalesce(case when v_m is not null then nombre_miembro(v_m) end, f ->> 'nombre')), 40),
              coalesce((f ->> 'goles')::smallint, 0), coalesce((f ->> 'asistencias')::smallint, 0));
    end if;
  end loop;
end $$;

-- Ranking de jugadores del torneo
create or replace function torneo_jugadores(p_torneo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not es_de_torneo(p_torneo) then raise exception 'Torneo no encontrado'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('nombre', x.nombre, 'equipo', x.equipo, 'equipo_id', x.equipo_id,
                                        'goles', x.g, 'asistencias', x.a, 'partidos', x.pj)
                     order by x.g desc, x.a desc, x.nombre)
      from (select max(g.nombre) nombre, e.nombre equipo, e.id equipo_id, sum(g.goles) g, sum(g.asistencias) a,
                   count(distinct g.partido_id) pj
              from torneo_goles g join torneo_equipos e on e.id = g.equipo_id
              join torneo_partidos p on p.id = g.partido_id
             where p.torneo_id = p_torneo
             group by e.id, e.nombre, coalesce(g.miembro_id::text, lower(trim(g.nombre)))) x), '[]');
end $$;

-- Goles de un partido
create or replace function torneo_goles_partido(p_partido uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p torneo_partidos;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found or not es_de_torneo(p.torneo_id) then raise exception 'Partido no encontrado'; end if;
  return jsonb_build_object(
    'filas', coalesce((select jsonb_agg(jsonb_build_object('equipo_id', equipo_id, 'miembro_id', miembro_id, 'nombre', nombre,
                                                          'goles', goles, 'asistencias', asistencias) order by goles desc, nombre)
                         from torneo_goles where partido_id = p_partido), '[]'),
    'puedo_local', _torneo_puede_goles(p_partido, p.local),
    'puedo_visitante', _torneo_puede_goles(p_partido, p.visitante));
end $$;

-- Detalle: añade la asistencia de mis equipos y si soy delegado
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
                  'delegado_yo', e.delegado = auth.uid(),
                  'mio', e.delegado = auth.uid() or exists (select 1 from miembros m where m.liga_id = e.liga_id
                           and m.perfil_id = auth.uid() and m.estado = 'activo'),
                  'juego', exists (select 1 from miembros m where m.liga_id = e.liga_id and m.perfil_id = auth.uid()
                           and m.estado = 'activo' and not m.espectador),
                  'delegado', (select coalesce(nullif(trim(apodo), ''), nombre) from perfiles where id = e.delegado))
                  order by e.creado_en) from torneo_equipos e where e.torneo_id = p_torneo), '[]'),
    'partidos', coalesce((select jsonb_agg(to_jsonb(p) order by p.jornada, p.fecha_hora nulls last)
                            from torneo_partidos p where p.torneo_id = p_torneo), '[]'),
    'asistencia', coalesce((select jsonb_agg(jsonb_build_object('partido', x.partido_id, 'equipo', x.equipo_id,
                                                               'van', x.van, 'no_van', x.no_van, 'mi', x.mi))
                     from (select a.partido_id, a.equipo_id, count(*) filter (where a.va) van, count(*) filter (where not a.va) no_van,
                                  bool_or(a.va) filter (where m.perfil_id = auth.uid()) mi
                             from torneo_asistencia a join miembros m on m.id = a.miembro_id
                             join torneo_partidos p on p.id = a.partido_id
                            where p.torneo_id = p_torneo
                              and exists (select 1 from miembros yo where yo.liga_id = m.liga_id and yo.perfil_id = auth.uid()
                                            and yo.estado = 'activo')
                            group by a.partido_id, a.equipo_id) x), '[]'));
end $$;

-- crear_torneo con formato
create or replace function crear_torneo(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; d jsonb; i int := 0;
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  if not exists (select 1 from perfiles where id = auth.uid()) then raise exception 'Completa tu perfil antes'; end if;
  insert into torneos (nombre, deporte, organizador, vueltas, pts_victoria, pts_empate, pts_derrota, desempates,
                       cuota_equipo, jugadores_min, jugadores_max, inscripcion_hasta, formato,
                       playoff_ida_vuelta, playoff_tercer)
  values (trim(p ->> 'nombre'), coalesce(p ->> 'deporte', 'futbol'), auth.uid(),
          coalesce((p ->> 'vueltas')::smallint, 1),
          coalesce((p ->> 'pts_victoria')::smallint, 3), coalesce((p ->> 'pts_empate')::smallint, 1),
          coalesce((p ->> 'pts_derrota')::smallint, 0),
          coalesce((select array_agg(x) from jsonb_array_elements_text(p -> 'desempates') x),
                   '{directo,diferencia,goles_favor,juego_limpio}'),
          coalesce((p ->> 'cuota_equipo')::numeric, 0),
          coalesce((p ->> 'jugadores_min')::smallint, 5), coalesce((p ->> 'jugadores_max')::smallint, 20),
          (p ->> 'inscripcion_hasta')::date, coalesce(p ->> 'formato', 'liga'),
          coalesce((p ->> 'playoff_ida_vuelta')::boolean, false), coalesce((p ->> 'playoff_tercer')::boolean, false))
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

do $$
declare f text;
begin
  foreach f in array array['torneo_generar_playoffs(uuid,smallint,boolean,boolean,timestamptz,text)',
    'torneo_resultado(uuid,smallint,smallint,smallint,smallint,smallint,smallint)', 'torneo_nueva_temporada(uuid,text)',
    'torneo_responder(uuid,boolean)', 'torneo_plantilla(uuid)', 'torneo_guardar_goles(uuid,uuid,jsonb)',
    'torneo_jugadores(uuid)', 'torneo_goles_partido(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['_torneo_crear_ronda(uuid,int,uuid[],boolean,timestamptz,text)', '_torneo_llave(uuid,int,int)',
    '_torneo_avanzar(uuid)', '_torneo_puede_goles(uuid,uuid)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
