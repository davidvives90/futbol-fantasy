-- 0131 · Mi equipo y el partido, solos
--  · Plantillas de hasta 20 (por defecto el doble de los titulares) y copias para que todos puedan llenarla.
--  · La alineación se mantiene de un partido a otro; los huecos los llenan los suplentes y luego los más valiosos.
--  · El partido se abre y se cierra solo: al acabar (hora + duración) se generan los pagos y se abre la votación,
--    que dura ligas.minutos_votacion (1 hora). Sin equipos no se abre: se piden al administrador.
--  · Si falta el acta al cerrar, los puntos esperan. «No se jugó» deshace los pagos.
--  · Por defecto el acta la rellena el árbitro o el administrador y los demás eligen a los tres mejores.

alter table ligas
  add column if not exists minutos_votacion int not null default 60 check (minutos_votacion between 15 and 10080),
  add column if not exists abrir_solo boolean not null default true;
alter table partidos add column if not exists falta_acta boolean not null default false;
alter table ligas drop constraint if exists ligas_max_plantilla_check;
alter table ligas add constraint ligas_max_plantilla_check check (max_plantilla between 1 and 20);
alter table ligas alter column max_plantilla set default 10;

CREATE OR REPLACE FUNCTION public.ajustar_plantilla()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  new.max_plantilla := least(20, greatest(case when tg_op = 'INSERT' then greatest(new.max_plantilla, 2 * new.jugadores_por_equipo) else new.max_plantilla end, new.jugadores_por_equipo + greatest(1, new.suplentes)));
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.copias_formula(p_liga uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with d as (
    select (select count(*) from fantasy_managers fm join miembros m on m.id = fm.miembro_id
             where fm.liga_id = p_liga and m.estado = 'activo') as m,
           (select max_plantilla from ligas where id = p_liga) as n,
           (select count(*) from mercado_jugador mj where mj.liga_id = p_liga
              and mj.miembro_id in (select jugadores_liga(p_liga))) as p)
  select case when p = 0 or m = 0 then 1
              else least(m, greatest(1, ceil(m * n::numeric / p)))::int end
    from d
$function$;

CREATE OR REPLACE FUNCTION public.asegurar_fichas(p_liga uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_c int;
begin
  v_c := coalesce(copias_formula(p_liga), 5);
  update ligas set copias_por_jugador = v_c where id = p_liga and copias_por_jugador <> v_c;
  delete from fichas where liga_id = p_liga and numero > v_c and propietario_id is null
     and not exists (select 1 from subastas s where s.ficha_id = fichas.id and s.estado = 'abierta');
  insert into fichas (liga_id, jugador_id, numero)
  select mj.liga_id, mj.miembro_id, n
    from mercado_jugador mj cross join generate_series(1, v_c) n
   where mj.liga_id = p_liga
  on conflict (liga_id, jugador_id, numero) do nothing;
  return v_c;
end $function$;

-- Ajustar las copias cuando cambia el tamaño de la plantilla
create or replace function tras_cambiar_plantilla() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from mercado_jugador where liga_id = new.id) then perform asegurar_fichas(new.id); end if;
  return null;
end $$;
drop trigger if exists t_tras_cambiar_plantilla on ligas;
create trigger t_tras_cambiar_plantilla after update of max_plantilla on ligas
  for each row when (new.max_plantilla is distinct from old.max_plantilla) execute function tras_cambiar_plantilla();

-- El partido ha acabado: pagos y votación. La usan el admin, el modo árbitro y el reloj del servidor.
create or replace function _abrir_votacion(p_partido uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_claims text := current_setting('request.jwt.claims', true); v_sub text := current_setting('request.jwt.claim.sub', true);
begin
  -- Con 3 o 4 equipos y sin encuentros definidos: todos contra todos
  insert into encuentros (partido_id, n, equipo_local, equipo_visitante)
  select p_partido, row_number() over (order by a, b), a, b
    from partidos p, generate_series(1, p.num_equipos) a, generate_series(1, p.num_equipos) b
   where p.id = p_partido and a < b and not exists (select 1 from encuentros where partido_id = p_partido);
  update partidos set estado = 'jugado' where id = p_partido;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  perform generar_cargos(p_partido);
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  update partidos p set estado = 'post_partido', votacion_cierra = now() + make_interval(mins => l.minutos_votacion)
    from ligas l where l.id = p.liga_id and p.id = p_partido;
end $$;

-- Acta puesta después de cerrar la votación: reparte los puntos en cuanto cuadra
create or replace function _cerrar_acta_tarde(p_partido uuid) returns estado_partido
language plpgsql security definer set search_path = public as $$
declare v_claims text := current_setting('request.jwt.claims', true); v_sub text := current_setting('request.jwt.claim.sub', true);
        v_estado estado_partido;
begin
  if not exists (select 1 from partidos where id = p_partido and estado = 'en_revision' and falta_acta) then return null; end if;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  if consolidar_acta(p_partido) = 0 then
    perform calcular_puntos(p_partido);
    v_estado := 'cerrado';
  else
    update partidos set falta_acta = false where id = p_partido;
    v_estado := 'en_revision';
  end if;
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  return v_estado;
end $$;

CREATE OR REPLACE FUNCTION public.marcar_jugado(p_partido uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p partidos;
begin
  select * into p from partidos where id = p_partido for update;
  -- Quien lleva el acta también puede darlo por acabado, una vez empezado
  if not (now() >= p.fecha_hora and _arbitro_oficial(p_partido, mi_miembro(p.liga_id))) then perform exigir_admin(p.liga_id); end if;
  if p.estado <> 'equipos_hechos' then raise exception 'Primero hay que confirmar los equipos'; end if;
  if not exists (select 1 from encuentros where partido_id = p_partido) then
    raise exception 'Define los encuentros (quién juega contra quién) antes de cerrar el partido';
  end if;
  perform _abrir_votacion(p_partido);
end $function$;

CREATE OR REPLACE FUNCTION public.arbitro_enviar(p_partido uuid, p_encuentros smallint[] DEFAULT NULL::smallint[], p_extra jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p partidos; l ligas; v_m uuid; v_of boolean; e record; j record;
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
    perform _abrir_votacion(p_partido);
  elsif p.estado <> 'post_partido' and not p.falta_acta then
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

  return jsonb_build_object('oficial', v_of, 'resultados', v_res, 'estado', coalesce(_cerrar_acta_tarde(p_partido)::text, 'post_partido'));
end $function$;

CREATE OR REPLACE FUNCTION public.arbitro_anotar(p_partido uuid, p_eventos jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p partidos; v_m uuid; v_of boolean; x jsonb; e encuentros; v_id uuid; v_eq smallint; v_rival smallint;
        v_autor uuid; v_asis uuid; v_tipo text; v_prev arbitro_eventos; k int := 0;
        v_jug text; v_valor smallint; v_reglas jsonb; v_j jsonb;
begin
  select * into p from partidos where id = p_partido;
  if not found then return _torneo_arbitro_anotar(p_partido, p_eventos); end if;  -- 0113
  v_m := mi_miembro(p.liga_id);
  if not _arbitro_puede(p_partido, v_m) then raise exception 'No puedes arbitrar este partido'; end if;
  if p.estado not in ('equipos_hechos', 'post_partido') and not p.falta_acta then raise exception 'El acta de este partido ya está cerrada'; end if;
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
end $function$;

CREATE OR REPLACE FUNCTION public.arbitro_puedo(p_partido uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from partidos p where p.id = p_partido and (p.estado in ('equipos_hechos', 'post_partido') or p.falta_acta)
                   and _arbitro_puede(p_partido, mi_miembro(p.liga_id)))
      or _torneo_es_juez(p_partido)
$function$;

CREATE OR REPLACE FUNCTION public.arbitro_mis_partidos()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('partido_id', x.id, 'liga', x.titulo, 'fecha', x.fecha_hora, 'estado', x.estado)
                            order by x.fecha_hora), '[]')
    from (select p.id, l.nombre titulo, p.fecha_hora, p.estado::text estado
            from partidos p join ligas l on l.id = p.liga_id
            join miembros m on m.liga_id = l.id and m.perfil_id = auth.uid() and m.estado = 'activo'
           where (p.estado in ('equipos_hechos', 'post_partido') or p.falta_acta)
             and p.fecha_hora between now() - interval '18 hours' and now() + interval '18 hours'
             and _arbitro_puede(p.id, m.id)
          union all
          select p.id, el.nombre || ' – ' || ev.nombre, p.fecha_hora, case when p.goles_local is null then 'equipos_hechos' else 'post_partido' end
            from torneo_partidos p join torneo_equipos el on el.id = p.local join torneo_equipos ev on ev.id = p.visitante
           where p.fecha_hora between now() - interval '18 hours' and now() + interval '18 hours' and _torneo_es_juez(p.id)) x
$function$;

CREATE OR REPLACE FUNCTION public.enviar_parte(p_partido uuid, p_resultados jsonb, p_jugadores jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p partidos; v_m uuid; v_ne int; e encuentros; t smallint; o smallint; v_gl int; v_gv int; v_res int;
        v_fav int; v_todos boolean; k int := 0; k2 int := 0; v_letra text;
begin
  select * into p from partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  v_m := mi_miembro(p.liga_id);
  if v_m is null then raise exception 'No perteneces a esta liga'; end if;
  if p.estado <> 'post_partido' and not (p.falta_acta and puede_rellenar_acta(p_partido, v_m)) then raise exception 'El partido no está en periodo de partes y valoraciones'; end if;

  create temp table if not exists tmp_parte_res (n smallint primary key, goles_local smallint, goles_visitante smallint)
    on commit drop;
  create temp table if not exists tmp_parte_jug (sujeto_id uuid primary key, equipo smallint, goles smallint,
    asistencias smallint, autogoles smallint, paradas_clave smallint, penaltis_parados smallint,
    penaltis_fallados smallint) on commit drop;
  delete from tmp_parte_res where true; delete from tmp_parte_jug where true;

  insert into tmp_parte_res
  select x.n, x.goles_local, x.goles_visitante
    from jsonb_to_recordset(coalesce(p_resultados, '[]'::jsonb))
         as x(n smallint, goles_local smallint, goles_visitante smallint);
  if exists (select 1 from tmp_parte_res r
              where not exists (select 1 from encuentros e2 where e2.partido_id = p_partido and e2.n = r.n)) then
    raise exception 'Encuentro no válido en el resultado';
  end if;
  if exists (select 1 from tmp_parte_res where goles_local is null or goles_visitante is null) then
    raise exception 'Indica el marcador completo de cada encuentro';
  end if;
  -- si no lo manda ahora, vale el resultado que ya tenga guardado
  insert into tmp_parte_res
  select r.n, r.goles_local, r.goles_visitante from reportes_encuentro r
   where r.partido_id = p_partido and r.reportero_id = v_m
  on conflict (n) do nothing;

  insert into tmp_parte_jug
  select x.sujeto_id, c.equipo, x.goles, x.asistencias, x.autogoles, x.paradas_clave, x.penaltis_parados,
         x.penaltis_fallados
    from jsonb_to_recordset(coalesce(p_jugadores, '[]'::jsonb))
         as x(sujeto_id uuid, goles smallint, asistencias smallint, autogoles smallint, paradas_clave smallint,
              penaltis_parados smallint, penaltis_fallados smallint)
    left join convocatorias c on c.partido_id = p_partido and c.miembro_id = x.sujeto_id
                             and c.estado = 'confirmado' and c.equipo is not null;
  if exists (select 1 from tmp_parte_jug where equipo is null) then
    raise exception 'Hay jugadores en el parte que no jugaron el partido';
  end if;

  -- Validación
  select count(*) into v_ne from encuentros where partido_id = p_partido;
  if v_ne = 1 then
    select * into e from encuentros where partido_id = p_partido;
    select goles_local, goles_visitante into v_gl, v_gv from tmp_parte_res where n = e.n;
    if v_gl is not null then
      foreach t in array array[e.equipo_local, e.equipo_visitante] loop
        o := case when t = e.equipo_local then e.equipo_visitante else e.equipo_local end;
        v_res := case when t = e.equipo_local then v_gl else v_gv end;
        v_letra := chr(64 + t);
        select coalesce(sum(goles) filter (where equipo = t), 0) + coalesce(sum(autogoles) filter (where equipo = o), 0)
          into v_fav from tmp_parte_jug;
        if v_fav > v_res then
          raise exception 'Has puesto % goles al equipo % pero el resultado que indicas es %-%', v_fav, v_letra, v_gl, v_gv;
        end if;
        -- 0047: cada asistencia es de un gol del equipo
        if (select coalesce(sum(asistencias), 0) from tmp_parte_jug where equipo = t)
           > v_res - (select coalesce(sum(autogoles), 0) from tmp_parte_jug where equipo = o) then
          raise exception 'Has puesto más asistencias al equipo % que goles marcó (%-%)', v_letra, v_gl, v_gv;
        end if;
        select (select count(*) from convocatorias c where c.partido_id = p_partido and c.estado = 'confirmado' and c.equipo = t)
               = (select count(*) from tmp_parte_jug j where j.equipo = t and j.goles is not null)
           and (select count(*) from convocatorias c where c.partido_id = p_partido and c.estado = 'confirmado' and c.equipo = o)
               = (select count(*) from tmp_parte_jug j where j.equipo = o and j.autogoles is not null)
          into v_todos;
        if v_todos and v_fav <> v_res then
          raise exception 'La suma de goles del equipo % (%) no cuadra con el resultado que indicas (%-%)',
            v_letra, v_fav, v_gl, v_gv;
        end if;
      end loop;
    end if;
  elsif v_ne > 1 and (select count(*) from tmp_parte_res) = v_ne then
    select sum(goles_local + goles_visitante) into v_res from tmp_parte_res;
    select coalesce(sum(goles), 0) + coalesce(sum(autogoles), 0) into v_fav from tmp_parte_jug;
    if v_fav > v_res then
      raise exception 'Has puesto % goles en total pero en los resultados que indicas hay %', v_fav, v_res;
    end if;
    if (select coalesce(sum(asistencias), 0) from tmp_parte_jug) > v_res then
      raise exception 'Has puesto más asistencias (%) que goles hubo (%)',
        (select coalesce(sum(asistencias), 0) from tmp_parte_jug), v_res;
    end if;
    select (select count(*) from convocatorias c where c.partido_id = p_partido and c.estado = 'confirmado' and c.equipo is not null)
           = (select count(*) from tmp_parte_jug j where j.goles is not null and j.autogoles is not null)
      into v_todos;
    if v_todos and v_fav <> v_res then
      raise exception 'La suma de goles de los jugadores (%) no cuadra con los resultados que indicas (%)', v_fav, v_res;
    end if;
  end if;

  -- Guardado (los triggers validar_parte comprueban estado y asistencia)
  insert into reportes_encuentro (partido_id, n, reportero_id, goles_local, goles_visitante)
  select p_partido, x.n, v_m, x.goles_local, x.goles_visitante
    from jsonb_to_recordset(coalesce(p_resultados, '[]'::jsonb)) as x(n smallint, goles_local smallint, goles_visitante smallint)
  on conflict (partido_id, n, reportero_id) do update
    set goles_local = excluded.goles_local, goles_visitante = excluded.goles_visitante, creado_en = now();
  get diagnostics k = row_count;

  insert into reportes_jugador (partido_id, reportero_id, sujeto_id, goles, asistencias, autogoles, paradas_clave,
                                penaltis_parados, penaltis_fallados)
  select p_partido, v_m, j.sujeto_id, j.goles, j.asistencias, j.autogoles, j.paradas_clave, j.penaltis_parados,
         j.penaltis_fallados
    from tmp_parte_jug j
  on conflict (partido_id, reportero_id, sujeto_id) do update
    set goles = excluded.goles, asistencias = excluded.asistencias, autogoles = excluded.autogoles,
        paradas_clave = excluded.paradas_clave, penaltis_parados = excluded.penaltis_parados,
        penaltis_fallados = excluded.penaltis_fallados, creado_en = now();
  get diagnostics k2 = row_count;
  return k + k2;
end $function$;

CREATE OR REPLACE FUNCTION public.enviar_post_partido(p_partido uuid, p_resultados jsonb DEFAULT NULL::jsonb, p_jugadores jsonb DEFAULT NULL::jsonb, p_notas jsonb DEFAULT NULL::jsonb, p_mvp uuid DEFAULT NULL::uuid, p_podio uuid[] DEFAULT NULL::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p partidos; l ligas; v_m uuid; k_parte int := 0; k_notas int := 0; x jsonb; v_votado uuid; v_nota int;
        v_dest jsonb; a record; v_vistos uuid[] := '{}'; i int;
begin
  select * into p from partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  select * into l from ligas where id = p.liga_id;
  v_m := mi_miembro(p.liga_id);
  if v_m is null then raise exception 'No perteneces a esta liga'; end if;
  if p.falta_acta and puede_rellenar_acta(p_partido, v_m) then
    -- 0131: la votación ya cerró; solo falta el acta
    p_notas := null; p_mvp := null; p_podio := null;
    if p_resultados is null then raise exception 'La votación ya ha terminado: solo falta el acta'; end if;
  elsif p.estado <> 'post_partido' then
    raise exception 'El partido no está en periodo de partes y valoraciones';
  end if;

  if p_resultados is not null or p_jugadores is not null then
    k_parte := enviar_parte(p_partido, p_resultados, p_jugadores);
  end if;

  -- Podio: 1.º, 2.º y 3.º mejor (sin votarse a uno mismo). Vale con 1 o 2 si jugaron pocos.
  if p_podio is not null then
    if l.modo_valoracion <> 'podio' then raise exception 'Esta liga no vota por podio'; end if;
    if not jugo_partido(p_partido, v_m) then raise exception 'Solo votan quienes jugaron el partido'; end if;
    if coalesce(array_length(p_podio, 1), 0) not between 1 and 3 then raise exception 'Elige entre 1 y 3 jugadores'; end if;
    delete from votos_podio where partido_id = p_partido and votante_id = v_m;
    for i in 1 .. array_length(p_podio, 1) loop
      v_votado := p_podio[i];
      if v_votado is null then raise exception 'Falta el jugador del puesto %', i; end if;
      if v_votado = v_m then raise exception 'No puedes votarte a ti mismo'; end if;
      if v_votado = any(v_vistos) then raise exception 'Un jugador solo puede estar una vez en tu podio'; end if;
      if not jugo_partido(p_partido, v_votado) then raise exception 'Ese jugador no jugó el partido'; end if;
      v_vistos := v_vistos || v_votado;
      insert into votos_podio (partido_id, liga_id, votante_id, votado_id, puesto)
      values (p_partido, p.liga_id, v_m, v_votado, i);
    end loop;
    k_notas := array_length(p_podio, 1);
  end if;

  if p_notas is not null and l.modo_valoracion <> 'podio' then
    if jsonb_typeof(p_notas) <> 'array' then raise exception 'Formato de notas no válido'; end if;
    if not jugo_partido(p_partido, v_m) then raise exception 'Solo valoran quienes jugaron el partido'; end if;

    delete from valoraciones where partido_id = p_partido and votante_id = v_m;
    delete from valoracion_destacados where partido_id = p_partido and votante_id = v_m;
    delete from votos_mvp where partido_id = p_partido and votante_id = v_m;

    for x in select value from jsonb_array_elements(p_notas) loop
      v_votado := (x ->> 'votado_id')::uuid;
      if v_votado is null then raise exception 'Falta el jugador valorado'; end if;
      if v_votado = v_m then raise exception 'No puedes valorarte a ti mismo'; end if;
      if v_votado = any(v_vistos) then raise exception 'Jugador valorado dos veces'; end if;
      v_vistos := v_vistos || v_votado;
      if not jugo_partido(p_partido, v_votado) then raise exception 'Ese jugador no jugó el partido'; end if;

      if l.modo_valoracion = 'detallada' and jsonb_typeof(x -> 'aspectos') = 'object' then
        for a in select key, value from jsonb_each_text(x -> 'aspectos') loop
          if a.key = 'general' then continue; end if;
          v_nota := a.value::int;
          if v_nota not between 1 and 10 then raise exception 'La nota va de 1 a 10'; end if;
          insert into valoraciones (partido_id, votante_id, votado_id, aspecto, nota)
          values (p_partido, v_m, v_votado, a.key, v_nota);
        end loop;
      elsif x ? 'nota' and x ->> 'nota' is not null then
        v_nota := (x ->> 'nota')::int;
        if v_nota not between 1 and 10 then raise exception 'La nota va de 1 a 10'; end if;
        insert into valoraciones (partido_id, votante_id, votado_id, aspecto, nota)
        values (p_partido, v_m, v_votado, 'general', v_nota);
      else
        continue;
      end if;
      k_notas := k_notas + 1;

      v_dest := coalesce(x -> 'destacados', '[]'::jsonb);
      if jsonb_typeof(v_dest) <> 'array' then raise exception 'Formato de destacados no válido'; end if;
      if jsonb_array_length(v_dest) > 2 then raise exception 'Máximo 2 destacados por jugador'; end if;
      if exists (select 1 from jsonb_array_elements_text(v_dest) d
                  where d = 'general' or not exists (select 1 from aspectos_valoracion av
                                                      where av.liga_id = p.liga_id and av.clave = d)) then
        raise exception 'Destacado no válido';
      end if;
      insert into valoracion_destacados (partido_id, liga_id, votante_id, votado_id, aspecto)
      select p_partido, p.liga_id, v_m, v_votado, d from jsonb_array_elements_text(v_dest) d
      on conflict do nothing;
    end loop;

    if p_mvp is not null then
      if p_mvp = v_m then raise exception 'No puedes votarte como MVP'; end if;
      if not jugo_partido(p_partido, p_mvp) then raise exception 'Tu MVP no jugó el partido'; end if;
      insert into votos_mvp (partido_id, liga_id, votante_id, votado_id) values (p_partido, p.liga_id, v_m, p_mvp);
    end if;
  end if;

  perform _cerrar_acta_tarde(p_partido);

  return jsonb_build_object('parte', k_parte, 'notas', k_notas,
                            'mvp', p_mvp is not null and p_notas is not null, 'podio', p_podio is not null);
end $function$;

CREATE OR REPLACE FUNCTION public.validar_parte()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_estado estado_partido; v_falta boolean; v_aplica text; v_pos posicion_campo;
begin
  select estado, falta_acta into v_estado, v_falta from partidos where id = new.partido_id;
  if v_estado <> 'post_partido' and not (v_falta and tg_table_name in ('reportes_jugador', 'reportes_encuentro')) then
    raise exception 'El partido no está en periodo de partes y valoraciones';
  end if;

  if tg_table_name = 'valoraciones' then
    if not jugo_partido(new.partido_id, new.votante_id) then
      raise exception 'Solo valoran quienes jugaron el partido';
    end if;
    if not jugo_partido(new.partido_id, new.votado_id) then
      raise exception 'Ese jugador no jugó el partido';
    end if;
    new.liga_id := liga_de_partido(new.partido_id);
    select aplica_a into v_aplica from aspectos_valoracion
     where liga_id = new.liga_id and clave = new.aspecto and activo;
    if v_aplica is null then raise exception 'Aspecto de valoración no válido'; end if;
    v_pos := posicion_de(new.votado_id);
    if (v_aplica = 'porteros' and v_pos is distinct from 'portero')
       or (v_aplica = 'campo' and v_pos = 'portero') then
      raise exception 'El aspecto % no se aplica a este jugador', new.aspecto;
    end if;
  elsif tg_table_name = 'reportes_jugador' then
    if not puede_reportar(new.partido_id, new.reportero_id) then
      raise exception 'Solo envían parte los asistentes o un administrador';
    end if;
    if not jugo_partido(new.partido_id, new.sujeto_id) then
      raise exception 'Ese jugador no jugó el partido';
    end if;
  else -- reportes_encuentro
    if not puede_reportar(new.partido_id, new.reportero_id) then
      raise exception 'Solo envían parte los asistentes o un administrador';
    end if;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.cerrar_post_partido(p_partido uuid)
 RETURNS estado_partido
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p partidos; v_abiertas int; v_falta boolean;
begin
  select * into p from partidos where id = p_partido;
  if auth.uid() is not null then perform exigir_admin(p.liga_id); end if;
  if p.estado <> 'post_partido' then raise exception 'La votación de este partido no está abierta'; end if;

  -- 0131: sin acta no se inventa nada: la votación se cierra y los puntos esperan al acta
  v_falta := not exists (select 1 from reportes_encuentro where partido_id = p_partido)
             and exists (select 1 from encuentros e where e.partido_id = p_partido
                          and (valor_resuelto(p_partido, 'encuentro', e.n, null, 'goles_local') is null
                               or valor_resuelto(p_partido, 'encuentro', e.n, null, 'goles_visitante') is null));
  v_abiertas := consolidar_acta(p_partido);
  if v_abiertas > 0 then
    update partidos set estado = 'en_revision', falta_acta = v_falta where id = p_partido;
    return 'en_revision';
  end if;
  perform calcular_puntos(p_partido);
  return 'cerrado';
end $function$;

CREATE OR REPLACE FUNCTION public.calcular_puntos(p_partido uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p partidos; l ligas; a record; v_v int; v_e int; v_d int; v_nota record; d jsonb; v_total numeric;
        v_dest jsonb; v_votos int; v_gol numeric; v_futbol boolean; v_jug numeric;
begin
  select * into p from partidos where id = p_partido for update;
  if auth.uid() is not null then perform exigir_admin(p.liga_id); end if;
  if p.estado not in ('post_partido', 'en_revision') then
    raise exception 'El partido no está pendiente de puntuar (estado: %)', p.estado;
  end if;
  if exists (select 1 from disputas where partido_id = p_partido and not resuelta) then
    raise exception 'Quedan datos en disputa por resolver';
  end if;
  if exists (select 1 from encuentros where partido_id = p_partido and goles_local is null) then
    raise exception 'El acta no está consolidada';
  end if;
  select * into l from ligas where id = p.liga_id;
  -- 0100: en los demás deportes, goles y asistencias no puntúan por su cuenta: cuentan las jugadas de su ficha
  v_futbol := l.deporte = 'futbol';
  v_gol := case when v_futbol then 1 else 0 end * regla(l.id, 'gol') * case when p.evento_especial = 'goles_dobles' then 2 else 1 end;

  delete from puntos_fantasy where partido_id = p_partido;

  for a in select aj.*, c.equipo from acta_jugador aj
             join convocatorias c on c.partido_id = aj.partido_id and c.miembro_id = aj.miembro_id
            where aj.partido_id = p_partido loop
    select count(*) filter (where gf > gc), count(*) filter (where gf = gc), count(*) filter (where gf < gc)
      into v_v, v_e, v_d
      from (select case when e.equipo_local = a.equipo then e.goles_local else e.goles_visitante end gf,
                   case when e.equipo_local = a.equipo then e.goles_visitante else e.goles_local end gc
              from encuentros e
             where e.partido_id = p_partido and a.equipo in (e.equipo_local, e.equipo_visitante)) t;

    v_nota := nota_partido(p_partido, a.miembro_id);

    d := jsonb_build_object(
      'jugado',            regla(l.id, 'jugado'),
      'resultado',         v_v * regla(l.id, 'victoria') + v_e * regla(l.id, 'empate'),
      'goles',             a.goles * v_gol,
      'asistencias',       case when v_futbol then a.asistencias * regla(l.id, 'asistencia') else 0 end,
      'paradas',           floor(a.paradas_clave / 2.0) * regla(l.id, 'parada_clave_2'),
      'penaltis_parados',  a.penaltis_parados * regla(l.id, 'penalti_parado'),
      'penaltis_fallados', a.penaltis_fallados * regla(l.id, 'penalti_fallado'),
      'autogoles',         a.autogoles * regla(l.id, 'autogol'),
      'valoracion',        puntos_por_nota(v_nota.nota, regla(l.id, 'valoracion_max')),
      'mvp',               0);
    if not v_futbol then
      v_jug := puntos_jugadas(l.id, a.jugadas);
      d := d || jsonb_build_object('jugadas', v_jug);
    end if;

    select sum(value::numeric) into v_total from jsonb_each_text(d);

    select coalesce(jsonb_object_agg(aspecto, n), '{}') into v_dest
      from (select aspecto, count(*) n from valoracion_destacados
             where partido_id = p_partido and votado_id = a.miembro_id group by aspecto) t;
    select count(*) into v_votos from votos_mvp where partido_id = p_partido and votado_id = a.miembro_id;
    if coalesce(v_nota.votantes, 0) < 3 then v_dest := '{}'; end if;
    d := d || jsonb_build_object('notas', v_nota.por_aspecto, 'destacados', v_dest, 'votos_mvp', v_votos);

    insert into puntos_fantasy (partido_id, miembro_id, posicion, victorias, empates, derrotas,
                                nota_media, num_votantes, es_mvp, desglose, total)
    values (p_partido, a.miembro_id, posicion_de(a.miembro_id), v_v, v_e, v_d, v_nota.nota, v_nota.votantes,
            false, d, v_total);
  end loop;

  perform decidir_mvp(p_partido);
  update partidos set estado = 'cerrado', falta_acta = false where id = p_partido;
end $function$;

CREATE OR REPLACE FUNCTION public.enviar_recordatorios()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p record; k int := 0; v_libres int; v_perfiles uuid[]; v_rango text; v_n int; v_min int;
begin
  -- 0a) Apertura (modo «apertura»): aviso a todos; a los fijos, que ya están en la lista
  for p in select pa.*, l.horas_reserva_fijos as hr from partidos pa join ligas l on l.id = pa.liga_id
            where l.modo_convocatoria = 'apertura' and pa.estado in ('abierto', 'completo') and pa.fecha_hora > now()
              and coalesce(convocatoria_abre_en(pa.id), pa.creado_en) between now() - interval '1 day' and now()
              and not exists (select 1 from recordatorios_enviados r where r.partido_id = pa.id and r.tipo = 'apertura') loop
    insert into recordatorios_enviados values (p.id, 'apertura');
    k := k + notificar((select coalesce(array_agg(perfil_id), '{}') from miembros
                         where liga_id = p.liga_id and estado = 'activo' and rango <> 'fijo'
                           and not esta_de_baja(id, p.fecha_hora)),
                       p.liga_id, 'recordatorio_convocatoria', 'Convocatoria abierta ⚽',
                       '¿Juegas el ' || fecha_corta(p.fecha_hora) || '? Apúntate de suplente y entras si queda sitio', '/partidos/' || p.id);
    k := k + notificar((select coalesce(array_agg(perfil_id), '{}') from miembros
                         where liga_id = p.liga_id and estado = 'activo' and rango = 'fijo'
                           and not esta_de_baja(id, p.fecha_hora)),
                       p.liga_id, 'recordatorio_convocatoria', 'Convocatoria abierta ⚽',
                       'Eres fijo y ya estás en la lista. Confirma: Voy, Duda o No voy', '/partidos/' || p.id);
  end loop;

  -- 0b) Orden de llegada y mínimo: un aviso a todos cuando se abre (tras el partido anterior)
  for p in select pa.* from partidos pa join ligas l on l.id = pa.liga_id
            where l.modo_convocatoria in ('libre', 'minimo') and pa.estado in ('abierto', 'completo') and pa.fecha_hora > now()
              and coalesce(_base_convocatoria(pa.id), pa.creado_en) between now() - interval '1 day' and now()
              and not exists (select 1 from recordatorios_enviados r where r.partido_id = pa.id and r.tipo = 'apertura') loop
    insert into recordatorios_enviados values (p.id, 'apertura');
    k := k + notificar((select coalesce(array_agg(perfil_id), '{}') from miembros
                         where liga_id = p.liga_id and estado = 'activo' and not esta_de_baja(id, p.fecha_hora)),
                       p.liga_id, 'recordatorio_convocatoria', 'Convocatoria abierta ⚽',
                       '¿Juegas el ' || fecha_corta(p.fecha_hora) || '? Apúntate: entra quien antes llegue', '/partidos/' || p.id);
  end loop;

  -- 0c) Turnos: aviso a cada grupo cuando le toca (fijos, reservas, invitados)
  for p in select pa.*, l.horas_turno as ht from partidos pa join ligas l on l.id = pa.liga_id
            where l.modo_convocatoria = 'turnos' and pa.estado in ('abierto', 'completo') and pa.fecha_hora > now() loop
    foreach v_rango in array array['fijo', 'reserva', 'invitado'] loop
      continue when exists (select 1 from recordatorios_enviados r where r.partido_id = p.id and r.tipo = 'turno_' || v_rango);
      continue when coalesce(_base_convocatoria(p.id), p.creado_en)
                    + make_interval(hours => p.ht * case v_rango when 'fijo' then 0 when 'reserva' then 1 else 2 end)
                    not between now() - interval '1 day' and now();
      insert into recordatorios_enviados values (p.id, 'turno_' || v_rango);
      k := k + notificar((select coalesce(array_agg(perfil_id), '{}') from miembros
                           where liga_id = p.liga_id and estado = 'activo' and rango::text = v_rango
                             and not esta_de_baja(id, p.fecha_hora)),
                         p.liga_id, 'recordatorio_convocatoria', 'Te toca apuntarte ⚽',
                         '¿Juegas el ' || fecha_corta(p.fecha_hora) || '? Ya puedes apuntarte', '/partidos/' || p.id);
    end loop;
  end loop;

  -- 0d) Mínimo: llegado el plazo, si no hay bastantes, se cancela; si los hay, se confirma
  for p in select pa.*, coalesce(l.minimo_jugadores, pa.plazas) as minimo from partidos pa join ligas l on l.id = pa.liga_id
            where l.modo_convocatoria = 'minimo' and pa.estado in ('abierto', 'completo') and pa.fecha_hora > now()
              and pa.fecha_hora - make_interval(hours => l.horas_decision) <= now()
              and not exists (select 1 from recordatorios_enviados r where r.partido_id = pa.id and r.tipo = 'minimo') loop
    insert into recordatorios_enviados values (p.id, 'minimo');
    select count(*) into v_n from convocatorias where partido_id = p.id and estado in ('confirmado', 'pendiente');
    v_min := p.minimo;
    if v_n < v_min then
      perform set_config('app.motivo_cancelacion',
                         'No se llegó al mínimo (' || v_n || ' de ' || v_min || '): se cancela el partido del '
                         || fecha_corta(p.fecha_hora), true);
      update partidos set estado = 'cancelado' where id = p.id;
      perform set_config('app.motivo_cancelacion', '', true);
    else
      k := k + notificar((select perfiles_de_miembros(array_agg(miembro_id)) from convocatorias
                           where partido_id = p.id and estado in ('confirmado', 'pendiente', 'duda')),
                         p.liga_id, 'recordatorio_convocatoria', 'Hay partido ✅',
                         'Sois ' || v_n || ' el ' || fecha_corta(p.fecha_hora), '/partidos/' || p.id);
    end if;
  end loop;

  -- 1) Convocatoria: 24 h antes, si quedan plazas, a quien no ha contestado (o dijo «duda»)
  for p in select pa.* from partidos pa
            where pa.estado = 'abierto' and pa.fecha_hora between now() + interval '2 hours' and now() + interval '24 hours'
              and coalesce(convocatoria_abre_en(pa.id), now()) <= now()
              and not exists (select 1 from recordatorios_enviados r where r.partido_id = pa.id and r.tipo = 'convocatoria') loop
    insert into recordatorios_enviados values (p.id, 'convocatoria');
    v_libres := p.plazas - plazas_ocupadas(p.id);
    if v_libres > 0 then
      select coalesce(array_agg(m.perfil_id), '{}') into v_perfiles from miembros m
       where m.liga_id = p.liga_id and m.estado = 'activo' and m.perfil_id is not null
         and not esta_de_baja(m.id, p.fecha_hora)
         and coalesce(convocatoria_abre_para(p.id, m.id), now()) <= now()
         and not exists (select 1 from convocatorias c where c.partido_id = p.id and c.miembro_id = m.id
                                                       and c.estado in ('confirmado', 'baja', 'espera', 'pendiente', 'duda'));
      k := k + notificar(v_perfiles, p.liga_id, 'recordatorio_convocatoria',
                         case when v_libres = 1 then 'Falta 1 jugador' else 'Faltan ' || v_libres || ' jugadores' end,
                         '¿Juegas el ' || fecha_corta(p.fecha_hora) || '?', '/partidos/' || p.id);
    end if;
  end loop;

  -- 2) Alineación Fantasy: 1 h antes de que se cierre
  for p in select pa.*, l.horas_cierre_alineacion as h from partidos pa join ligas l on l.id = pa.liga_id
            where pa.estado in ('abierto', 'completo', 'equipos_hechos') and not pa.alineaciones_congeladas and l.fantasy_activo
              and pa.fecha_hora - make_interval(hours => coalesce(l.horas_cierre_alineacion, 2)) between now() and now() + interval '1 hour'
              and not exists (select 1 from recordatorios_enviados r where r.partido_id = pa.id and r.tipo = 'alineacion') loop
    insert into recordatorios_enviados values (p.id, 'alineacion');
    k := k + notificar((select perfiles_de_miembros(array_agg(miembro_id)) from fantasy_managers where liga_id = p.liga_id),
                       p.liga_id, 'recordatorio_alineacion', 'Revisa tu alineación',
                       'Se cierra en menos de 1 h (partido del ' || fecha_corta(p.fecha_hora) || ')', '/fantasy');
  end loop;

  -- 3) Post-partido: 3 h antes de que cierre la votación, a quien jugó y no ha enviado nada
  -- 0131: el «Último aviso» para votar va en partidos_automaticos (15 min antes de cerrar)
  k := k + cerrar_votaciones_vencidas();

  -- 5) Fin de una baja
  for p in select a.id, a.liga_id, m.perfil_id from ausencias a join miembros m on m.id = a.miembro_id
            where not a.aviso_fin and a.hasta is not null and m.estado = 'activo'
              and a.hasta < (now() at time zone 'Europe/Madrid')::date
              and a.hasta >= (now() at time zone 'Europe/Madrid')::date - 3 loop
    update ausencias set aviso_fin = true where id = p.id;
    k := k + notificar(array[p.perfil_id], p.liga_id, 'fin_baja', 'Se acabó tu baja 💪',
                       '¿Vuelves? Apúntate al próximo partido', '/partidos');
  end loop;

  -- 6) Recordatorio de deudas con la frecuencia de cada liga (de 10:00 a 21:00)
  if extract(hour from now() at time zone 'Europe/Madrid') between 10 and 20 then
    for p in select l.id from ligas l
              where l.recordatorio_deudas <> 'nunca'
                and coalesce(l.ultimo_recordatorio_deudas, '-infinity') <= now() - case l.recordatorio_deudas
                      when 'semanal' then interval '7 days' when 'mensual' then interval '1 month'
                      else interval '3 months' end loop
      k := k + _avisar_deudas(p.id);
    end loop;
  end if;

  -- 7) Equipos: con la lista cerrada (completa y sin fijos pendientes o en duda) o a 6 h del partido
  for p in select pa.*, l.modo_equipos as modo, l.capitanes_por_equipo as cpe from partidos pa join ligas l on l.id = pa.liga_id
            where l.modo_equipos in ('automatico', 'capitanes') and pa.estado in ('abierto', 'completo')
              and pa.fecha_hora > now()
              and ((pa.estado = 'completo' and not exists (select 1 from convocatorias c where c.partido_id = pa.id
                                                                                         and c.estado in ('pendiente', 'duda')))
                   or pa.fecha_hora <= now() + interval '6 hours')
              and plazas_ocupadas(pa.id) >= 2 * pa.num_equipos
              and not exists (select 1 from recordatorios_enviados r where r.partido_id = pa.id and r.tipo = 'equipos_auto') loop
    insert into recordatorios_enviados values (p.id, 'equipos_auto');
    if p.modo = 'automatico' then
      perform equipos_automaticos(p.id);
    elsif not exists (select 1 from convocatorias c where c.partido_id = p.id and c.capitan) then
      perform sortear_capitanes(p.id);
    end if;
  end loop;

  -- 8) Al empezar el partido, los fijos que no contestaron (y los «duda») cuentan como que van
  update convocatorias c set estado = 'confirmado'
    from partidos pa
   where pa.id = c.partido_id and c.estado in ('pendiente', 'duda')
     and pa.estado in ('abierto', 'completo', 'equipos_hechos') and pa.fecha_hora <= now();
  return k;
end $function$;

CREATE OR REPLACE FUNCTION public.notif_partido()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_ruta text := '/partidos/' || new.id; v_mvp text; v_afectados uuid[]; v_modo text; v_acta uuid[];
        v_motivo text;
begin
  select perfiles_de_miembros(array_agg(miembro_id)) into v_afectados from convocatorias
   where partido_id = new.id and estado in ('confirmado', 'duda', 'espera');

  if new.estado is distinct from old.estado then
    if new.estado = 'post_partido' then
      select quien_rellena into v_modo from ligas where id = new.liga_id;
      if v_modo = 'jugadores' then
        perform notificar((select perfiles_de_miembros(array_agg(miembro_id)) from convocatorias
                            where partido_id = new.id and estado = 'confirmado' and equipo is not null),
                          new.liga_id, 'post_partido', 'Votación abierta ⚽',
                          'Pon el resultado y tus notas (1 minuto)' ||
                          coalesce(' · hasta ' || fecha_corta(new.votacion_cierra), ''), v_ruta);
      else
        v_acta := rellenadores_acta(new.id);
        perform notificar(perfiles_de_miembros(v_acta), new.liga_id, 'post_partido', 'Te toca el acta 📝',
                          'Pon el resultado, los goles y las asistencias' ||
                          coalesce(' · hasta ' || fecha_corta(new.votacion_cierra), ''), v_ruta);
        perform notificar((select perfiles_de_miembros(array_agg(miembro_id)) from convocatorias
                            where partido_id = new.id and estado = 'confirmado' and equipo is not null
                              and not (miembro_id = any(v_acta))),
                          new.liga_id, 'post_partido', 'Votación abierta ⚽',
                          (select case when modo_valoracion = 'podio' and solo_mejor then 'Elige al mejor del partido'
                                       when modo_valoracion = 'podio' then 'Elige a los tres mejores'
                                       else 'Pon tus notas (1 minuto)' end from ligas where id = new.liga_id) ||
                          coalesce(' · hasta ' || fecha_corta(new.votacion_cierra), ''), v_ruta);
      end if;
    elsif new.estado = 'en_revision' and new.falta_acta then
      perform notificar(perfiles_de_miembros(rellenadores_acta(new.id) || (select coalesce(array_agg(id), '{}') from miembros
                          where liga_id = new.liga_id and rol = 'admin' and estado = 'activo')),
                        new.liga_id, 'disputas', 'Falta el acta 📝',
                        'La votación ha terminado. Pon el resultado para repartir los puntos', v_ruta);
    elsif new.estado = 'en_revision' and exists (select 1 from disputas where partido_id = new.id and not resuelta) then
      perform notificar((select coalesce(array_agg(perfil_id), '{}') from miembros
                          where liga_id = new.liga_id and rol = 'admin' and estado = 'activo'),
                        new.liga_id, 'disputas', 'Hay datos en disputa',
                        'Revisa el acta del ' || fecha_corta(new.fecha_hora) || ' para cerrar la jornada', v_ruta);
    elsif new.estado = 'cerrado' then
      select string_agg(nombre_miembro(miembro_id), ' y ') into v_mvp from puntos_fantasy
       where partido_id = new.id and es_mvp;
      perform notificar((select coalesce(array_agg(perfil_id), '{}') from miembros
                          where liga_id = new.liga_id and estado = 'activo'),
                        new.liga_id, 'puntos', 'Puntos publicados 🏆',
                        'Jornada del ' || fecha_corta(new.fecha_hora) || coalesce(' · MVP: ' || v_mvp, ''), v_ruta);
    elsif new.estado = 'cancelado' and new.fecha_hora < now() + interval '14 days' then
      v_motivo := nullif(current_setting('app.motivo_cancelacion', true), '');
      perform notificar(v_afectados, new.liga_id, 'cancelado', 'Partido cancelado',
                        coalesce(v_motivo, 'Se cancela el partido del ' || fecha_corta(new.fecha_hora)), v_ruta);
    end if;
  elsif new.fecha_hora is distinct from old.fecha_hora
        and new.estado in ('abierto', 'completo', 'equipos_hechos') and new.fecha_hora < now() + interval '14 days' then
    perform notificar(v_afectados, new.liga_id, 'cambio_hora', 'Cambio de hora',
                      'El partido pasa a ' || fecha_corta(new.fecha_hora), v_ruta);
  end if;
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.congelar_alineaciones(p_partido uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p partidos; l ligas; v_tam int; fm record; v_prev uuid;
begin
  select * into p from partidos where id = p_partido for update;
  if p.alineaciones_congeladas or p.estado = 'cancelado' then return false; end if;
  if now() < hora_cierre_alineacion(p_partido) and p.estado not in ('jugado', 'post_partido', 'en_revision', 'cerrado') then
    return false;
  end if;
  select * into l from ligas where id = p.liga_id;
  v_tam := p.plazas / p.num_equipos;

  update cesiones set estado = 'cancelada' where partido_id = p_partido and estado = 'ofrecida';
  update ofertas set estado = 'caducada', resuelta_en = now() where liga_id = p.liga_id and estado = 'pendiente';

  for fm in select miembro_id from fantasy_managers where liga_id = p.liga_id loop
    if not exists (select 1 from alineaciones where partido_id = p_partido and manager_id = fm.miembro_id) then
      select a.partido_id into v_prev
        from alineaciones a join partidos pp on pp.id = a.partido_id
       where a.manager_id = fm.miembro_id and pp.liga_id = p.liga_id and pp.fecha_hora < p.fecha_hora
       order by pp.fecha_hora desc limit 1;
      if v_prev is not null then
        insert into alineaciones (partido_id, manager_id, jugador_id, rol, copiada, capitan, ariete, suplente)
        select p_partido, fm.miembro_id, a.jugador_id, a.rol, true, a.capitan, a.ariete, a.suplente
          from alineaciones a
          join fichas f on f.propietario_id = a.manager_id and f.jugador_id = a.jugador_id
         where a.partido_id = v_prev and a.manager_id = fm.miembro_id
           and not exists (select 1 from cesiones c where c.ficha_id = f.id and c.estado = 'aceptada')
         order by a.suplente nulls first, (a.rol = 'POR') desc, a.jugador_id
         limit v_tam + l.suplentes;
        -- no más titulares de la cuenta (si el partido es más pequeño)
        delete from alineaciones a where a.partido_id = p_partido and a.manager_id = fm.miembro_id and a.suplente is null
           and a.jugador_id not in (select x.jugador_id from alineaciones x where x.partido_id = p_partido
                                      and x.manager_id = fm.miembro_id and x.suplente is null
                                    order by (x.rol = 'POR') desc, x.jugador_id limit v_tam);
      end if;
    end if;
    -- 0131: los huecos (jugador vendido o sin elegir) los llenan primero los suplentes y luego los más valiosos
    update alineaciones a set suplente = null, rol = 'MED', copiada = true
      from (select jugador_id from alineaciones where partido_id = p_partido and manager_id = fm.miembro_id and suplente is not null
             order by suplente
             limit greatest(0, v_tam - (select count(*) from alineaciones
                                         where partido_id = p_partido and manager_id = fm.miembro_id and suplente is null))) x
     where a.partido_id = p_partido and a.manager_id = fm.miembro_id and a.jugador_id = x.jugador_id;
    insert into alineaciones (partido_id, manager_id, jugador_id, rol, copiada)
    select p_partido, fm.miembro_id, x.jugador_id, 'MED', true
      from (select distinct on (f.jugador_id) f.jugador_id, coalesce(mj.precio, 0) precio
              from fichas f
              left join mercado_jugador mj on mj.liga_id = p.liga_id and mj.miembro_id = f.jugador_id
             where f.liga_id = p.liga_id and f.propietario_id = fm.miembro_id
               and not exists (select 1 from cesiones c where c.ficha_id = f.id and c.estado = 'aceptada')
               and not exists (select 1 from alineaciones a2 where a2.partido_id = p_partido
                                  and a2.manager_id = fm.miembro_id and a2.jugador_id = f.jugador_id)
             order by f.jugador_id) x
     order by x.precio desc, x.jugador_id
     limit greatest(0, v_tam - (select count(*) from alineaciones
                                 where partido_id = p_partido and manager_id = fm.miembro_id and suplente is null));
    if l.modo_alineacion = 'tactico'
       and exists (select 1 from alineaciones where partido_id = p_partido and manager_id = fm.miembro_id and suplente is null)
       and not exists (select 1 from alineaciones where partido_id = p_partido and manager_id = fm.miembro_id
                                                     and rol = 'POR' and suplente is null) then
      update alineaciones set rol = 'POR'
       where partido_id = p_partido and manager_id = fm.miembro_id
         and jugador_id = (select a3.jugador_id from alineaciones a3
                            left join miembros mm on mm.id = a3.jugador_id
                            left join perfiles pf on pf.id = mm.perfil_id
                            where a3.partido_id = p_partido and a3.manager_id = fm.miembro_id and a3.suplente is null
                            order by (coalesce(mm.posicion, pf.posicion)::text = 'portero') desc nulls last,
                                     a3.jugador_id limit 1);
    end if;
  end loop;

  update alineaciones a
     set no_habitual = coalesce(mj.no_habitual, false),
         multiplicador = case when coalesce(mj.no_habitual, false) then l.bonus_no_habitual else 1 end
    from mercado_jugador mj
   where a.partido_id = p_partido and mj.liga_id = p.liga_id and mj.miembro_id = a.jugador_id;
  update alineaciones set no_habitual = false, multiplicador = 1
   where partido_id = p_partido and multiplicador is null;

  update partidos set alineaciones_congeladas = true where id = p_partido;
  return true;
end $function$;

-- La alineación que tengo puesta para un partido: la guardada o, si no he tocado nada, la del partido anterior
create or replace function mi_alineacion(p_partido uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p partidos; l ligas; v_m uuid; v_prev uuid; v_tam int;
begin
  select * into p from partidos where id = p_partido;
  v_m := mi_miembro(p.liga_id);
  if v_m is null then raise exception 'No perteneces a esta liga'; end if;
  select * into l from ligas where id = p.liga_id;
  v_tam := p.plazas / p.num_equipos;
  if not p.alineaciones_congeladas
     and not exists (select 1 from alineaciones where partido_id = p_partido and manager_id = v_m) then
    select a.partido_id into v_prev from alineaciones a join partidos pp on pp.id = a.partido_id
     where a.manager_id = v_m and pp.liga_id = p.liga_id and pp.fecha_hora < p.fecha_hora and pp.estado <> 'cancelado'
     order by pp.fecha_hora desc limit 1;
  end if;
  return (
    with a as (
      select a.*, row_number() over (partition by a.suplente is null order by a.suplente, (a.rol = 'POR') desc, a.jugador_id) k
        from alineaciones a
       where a.partido_id = coalesce(v_prev, p_partido) and a.manager_id = v_m
         and (v_prev is null or exists (select 1 from fichas f where f.propietario_id = v_m and f.jugador_id = a.jugador_id
                                          and not exists (select 1 from cesiones c where c.ficha_id = f.id and c.estado = 'aceptada'))))
    select coalesce(jsonb_agg(jsonb_build_object('jugador_id', jugador_id, 'rol', rol, 'capitan', capitan, 'ariete', ariete,
                                                 'suplente', suplente, 'copiada', v_prev is not null)
                              order by suplente nulls first, k), '[]')
      from a where (suplente is null and k <= v_tam) or (suplente is not null and k <= l.suplentes));
end $$;

-- «No se jugó»: se cancela y se deshacen los pagos, los votos y el acta
create or replace function no_se_jugo(p_partido uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p partidos;
begin
  select * into p from partidos where id = p_partido for update;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_admin(p.liga_id);
  if p.estado = 'cerrado' then raise exception 'Este partido ya ha repartido los puntos'; end if;
  if p.estado = 'cancelado' then return; end if;
  if p.cargos_generados then
    delete from movimientos where partido_id = p_partido and tipo = 'cargo' and concepto like 'Partido %';
    delete from bote_movimientos where partido_id = p_partido and origen in ('invitados', 'sobrante', 'deficit');
  end if;
  delete from votos_podio where partido_id = p_partido;
  delete from votos_mvp where partido_id = p_partido;
  delete from valoraciones where partido_id = p_partido;
  delete from valoracion_destacados where partido_id = p_partido;
  delete from reportes_jugador where partido_id = p_partido;
  delete from reportes_encuentro where partido_id = p_partido;
  delete from disputas where partido_id = p_partido;
  delete from acta_jugador where partido_id = p_partido;
  update cesiones set estado = 'cancelada' where partido_id = p_partido and estado in ('ofrecida', 'aceptada');
  perform set_config('app.motivo_cancelacion', 'El partido del ' || fecha_corta(p.fecha_hora) || ' no se jugó: no se cobra', true);
  update partidos set estado = 'cancelado', cargos_generados = false, desglose_cobro = null, votacion_cierra = null, falta_acta = false
   where id = p_partido;
  perform set_config('app.motivo_cancelacion', '', true);
end $$;

-- Cada minuto: pide los equipos, abre la votación al acabar, da el último aviso y cierra.
create or replace function partidos_automaticos() returns int
language plpgsql security definer set search_path = public as $$
declare r record; k int := 0; v_faltan uuid[]; v_admins uuid[];
begin
  -- Faltan los equipos: 3 h antes y al acabar (sin equipos no se puede abrir la votación)
  for r in select p.*, l.nombre as liga, l.modo_equipos, p.fecha_hora + make_interval(mins => l.duracion_partido_min) as fin
             from partidos p join ligas l on l.id = p.liga_id
            where l.abrir_solo and p.estado in ('abierto', 'completo') and p.fecha_hora > timestamptz '2027-01-01 18:00+00'
              and p.fecha_hora between now() - interval '1 day' and now() + interval '3 hours'
              and plazas_ocupadas(p.id) >= 2 * p.num_equipos loop
    select coalesce(array_agg(perfil_id), '{}') into v_admins from miembros
     where liga_id = r.liga_id and rol = 'admin' and estado = 'activo' and perfil_id is not null;
    if now() < r.fecha_hora and r.modo_equipos <> 'automatico' then
      insert into recordatorios_enviados (partido_id, tipo) values (r.id, 'sin_equipos') on conflict do nothing;
      if found then
        k := k + notificar(v_admins, r.liga_id, 'admin_convocatoria', 'Haz los equipos 👥',
                           'El partido es a las ' || to_char(r.fecha_hora at time zone 'Europe/Madrid', 'HH24:MI') || ' y aún no hay equipos', '/partidos/' || r.id);
      end if;
    elsif now() >= r.fin then
      insert into recordatorios_enviados (partido_id, tipo) values (r.id, 'sin_equipos_fin') on conflict do nothing;
      if found then
        k := k + notificar(v_admins, r.liga_id, 'admin_convocatoria', 'Faltan los equipos 👥',
                           'Haz los equipos y se abrirá la votación. Si no se jugó, márcalo en el partido', '/partidos/' || r.id);
      end if;
    end if;
  end loop;

  -- Ha acabado: pagos y votación. Si el árbitro sigue anotando, se espera hasta 30 min.
  for r in select p.id from partidos p join ligas l on l.id = p.liga_id
            where l.abrir_solo and p.estado = 'equipos_hechos' and p.fecha_hora > timestamptz '2027-01-01 18:00+00'
              and now() >= p.fecha_hora + make_interval(mins => l.duracion_partido_min)
              and now() < p.fecha_hora + interval '2 days'
              and (now() >= p.fecha_hora + make_interval(mins => l.duracion_partido_min + 30)
                   or not exists (select 1 from arbitro_eventos a where a.partido_id = p.id
                                   and greatest(a.creado_en, a.actualizado_en) > now() - interval '8 minutes')) loop
    begin
      perform _abrir_votacion(r.id);
      k := k + 1;
    exception when others then raise warning 'abrir % : %', r.id, sqlerrm;
    end;
  end loop;

  -- Último aviso, 15 min antes de cerrar y solo a quien falta (si la votación dura más de 20 min)
  for r in select p.*, rellenadores_acta(p.id) as acta from partidos p join ligas l on l.id = p.liga_id
            where p.estado = 'post_partido' and l.minutos_votacion > 20
              and p.votacion_cierra between now() and now() + interval '15 minutes' loop
    insert into recordatorios_enviados (partido_id, tipo) values (r.id, 'votar') on conflict do nothing;
    continue when not found;
    if not exists (select 1 from reportes_encuentro where partido_id = r.id) then
      k := k + notificar(perfiles_de_miembros(r.acta), r.liga_id, 'disputas', 'Falta el acta 📝',
                         'La votación cierra a las ' || to_char(r.votacion_cierra at time zone 'Europe/Madrid', 'HH24:MI') || '. Pon el resultado',
                         '/partidos/' || r.id);
    else
      r.acta := '{}';
    end if;
    select array_agg(c.miembro_id) into v_faltan from convocatorias c
     where c.partido_id = r.id and c.estado = 'confirmado' and c.equipo is not null and not (c.miembro_id = any(r.acta))
       and not exists (select 1 from votos_podio v where v.partido_id = r.id and v.votante_id = c.miembro_id)
       and not exists (select 1 from valoraciones v where v.partido_id = r.id and v.votante_id = c.miembro_id);
    k := k + notificar(perfiles_de_miembros(v_faltan), r.liga_id, 'recordatorio_votar', 'Último aviso: vota ya',
                       'La votación cierra a las ' || to_char(r.votacion_cierra at time zone 'Europe/Madrid', 'HH24:MI') || ' (1 minuto)',
                       '/partidos/' || r.id);
  end loop;

  for r in select id from partidos where estado = 'post_partido' and votacion_cierra <= now() loop
    begin
      perform cerrar_post_partido(r.id);
      k := k + 1;
    exception when others then raise warning 'cerrar % : %', r.id, sqlerrm;
    end;
  end loop;
  return k;
end $$;

revoke execute on function _abrir_votacion(uuid), _cerrar_acta_tarde(uuid), partidos_automaticos(), tras_cambiar_plantilla() from public, anon, authenticated;
revoke execute on function mi_alineacion(uuid), no_se_jugo(uuid) from public, anon;
grant execute on function mi_alineacion(uuid), no_se_jugo(uuid) to authenticated;

do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'ff_cerrar_ventanas';
    perform cron.schedule('ff_partidos', '* * * * *', 'select public.partidos_automaticos()');
  end if;
end $$;

-- Ligas que ya existen (aprobado por el usuario el 01-01-2027)
update ligas set quien_rellena = 'arbitro', modo_valoracion = 'podio', solo_mejor = false,
                 max_plantilla = greatest(max_plantilla, least(20, 2 * jugadores_por_equipo));

-- Avisos nuevos en los demás idiomas
insert into avisos_traducciones (orden, idioma, patron, plantilla) values
  (-1310, 'ca', '^Elige a los tres mejores · hasta (.+)$', 'Tria els tres millors · fins \1'),
  (-1310, 'gl', '^Elige a los tres mejores · hasta (.+)$', 'Escolle os tres mellores · ata \1'),
  (-1310, 'eu', '^Elige a los tres mejores · hasta (.+)$', 'Aukeratu hiru onenak · \1 arte'),
  (-1310, 'en', '^Elige a los tres mejores · hasta (.+)$', 'Pick the three best · until \1'),
  (-1310, 'de', '^Elige a los tres mejores · hasta (.+)$', 'Wähle die drei Besten · bis \1'),
  (-1310, 'it', '^Elige a los tres mejores · hasta (.+)$', 'Scegli i tre migliori · fino a \1'),
  (-1310, 'nl', '^Elige a los tres mejores · hasta (.+)$', 'Kies de drie besten · tot \1'),
  (-1310, 'fr', '^Elige a los tres mejores · hasta (.+)$', 'Choisis les trois meilleurs · jusqu''au \1'),
  (-1311, 'ca', '^Elige al mejor del partido · hasta (.+)$', 'Tria el millor del partit · fins \1'),
  (-1311, 'gl', '^Elige al mejor del partido · hasta (.+)$', 'Escolle o mellor do partido · ata \1'),
  (-1311, 'eu', '^Elige al mejor del partido · hasta (.+)$', 'Aukeratu partidako onena · \1 arte'),
  (-1311, 'en', '^Elige al mejor del partido · hasta (.+)$', 'Pick the best player · until \1'),
  (-1311, 'de', '^Elige al mejor del partido · hasta (.+)$', 'Wähle den Besten des Spiels · bis \1'),
  (-1311, 'it', '^Elige al mejor del partido · hasta (.+)$', 'Scegli il migliore della partita · fino a \1'),
  (-1311, 'nl', '^Elige al mejor del partido · hasta (.+)$', 'Kies de beste van de wedstrijd · tot \1'),
  (-1311, 'fr', '^Elige al mejor del partido · hasta (.+)$', 'Choisis le meilleur du match · jusqu''au \1'),
  (-1312, 'ca', '^Falta el acta 📝$', 'Falta l''acta 📝'),
  (-1312, 'gl', '^Falta el acta 📝$', 'Falta a acta 📝'),
  (-1312, 'eu', '^Falta el acta 📝$', 'Akta falta da 📝'),
  (-1312, 'en', '^Falta el acta 📝$', 'The match report is missing 📝'),
  (-1312, 'de', '^Falta el acta 📝$', 'Der Spielbericht fehlt 📝'),
  (-1312, 'it', '^Falta el acta 📝$', 'Manca il referto 📝'),
  (-1312, 'nl', '^Falta el acta 📝$', 'Het wedstrijdverslag ontbreekt 📝'),
  (-1312, 'fr', '^Falta el acta 📝$', 'Il manque la feuille de match 📝'),
  (-1313, 'ca', '^La votación cierra a las (.+)\. Pon el resultado$', 'La votació tanca a les \1. Posa el resultat'),
  (-1313, 'gl', '^La votación cierra a las (.+)\. Pon el resultado$', 'A votación pecha ás \1. Pon o resultado'),
  (-1313, 'eu', '^La votación cierra a las (.+)\. Pon el resultado$', 'Bozketa \1-etan itxiko da. Jarri emaitza'),
  (-1313, 'en', '^La votación cierra a las (.+)\. Pon el resultado$', 'Voting closes at \1. Enter the score'),
  (-1313, 'de', '^La votación cierra a las (.+)\. Pon el resultado$', 'Die Abstimmung endet um \1. Trag das Ergebnis ein'),
  (-1313, 'it', '^La votación cierra a las (.+)\. Pon el resultado$', 'Il voto chiude alle \1. Inserisci il risultato'),
  (-1313, 'nl', '^La votación cierra a las (.+)\. Pon el resultado$', 'De stemming sluit om \1. Vul de uitslag in'),
  (-1313, 'fr', '^La votación cierra a las (.+)\. Pon el resultado$', 'Le vote ferme à \1. Indique le résultat'),
  (-1314, 'ca', '^La votación ha terminado\. Pon el resultado para repartir los puntos$', 'La votació s''ha acabat. Posa el resultat per repartir els punts'),
  (-1314, 'gl', '^La votación ha terminado\. Pon el resultado para repartir los puntos$', 'A votación rematou. Pon o resultado para repartir os puntos'),
  (-1314, 'eu', '^La votación ha terminado\. Pon el resultado para repartir los puntos$', 'Bozketa amaitu da. Jarri emaitza puntuak banatzeko'),
  (-1314, 'en', '^La votación ha terminado\. Pon el resultado para repartir los puntos$', 'Voting is over. Enter the score to award the points'),
  (-1314, 'de', '^La votación ha terminado\. Pon el resultado para repartir los puntos$', 'Die Abstimmung ist vorbei. Trag das Ergebnis ein, um die Punkte zu vergeben'),
  (-1314, 'it', '^La votación ha terminado\. Pon el resultado para repartir los puntos$', 'Il voto è finito. Inserisci il risultato per assegnare i punti'),
  (-1314, 'nl', '^La votación ha terminado\. Pon el resultado para repartir los puntos$', 'De stemming is voorbij. Vul de uitslag in om de punten te verdelen'),
  (-1314, 'fr', '^La votación ha terminado\. Pon el resultado para repartir los puntos$', 'Le vote est terminé. Indique le résultat pour répartir les points'),
  (-1315, 'ca', '^Haz los equipos 👥$', 'Fes els equips 👥'),
  (-1315, 'gl', '^Haz los equipos 👥$', 'Fai os equipos 👥'),
  (-1315, 'eu', '^Haz los equipos 👥$', 'Egin taldeak 👥'),
  (-1315, 'en', '^Haz los equipos 👥$', 'Make the teams 👥'),
  (-1315, 'de', '^Haz los equipos 👥$', 'Stell die Teams auf 👥'),
  (-1315, 'it', '^Haz los equipos 👥$', 'Fai le squadre 👥'),
  (-1315, 'nl', '^Haz los equipos 👥$', 'Maak de teams 👥'),
  (-1315, 'fr', '^Haz los equipos 👥$', 'Fais les équipes 👥'),
  (-1316, 'ca', '^El partido es a las (.+) y aún no hay equipos$', 'El partit és a les \1 i encara no hi ha equips'),
  (-1316, 'gl', '^El partido es a las (.+) y aún no hay equipos$', 'O partido é ás \1 e aínda non hai equipos'),
  (-1316, 'eu', '^El partido es a las (.+) y aún no hay equipos$', 'Partida \1-etan da eta oraindik ez dago talderik'),
  (-1316, 'en', '^El partido es a las (.+) y aún no hay equipos$', 'The match is at \1 and there are no teams yet'),
  (-1316, 'de', '^El partido es a las (.+) y aún no hay equipos$', 'Das Spiel ist um \1 und es gibt noch keine Teams'),
  (-1316, 'it', '^El partido es a las (.+) y aún no hay equipos$', 'La partita è alle \1 e non ci sono ancora le squadre'),
  (-1316, 'nl', '^El partido es a las (.+) y aún no hay equipos$', 'De wedstrijd is om \1 en er zijn nog geen teams'),
  (-1316, 'fr', '^El partido es a las (.+) y aún no hay equipos$', 'Le match est à \1 et il n''y a pas encore d''équipes'),
  (-1317, 'ca', '^Faltan los equipos 👥$', 'Falten els equips 👥'),
  (-1317, 'gl', '^Faltan los equipos 👥$', 'Faltan os equipos 👥'),
  (-1317, 'eu', '^Faltan los equipos 👥$', 'Taldeak falta dira 👥'),
  (-1317, 'en', '^Faltan los equipos 👥$', 'The teams are missing 👥'),
  (-1317, 'de', '^Faltan los equipos 👥$', 'Die Teams fehlen 👥'),
  (-1317, 'it', '^Faltan los equipos 👥$', 'Mancano le squadre 👥'),
  (-1317, 'nl', '^Faltan los equipos 👥$', 'De teams ontbreken 👥'),
  (-1317, 'fr', '^Faltan los equipos 👥$', 'Il manque les équipes 👥'),
  (-1318, 'ca', '^Haz los equipos y se abrirá la votación\. Si no se jugó, márcalo en el partido$', 'Fes els equips i s''obrirà la votació. Si no es va jugar, marca-ho al partit'),
  (-1318, 'gl', '^Haz los equipos y se abrirá la votación\. Si no se jugó, márcalo en el partido$', 'Fai os equipos e abrirase a votación. Se non se xogou, márcao no partido'),
  (-1318, 'eu', '^Haz los equipos y se abrirá la votación\. Si no se jugó, márcalo en el partido$', 'Egin taldeak eta bozketa irekiko da. Jokatu ez bazen, markatu partidan'),
  (-1318, 'en', '^Haz los equipos y se abrirá la votación\. Si no se jugó, márcalo en el partido$', 'Make the teams and voting will open. If it wasn''t played, mark it in the match'),
  (-1318, 'de', '^Haz los equipos y se abrirá la votación\. Si no se jugó, márcalo en el partido$', 'Stell die Teams auf, dann öffnet die Abstimmung. Falls nicht gespielt wurde, markiere es im Spiel'),
  (-1318, 'it', '^Haz los equipos y se abrirá la votación\. Si no se jugó, márcalo en el partido$', 'Fai le squadre e si aprirà il voto. Se non si è giocata, segnalo nella partita'),
  (-1318, 'nl', '^Haz los equipos y se abrirá la votación\. Si no se jugó, márcalo en el partido$', 'Maak de teams en de stemming gaat open. Niet gespeeld? Geef het aan bij de wedstrijd'),
  (-1318, 'fr', '^Haz los equipos y se abrirá la votación\. Si no se jugó, márcalo en el partido$', 'Fais les équipes et le vote s''ouvrira. Si le match n''a pas eu lieu, indique-le'),
  (-1319, 'ca', '^El partido del (.+) no se jugó: no se cobra$', 'El partit del \1 no es va jugar: no es cobra'),
  (-1319, 'gl', '^El partido del (.+) no se jugó: no se cobra$', 'O partido do \1 non se xogou: non se cobra'),
  (-1319, 'eu', '^El partido del (.+) no se jugó: no se cobra$', '\1-ko partida ez zen jokatu: ez da kobratzen'),
  (-1319, 'en', '^El partido del (.+) no se jugó: no se cobra$', 'The match on \1 wasn''t played: nothing is charged'),
  (-1319, 'de', '^El partido del (.+) no se jugó: no se cobra$', 'Das Spiel am \1 fand nicht statt: es wird nichts berechnet'),
  (-1319, 'it', '^El partido del (.+) no se jugó: no se cobra$', 'La partita del \1 non si è giocata: non si paga'),
  (-1319, 'nl', '^El partido del (.+) no se jugó: no se cobra$', 'De wedstrijd van \1 is niet gespeeld: er wordt niets gerekend'),
  (-1319, 'fr', '^El partido del (.+) no se jugó: no se cobra$', 'Le match du \1 n''a pas eu lieu : rien n''est facturé');
