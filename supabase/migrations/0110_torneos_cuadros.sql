-- 0110 · Torneos: cuadros con cualquier número de equipos y promoción
--  · Cuadro de 3 a 64 equipos: los mejores sembrados pasan directos la primera ronda (exentos).
--  · Mejores terceros (o el siguiente puesto) de los grupos para completar el cuadro.
--  · Promoción entre divisiones: los que se salvan por poco arriba contra los que casi suben abajo.
--    Quien gana la promoción juega arriba la temporada siguiente.

alter table torneo_partidos drop constraint if exists torneo_partidos_fase_check;
alter table torneo_partidos add constraint torneo_partidos_fase_check check (fase in ('liga', 'playoff', 'promocion'));
alter table torneo_divisiones add column if not exists promocion smallint not null default 0 check (promocion between 0 and 5);

create table if not exists torneo_exentos (
  torneo_id uuid not null references torneos(id) on delete cascade,
  ronda     smallint not null,
  llave     smallint not null,
  equipo_id uuid not null references torneo_equipos(id) on delete cascade,
  primary key (torneo_id, ronda, llave)
);
alter table torneo_exentos enable row level security;
revoke all on torneo_exentos from anon, authenticated;

-- Llave genérica (playoff o promoción)
create or replace function _torneo_llave_fase(p_torneo uuid, p_fase text, p_ronda int, p_llave int)
returns table (ganador uuid, perdedor uuid)
language plpgsql stable security definer set search_path = public as $$
declare ida torneo_partidos; vta torneo_partidos; ga int; gb int; ult torneo_partidos; v_ex uuid;
begin
  if p_fase = 'playoff' then
    select equipo_id into v_ex from torneo_exentos where torneo_id = p_torneo and ronda = p_ronda and llave = p_llave;
    if v_ex is not null then ganador := v_ex; perdedor := null; return next; return; end if;
  end if;
  select * into ida from torneo_partidos where torneo_id = p_torneo and fase = p_fase and ronda = p_ronda and llave = p_llave and not vuelta;
  select * into vta from torneo_partidos where torneo_id = p_torneo and fase = p_fase and ronda = p_ronda and llave = p_llave and vuelta;
  if ida.id is null or ida.goles_local is null or (vta.id is not null and vta.goles_local is null) then return; end if;
  ga := ida.goles_local + coalesce(vta.goles_visitante, 0);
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

create or replace function _torneo_llave(p_torneo uuid, p_ronda int, p_llave int)
returns table (ganador uuid, perdedor uuid)
language sql stable security definer set search_path = public as $$
  select * from _torneo_llave_fase(p_torneo, 'playoff', p_ronda, p_llave)
$$;

-- Crea las llaves de una ronda. Si a una pareja le falta un equipo (null), el otro pasa directo.
create or replace function _torneo_crear_ronda(p_torneo uuid, p_ronda int, p_pares uuid[], p_ida_vuelta boolean,
                                               p_fecha timestamptz, p_campo text) returns void
language plpgsql security definer set search_path = public as $$
declare k int; v_jornada int; a uuid; b uuid;
begin
  select coalesce(max(jornada), 0) + 1 into v_jornada from torneo_partidos where torneo_id = p_torneo;
  for k in 1 .. coalesce(array_length(p_pares, 1), 0) / 2 loop
    a := p_pares[2 * k - 1]; b := p_pares[2 * k];
    if a is null or b is null then
      if coalesce(a, b) is not null then
        insert into torneo_exentos (torneo_id, ronda, llave, equipo_id) values (p_torneo, p_ronda, k, coalesce(a, b))
        on conflict (torneo_id, ronda, llave) do update set equipo_id = excluded.equipo_id;
      end if;
      continue;
    end if;
    insert into torneo_partidos (torneo_id, jornada, fase, ronda, llave, local, visitante, fecha_hora, campo)
    values (p_torneo, v_jornada, 'playoff', p_ronda, k, a, b, p_fecha, p_campo);
    if p_ida_vuelta and p_ronda > 2 then
      insert into torneo_partidos (torneo_id, jornada, fase, ronda, llave, vuelta, local, visitante, fecha_hora, campo)
      values (p_torneo, v_jornada + 1, 'playoff', p_ronda, k, true, b, a, p_fecha + interval '7 days', p_campo);
    end if;
  end loop;
end $$;

-- Avanzar: tiene en cuenta los exentos
create or replace function _torneo_avanzar(p_torneo uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t torneos; r int; k int; g uuid; p uuid; ganadores uuid[] := '{}'; perdedores uuid[] := '{}'; v_fecha timestamptz;
        v_campo text;
begin
  select * into t from torneos where id = p_torneo;
  select min(ronda) into r from torneo_partidos where torneo_id = p_torneo and fase = 'playoff' and ronda >= 2;
  if r is null then return; end if;
  for k in 1 .. r / 2 loop
    select x.ganador, x.perdedor into g, p from _torneo_llave(p_torneo, r, k) x;
    if g is null then return; end if;
    ganadores := ganadores || g;
    if p is not null then perdedores := perdedores || p; end if;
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
  if r = 4 and t.playoff_tercer and array_length(perdedores, 1) = 2 then
    insert into torneo_partidos (torneo_id, jornada, fase, ronda, llave, local, visitante, fecha_hora, campo)
    select p_torneo, max(jornada), 'playoff', 0, 1, perdedores[1], perdedores[2], v_fecha, v_campo
      from torneo_partidos where torneo_id = p_torneo;
  end if;
end $$;

-- Playoffs / cuadro con cualquier número de equipos (2 a 64).
-- p_mejores: cuántos de los siguientes puestos (los «mejores terceros») entran además, ordenados por puntos,
-- diferencia y goles a favor entre todas las divisiones o grupos.
drop function if exists torneo_generar_playoffs(uuid, smallint, boolean, boolean, timestamptz, text);
create or replace function torneo_generar_playoffs(p_torneo uuid, p_por_division smallint, p_ida_vuelta boolean,
                                                   p_tercer boolean, p_fecha timestamptz, p_campo text,
                                                   p_mejores smallint default 0) returns int
language plpgsql security definer set search_path = public as $$
declare t torneos; d record; v_cl jsonb; sembrados uuid[] := '{}'; n int; b int := 2; orden int[] := array[1, 2];
        nuevo int[]; x int; pares uuid[] := '{}'; pos int; v_extra jsonb := '[]';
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
  delete from torneo_exentos where torneo_id = p_torneo;
  if t.formato = 'eliminatoria' then
    select array_agg(id order by random()) into sembrados from torneo_equipos where torneo_id = p_torneo and estado = 'inscrito';
  else
    for pos in 0 .. greatest(p_por_division, 1) - 1 loop
      for d in select * from torneo_divisiones where torneo_id = p_torneo order by orden loop
        v_cl := torneo_clasificacion(d.id);
        if jsonb_array_length(v_cl) > pos then
          sembrados := sembrados || (v_cl -> pos ->> 'equipo')::uuid;
        end if;
      end loop;
    end loop;
    if coalesce(p_mejores, 0) > 0 then
      for d in select * from torneo_divisiones where torneo_id = p_torneo order by orden loop
        v_cl := torneo_clasificacion(d.id);
        if jsonb_array_length(v_cl) > greatest(p_por_division, 1) then
          v_extra := v_extra || jsonb_build_array(v_cl -> greatest(p_por_division, 1)::int);
        end if;
      end loop;
      sembrados := sembrados || array(
        select (e ->> 'equipo')::uuid from jsonb_array_elements(v_extra) e
         order by (e ->> 'pts')::int desc, (e ->> 'dif')::int desc, (e ->> 'gf')::int desc, e ->> 'nombre'
         limit p_mejores);
    end if;
  end if;
  n := coalesce(array_length(sembrados, 1), 0);
  if n < 2 or n > 64 then
    raise exception 'Para el cuadro hacen falta entre 2 y 64 equipos (ahora salen %)', n;
  end if;
  while b < n loop b := b * 2; end loop;
  -- orden del cuadro para que 1.º y 2.º solo se crucen en la final; los huecos (sembrado > n) son exentos
  while array_length(orden, 1) < b loop
    nuevo := '{}';
    foreach x in array orden loop
      nuevo := nuevo || x || (2 * array_length(orden, 1) + 1 - x);
    end loop;
    orden := nuevo;
  end loop;
  foreach x in array orden loop
    pares := pares || case when x <= n then sembrados[x] end;
  end loop;
  update torneos set estado = 'en_curso', playoff_ida_vuelta = p_ida_vuelta, playoff_tercer = p_tercer where id = p_torneo;
  perform _torneo_crear_ronda(p_torneo, b, pares, p_ida_vuelta, p_fecha, p_campo);
  return n;
end $$;

-- ───────────── Promoción ─────────────
-- Por cada división con «promocion» = k > 0 y otra por debajo: los k últimos que se salvan arriba
-- contra los k primeros que no suben directos abajo (el mejor de arriba contra el peor de abajo).
-- Los partidos van con fase 'promocion', ronda = orden de la división de arriba y llave = cruce.
create or replace function torneo_generar_promocion(p_torneo uuid, p_ida_vuelta boolean, p_fecha timestamptz, p_campo text)
returns int language plpgsql security definer set search_path = public as $$
declare t torneos; d record; ab torneo_divisiones; v_arr jsonb; v_aba jsonb; n_arr int; i int; k int; a uuid; b uuid;
        v_jornada int; total int := 0;
begin
  t := exigir_organizador(p_torneo);
  if exists (select 1 from torneo_partidos where torneo_id = p_torneo and fase = 'liga' and goles_local is null) then
    raise exception 'Faltan resultados de la liga';
  end if;
  if exists (select 1 from torneo_partidos where torneo_id = p_torneo and fase = 'promocion' and goles_local is not null) then
    raise exception 'La promoción ya ha empezado';
  end if;
  delete from torneo_partidos where torneo_id = p_torneo and fase = 'promocion';
  select coalesce(max(jornada), 0) + 1 into v_jornada from torneo_partidos where torneo_id = p_torneo;
  for d in select * from torneo_divisiones where torneo_id = p_torneo and promocion > 0 order by orden loop
    select * into ab from torneo_divisiones where torneo_id = p_torneo and orden = d.orden + 1;
    if not found then continue; end if;
    v_arr := torneo_clasificacion(d.id); v_aba := torneo_clasificacion(ab.id);
    n_arr := jsonb_array_length(v_arr);
    for i in 1 .. d.promocion loop
      -- arriba: puesto n - bajan - promocion + i (1 = el mejor de los que juegan); abajo: suben + promocion - i + 1
      k := n_arr - d.bajan - d.promocion + i;
      a := (v_arr -> (k - 1) ->> 'equipo')::uuid;
      b := (v_aba -> (ab.suben + d.promocion - i) ->> 'equipo')::uuid;
      continue when a is null or b is null or k < 1;
      insert into torneo_partidos (torneo_id, jornada, fase, ronda, llave, local, visitante, fecha_hora, campo)
      values (p_torneo, v_jornada, 'promocion', d.orden, i, b, a, p_fecha, p_campo);
      if p_ida_vuelta then
        insert into torneo_partidos (torneo_id, jornada, fase, ronda, llave, vuelta, local, visitante, fecha_hora, campo)
        values (p_torneo, v_jornada + 1, 'promocion', d.orden, i, true, a, b, p_fecha + interval '7 days', p_campo);
      end if;
      total := total + 1;
    end loop;
  end loop;
  if total = 0 then raise exception 'No hay cruces de promoción: indica cuántos juegan en cada división'; end if;
  return total;
end $$;

create or replace function torneo_editar_division(p_division uuid, p_suben smallint, p_bajan smallint, p_promocion smallint)
returns void language plpgsql security definer set search_path = public as $$
declare dv torneo_divisiones;
begin
  select * into dv from torneo_divisiones where id = p_division;
  if not found then raise exception 'División no encontrada'; end if;
  perform exigir_organizador(dv.torneo_id);
  update torneo_divisiones set suben = coalesce(p_suben, suben), bajan = coalesce(p_bajan, bajan),
         promocion = coalesce(p_promocion, promocion) where id = p_division;
end $$;

-- Nueva temporada: ascensos, descensos y lo que diga la promoción
create or replace function torneo_nueva_temporada(p_torneo uuid, p_nombre text) returns uuid
language plpgsql security definer set search_path = public as $$
declare t torneos; v_id uuid; d record; v_cl jsonb; n int; i int; destino int; v_div uuid; e torneo_equipos;
        v_max int; v_dest jsonb := '{}'; pr record; g uuid; pe uuid; k text;
begin
  t := exigir_organizador(p_torneo);
  if exists (select 1 from torneo_partidos where torneo_id = p_torneo and fase in ('liga', 'promocion') and goles_local is null) then
    raise exception 'Faltan resultados de la liga o de la promoción';
  end if;
  insert into torneos (nombre, deporte, organizador, vueltas, pts_victoria, pts_empate, pts_derrota, desempates,
                       cuota_equipo, jugadores_min, jugadores_max, formato, playoff_ida_vuelta, playoff_tercer,
                       sancion_roja, amarillas_ciclo, espectadores)
  values (left(trim(coalesce(nullif(trim(p_nombre), ''), t.nombre)), 60), t.deporte, t.organizador, t.vueltas,
          t.pts_victoria, t.pts_empate, t.pts_derrota, t.desempates, t.cuota_equipo, t.jugadores_min, t.jugadores_max,
          t.formato, t.playoff_ida_vuelta, t.playoff_tercer, t.sancion_roja, t.amarillas_ciclo, t.espectadores)
  returning id into v_id;
  insert into torneo_divisiones (torneo_id, nombre, orden, suben, bajan, promocion)
  select v_id, nombre, orden, suben, bajan, promocion from torneo_divisiones where torneo_id = p_torneo;
  -- la organización (co-organizadores, árbitros y jueces) sigue; los espectadores también
  insert into torneo_personas (torneo_id, perfil_id, rol)
  select v_id, perfil_id, rol from torneo_personas where torneo_id = p_torneo;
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
      v_dest := v_dest || jsonb_build_object(v_cl -> i ->> 'equipo', destino);
    end loop;
  end loop;
  -- promoción: el ganador juega en la división de arriba (ronda), el perdedor en la de abajo
  for pr in select distinct ronda, llave from torneo_partidos where torneo_id = p_torneo and fase = 'promocion' loop
    select x.ganador, x.perdedor into g, pe from _torneo_llave_fase(p_torneo, 'promocion', pr.ronda, pr.llave) x;
    if g is null then raise exception 'Hay una promoción empatada sin penaltis'; end if;
    v_dest := v_dest || jsonb_build_object(g::text, pr.ronda, pe::text, pr.ronda + 1);
  end loop;
  for k in select jsonb_object_keys(v_dest) loop
    select * into e from torneo_equipos where id = k::uuid;
    select id into v_div from torneo_divisiones where torneo_id = v_id and orden = (v_dest ->> k)::int;
    insert into torneo_equipos (torneo_id, division_id, nombre, liga_id, delegado, estado, jugadores)
    values (v_id, v_div, e.nombre, e.liga_id, e.delegado, 'inscrito', e.jugadores);
  end loop;
  update torneos set estado = 'terminado' where id = p_torneo;
  return v_id;
end $$;

-- Aviso de la promoción (el de playoffs ya existe)
create or replace function t_torneo_partido_aviso() returns trigger
language plpgsql security definer set search_path = public as $$
declare t torneos; v_l text; v_v text; v_marcador text;
begin
  select * into t from torneos where id = new.torneo_id;
  if tg_op = 'INSERT' then
    if new.fase = 'liga' then
      perform _torneo_avisar_una_vez(t.id, 'calendario', _torneo_destinatarios(t.id), 'Ya está el calendario de ' || t.nombre,
                                     'Mira cuándo juega tu equipo');
    elsif new.fase = 'promocion' then
      perform _torneo_avisar_una_vez(t.id, 'promocion', _torneo_destinatarios(t.id), 'Ya hay promoción en ' || t.nombre,
                                     'Mira quién se juega subir');
    else
      perform _torneo_avisar_una_vez(t.id, 'ronda' || new.ronda, _torneo_destinatarios(t.id),
                                     'Ya hay ' || _torneo_nombre_ronda(new.ronda) || ' en ' || t.nombre,
                                     'Mira el cuadro');
    end if;
    return new;
  end if;
  select nombre into v_l from torneo_equipos where id = new.local;
  select nombre into v_v from torneo_equipos where id = new.visitante;
  if new.goles_local is not null and (old.goles_local is distinct from new.goles_local
                                      or old.goles_visitante is distinct from new.goles_visitante) then
    v_marcador := v_l || ' ' || new.goles_local || ' – ' || new.goles_visitante || ' ' || v_v
                  || case when new.penaltis_local is not null then ' (' || new.penaltis_local || '-' || new.penaltis_visitante || ' pen.)' else '' end;
    perform _torneo_avisar(t.id,
      _torneo_destinatarios(t.id, array[new.local, new.visitante], false)
        || array(select perfil_id from torneo_personas where torneo_id = t.id and rol = 'espectador'),
      'Resultado: ' || v_marcador, t.nombre);
  elsif new.goles_local is null and old.fecha_hora is not null
        and (old.fecha_hora is distinct from new.fecha_hora or old.campo is distinct from new.campo) then
    update torneo_partidos set recordado = false where id = new.id and recordado;
    perform _torneo_avisar(t.id, _torneo_destinatarios(t.id, array[new.local, new.visitante], false),
      'Partido cambiado', _torneo_texto_partido(new.id));
  end if;
  return new;
end $$;

-- Resultado: la promoción también admite penaltis
create or replace function torneo_resultado(p_partido uuid, p_local smallint default null, p_visitante smallint default null,
                                            p_tarjetas_local smallint default 0, p_tarjetas_visitante smallint default 0,
                                            p_penaltis_local smallint default null, p_penaltis_visitante smallint default null)
returns void language plpgsql security definer set search_path = public as $$
declare p torneo_partidos;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  if not _torneo_es_juez(p_partido) then raise exception 'Solo el árbitro, un juez o la organización'; end if;
  if p.fase = 'playoff' and p.ronda > 0 then
    if exists (select 1 from torneo_partidos where torneo_id = p.torneo_id and fase = 'playoff'
                and (ronda between 2 and p.ronda - 1 or (ronda = 0 and p.ronda = 4)) and goles_local is not null) then
      raise exception 'La ronda siguiente ya se ha jugado: no se puede cambiar este resultado';
    end if;
    delete from torneo_partidos where torneo_id = p.torneo_id and fase = 'playoff'
       and (ronda between 2 and p.ronda - 1 or (ronda = 0 and p.ronda >= 4));
    delete from torneo_exentos where torneo_id = p.torneo_id and ronda between 2 and p.ronda - 1;
    update torneos set estado = 'en_curso' where id = p.torneo_id and estado = 'terminado';
  end if;
  update torneo_partidos set goles_local = p_local, goles_visitante = p_visitante,
         tarjetas_local = coalesce(p_tarjetas_local, 0), tarjetas_visitante = coalesce(p_tarjetas_visitante, 0),
         penaltis_local = case when p_local is not null and p.fase in ('playoff', 'promocion') then p_penaltis_local end,
         penaltis_visitante = case when p_local is not null and p.fase in ('playoff', 'promocion') then p_penaltis_visitante end
   where id = p_partido;
  if p.fase = 'playoff' then perform _torneo_avanzar(p.torneo_id); end if;
end $$;

-- Exentos visibles en el detalle y en el enlace público
create or replace function torneo_exentos_de(p_torneo uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('ronda', ronda, 'llave', llave, 'equipo', equipo_id) order by ronda desc, llave), '[]')
    from torneo_exentos where torneo_id = p_torneo and es_de_torneo(p_torneo)
$$;

do $$
declare f text;
begin
  foreach f in array array['torneo_generar_playoffs(uuid,smallint,boolean,boolean,timestamptz,text,smallint)',
    'torneo_generar_promocion(uuid,boolean,timestamptz,text)', 'torneo_editar_division(uuid,smallint,smallint,smallint)',
    'torneo_exentos_de(uuid)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  revoke execute on function _torneo_llave_fase(uuid, text, int, int) from public, anon, authenticated;
end $$;
