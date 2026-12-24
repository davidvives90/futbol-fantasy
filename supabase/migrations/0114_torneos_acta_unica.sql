-- 0114 · Torneos: una sola acta por partido
--  · La rellena siempre el árbitro, un juez o la organización. El delegado solo la ve.
--  · Antes de cada partido se revisa quién juega (torneo_convocados): salen marcados los que dijeron «Voy», nunca los
--    sancionados. En el acta y en el modo árbitro solo salen esos. Se avisa a quien arbitra 3 horas antes si no se ha revisado.
--  · El acta usa los mismos apuntes que el modo árbitro (torneo_arbitro_eventos): se empieza en uno y se acaba en el otro.
--    Lo guardado con versiones anteriores de la app se convierte en apuntes, para poder corregirlo en el acta nueva.

create table if not exists torneo_convocados (
  partido_id uuid not null references torneo_partidos(id) on delete cascade,
  equipo_id  uuid not null references torneo_equipos(id) on delete cascade,
  clave      text not null,                       -- miembro (uuid) o nombre en minúsculas, como en las sanciones
  miembro_id uuid references miembros(id) on delete cascade,
  nombre     text not null,
  primary key (partido_id, equipo_id, clave)
);
create index if not exists torneo_convocados_equipo on torneo_convocados (equipo_id);
create index if not exists torneo_convocados_miembro on torneo_convocados (miembro_id);
alter table torneo_convocados enable row level security;
revoke all on torneo_convocados from anon, authenticated;
alter table torneo_partidos add column if not exists convocados_en timestamptz;

-- ───────────── Solo árbitro, juez u organización ─────────────
create or replace function _torneo_puede_goles(p_partido uuid, p_equipo uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from torneo_partidos p where p.id = p_partido and p_equipo in (p.local, p.visitante))
         and _torneo_es_juez(p_partido)
$$;

-- ───────────── Quién juega ─────────────
-- Todos los que podrían jugar por un equipo, sin los sancionados. va: lo que contestaron (null = nada)
create or replace function _torneo_candidatos(p_partido uuid, p_equipo uuid)
returns table (id text, clave text, nombre text, dorsal smallint, miembro_id uuid, va boolean, convocado boolean)
language sql stable security definer set search_path = public as $$
  with s as (select x.clave from torneo_partidos p, lateral _torneo_sanciones(p.torneo_id, p.id) x
              where p.id = p_partido and x.equipo_id = p_equipo),
  c as (
    select m.id::text id, m.id::text clave, nombre_miembro(m.id) nombre, pf.dorsal::smallint dorsal, m.id miembro_id,
           (select a.va from torneo_asistencia a where a.partido_id = p_partido and a.miembro_id = m.id) va
      from torneo_equipos e join miembros m on m.liga_id = e.liga_id left join perfiles pf on pf.id = m.perfil_id
     where e.id = p_equipo and not m.espectador and m.estado in ('activo', 'pendiente_registro')
    union all
    select 'n:' || max(x.nombre), lower(trim(x.nombre)), max(x.nombre), null, null, null
      from (select g.nombre from torneo_goles g where g.equipo_id = p_equipo and g.miembro_id is null
            union all select v.nombre from torneo_convocados v where v.equipo_id = p_equipo and v.miembro_id is null) x
     group by lower(trim(x.nombre)))
  select c.id, c.clave, c.nombre, c.dorsal, c.miembro_id, c.va,
         exists (select 1 from torneo_convocados v where v.partido_id = p_partido and v.equipo_id = p_equipo and v.clave = c.clave)
    from c where c.clave not in (select clave from s)
$$;

-- Los del acta y el modo árbitro. Revisado: los convocados. Sin revisar: los que dijeron «Voy» (si nadie ha contestado, todos
-- menos los que dijeron que no). Quien ya tenga algo apuntado sale siempre.
create or replace function _torneo_plantilla_arbitro(p_partido uuid, p_equipo uuid)
returns table (id text, nombre text, dorsal smallint)
language sql stable security definer set search_path = public as $$
  with c as (select * from _torneo_candidatos(p_partido, p_equipo)),
  h as (select exists (select 1 from c where va) alguno, (select convocados_en is not null from torneo_partidos where id = p_partido) revisado),
  e as (select a.autor k from torneo_arbitro_eventos a where a.partido_id = p_partido and not a.borrado and a.autor is not null
        union select a.asistente from torneo_arbitro_eventos a where a.partido_id = p_partido and not a.borrado and a.asistente is not null)
  select c.id, c.nombre, c.dorsal from c, h
   where case when h.revisado then c.convocado
              when c.miembro_id is null then true
              when h.alguno then coalesce(c.va, false)
              else coalesce(c.va, true) end
      or c.id in (select k from e)
$$;

create or replace function torneo_convocados_ver(p_partido uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p torneo_partidos;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found or not _torneo_es_juez(p_partido) then raise exception 'Solo el árbitro, un juez o la organización'; end if;
  return jsonb_build_object('revisado', p.convocados_en is not null, 'equipos', (
    select jsonb_agg(jsonb_build_object(
             'n', x.n, 'nombre', e.nombre, 'de_liga', e.liga_id is not null,
             'jugadores', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'nombre', c.nombre, 'dorsal', c.dorsal, 'va', c.va,
                              'juega', case when p.convocados_en is not null then c.convocado
                                            when e.liga_id is not null and c.miembro_id is not null then coalesce(c.va, false)
                                            else e.liga_id is null end)
                              order by c.va desc nulls last, lower(c.nombre)) from _torneo_candidatos(p.id, e.id) c), '[]'),
             'sancionados', coalesce((select jsonb_agg(s.nombre order by s.nombre) from _torneo_sanciones(p.torneo_id, p.id) s
                                       where s.equipo_id = e.id), '[]')) order by x.n)
      from (values (1, p.local), (2, p.visitante)) x(n, eq) join torneo_equipos e on e.id = x.eq));
end $$;

-- p_lista: [{equipo: 1|2, id: miembro o «n:Nombre»}]
create or replace function torneo_convocados_guardar(p_partido uuid, p_lista jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare p torneo_partidos; x record; v_eq uuid; v_id text; k int := 0; v_falta text;
begin
  select * into p from torneo_partidos where id = p_partido for update;
  if not found or not _torneo_es_juez(p_partido) then raise exception 'Solo el árbitro, un juez o la organización'; end if;
  if jsonb_typeof(p_lista) <> 'array' then raise exception 'Formato no válido'; end if;
  delete from torneo_convocados where partido_id = p_partido;
  for x in select (j ->> 'equipo')::int n, j ->> 'id' id from jsonb_array_elements(p_lista) j loop
    if x.n is null or x.n not in (1, 2) then raise exception 'Equipo no válido'; end if;
    v_eq := case x.n when 1 then p.local else p.visitante end;
    v_id := _torneo_arbitro_jugador(p_partido, v_eq, x.id);
    if v_id is not null then perform _torneo_convocar(p_partido, v_eq, v_id); k := k + 1; end if;
  end loop;
  -- Quien ya sale en el acta no se puede quitar sin borrar antes lo suyo
  select case when left(q.k, 2) = 'n:' then substr(q.k, 3) else nombre_miembro(q.k::uuid) end into v_falta
    from (select equipo, autor k from torneo_arbitro_eventos where partido_id = p_partido and not borrado and tipo <> 'autogol' and autor is not null
          union select equipo, asistente from torneo_arbitro_eventos where partido_id = p_partido and not borrado and asistente is not null) q
   where not exists (select 1 from torneo_convocados v where v.partido_id = p_partido
                        and v.equipo_id = case q.equipo when 1 then p.local else p.visitante end
                        and v.clave = case when left(q.k, 2) = 'n:' then lower(trim(substr(q.k, 3))) else q.k end) limit 1;
  if v_falta is not null then raise exception '% ya sale en el acta: quita antes lo que tiene apuntado', v_falta; end if;
  update torneo_partidos set convocados_en = now() where id = p_partido;
  return k;
end $$;

create or replace function _torneo_convocar(p_partido uuid, p_equipo uuid, p_id text) returns void
language sql security definer set search_path = public as $$
  insert into torneo_convocados (partido_id, equipo_id, clave, miembro_id, nombre)
  select p_partido, p_equipo, case when left(p_id, 2) = 'n:' then lower(trim(substr(p_id, 3))) else p_id end,
         case when left(p_id, 2) = 'n:' then null else p_id::uuid end,
         case when left(p_id, 2) = 'n:' then trim(substr(p_id, 3)) else nombre_miembro(p_id::uuid) end
  on conflict do nothing
$$;

-- ───────────── El acta y los apuntes, siempre iguales ─────────────
-- Rehace los apuntes desde el resultado y los datos de los jugadores (versiones anteriores de la app, o resultado directo).
create or replace function _torneo_apuntes_desde_acta(p_partido uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p torneo_partidos; v_dep text; v_sets boolean; i int; v_eq uuid; v_total int; v_suma int; g record; k text;
begin
  if current_setting('ff.arbitro_enviar', true) = '1' then return; end if;
  select * into p from torneo_partidos where id = p_partido;
  select t.deporte, coalesce(d.ficha ->> 'marcador', '') = 'sets' into v_dep, v_sets
    from torneos t join deportes d on d.id = t.deporte where t.id = p.torneo_id;
  update torneo_arbitro_eventos set borrado = true, actualizado_en = now() where partido_id = p_partido and not borrado;
  if p.goles_local is null then return; end if;
  for i in 1 .. 2 loop
    v_eq := case i when 1 then p.local else p.visitante end;
    v_total := case i when 1 then p.goles_local else p.goles_visitante end;
    v_suma := 0;
    for g in select * from torneo_goles where partido_id = p_partido and equipo_id = v_eq order by nombre loop
      k := coalesce(g.miembro_id::text, 'n:' || g.nombre);
      v_suma := v_suma + g.goles;
      insert into torneo_arbitro_eventos (id, partido_id, equipo, tipo, jugada, valor, autor)
      select gen_random_uuid(), p_partido, i, x.tipo, x.jugada, x.valor, k
        from (select 'jugada' tipo, '_portero' jugada, 0 valor, 1 veces where g.portero
              union all select 'gol', null, case when v_dep = 'futbol' then 1 else g.goles end,
                               case when g.goles = 0 then 0 when v_dep = 'futbol' then g.goles else 1 end
              union all select 'jugada', 'asistencia', 0, g.asistencias
              union all select 'jugada', '_amarilla', 0, g.amarillas
              union all select 'jugada', '_roja', 0, 1 where g.roja
              union all select 'jugada', '_mvp', 0, 1 where g.mvp) x, generate_series(1, x.veces);
    end loop;
    if v_sets then
      insert into torneo_arbitro_eventos (id, partido_id, equipo, tipo) select gen_random_uuid(), p_partido, i, 'set' from generate_series(1, v_total);
    elsif v_total > v_suma then
      insert into torneo_arbitro_eventos (id, partido_id, equipo, tipo, valor)
      select gen_random_uuid(), p_partido, i, 'gol', case when v_dep = 'futbol' then 1 else v_total - v_suma end
        from generate_series(1, case when v_dep = 'futbol' then v_total - v_suma else 1 end);
    end if;
  end loop;
end $$;

do $mig$
declare r record; s text; s2 text;
begin
  for r in select * from (values
    -- La asistencia y el MVP valen en todos los deportes; quien se apunta en directo queda convocado
    ('_torneo_arbitro_anotar(uuid,jsonb)', $a$      if v_jug = '_mvp' then v_valor := 0;$a$, $b$      if v_jug in ('_mvp', 'asistencia') then v_valor := 0;$b$),
    ('_torneo_arbitro_anotar(uuid,jsonb)', $a$    insert into torneo_arbitro_eventos ($a$,
     $b$    if p.convocados_en is not null and v_autor is not null then
      perform _torneo_convocar(p_partido, case when v_tipo = 'autogol' then v_rival else v_equipo end, v_autor);
    end if;
    if p.convocados_en is not null and v_asis is not null then perform _torneo_convocar(p_partido, v_equipo, v_asis); end if;
    insert into torneo_arbitro_eventos ($b$),
    ('_torneo_arbitro_enviar(uuid,jsonb)', $a$  perform torneo_resultado($a$, $b$  perform set_config('ff.arbitro_enviar', '1', true);
  perform torneo_resultado($b$),
    ('_torneo_arbitro_enviar(uuid,jsonb)', $a$  return jsonb_build_object('oficial'$a$, $b$  perform set_config('ff.arbitro_enviar', '', true);
  return jsonb_build_object('oficial'$b$),
    ('_torneo_arbitro_datos(uuid)', $a$    'decide', coalesce(v_decide, false),$a$, $b$    'decide', coalesce(v_decide, false), 'revisado', p.convocados_en is not null,$b$),
    ('torneo_goles_partido(uuid)', $a$    'juez', _torneo_es_juez(p_partido));$a$, $b$    'juez', _torneo_es_juez(p_partido),
    'revisado', p.convocados_en is not null,
    'juegan', jsonb_build_array((select count(*) from torneo_convocados where partido_id = p_partido and equipo_id = p.local),
                                (select count(*) from torneo_convocados where partido_id = p_partido and equipo_id = p.visitante)));$b$),
    ('torneo_resultado(uuid,smallint,smallint,smallint,smallint,smallint,smallint)', $a$  if p.fase = 'playoff' then perform _torneo_avanzar(p.torneo_id); end if;$a$,
     $b$  if p_local is null then delete from torneo_goles where partido_id = p_partido; end if;  -- 0114: quitar el resultado vacía el acta
  perform _torneo_apuntes_desde_acta(p_partido);
  if p.fase = 'playoff' then perform _torneo_avanzar(p.torneo_id); end if;$b$),
    ('torneo_guardar_goles(uuid,uuid,jsonb)', $a$    perform _torneo_aplicar_sanciones(e.torneo_id, p_partido);$a$, $b$    perform _torneo_aplicar_sanciones(e.torneo_id, p_partido);
    perform _torneo_apuntes_desde_acta(p_partido);$b$),
    ('_torneo_aplicar_sanciones(uuid,uuid)', $a$  for s in select x.*, m.perfil_id$a$, $b$  delete from torneo_convocados v using torneo_partidos p
   where p.id = v.partido_id and p.torneo_id = p_torneo and p.goles_local is null
     and exists (select 1 from _torneo_sanciones(p_torneo, p.id) x where x.equipo_id = v.equipo_id and x.clave = v.clave);
  for s in select x.*, m.perfil_id$b$),
    ('torneo_responder(uuid,boolean)', $a$  on conflict (partido_id, miembro_id) do update set va = excluded.va;$a$, $b$  on conflict (partido_id, miembro_id) do update set va = excluded.va;
  -- 0114: si ya se había revisado quién juega, el cambio de última hora también cuenta
  if p.convocados_en is not null then
    if p_va then perform _torneo_convocar(p_partido, v_eq, v_m::text);
    else delete from torneo_convocados where partido_id = p_partido and equipo_id = v_eq and clave = v_m::text
            and not exists (select 1 from torneo_arbitro_eventos a where a.partido_id = p_partido and not a.borrado and v_m::text in (a.autor, a.asistente)); end if;
  end if;$b$),
    ('torneo_recordatorios()', $a$  return n;$a$, $b$  -- 0114: quien arbitra (o, sin árbitro, la organización) revisa quién juega antes de cada partido
  for p in select * from torneo_partidos
            where goles_local is null and convocados_en is null and fecha_hora between now() and now() + interval '3 hours'
  loop
    insert into torneo_avisos_enviados (torneo_id, clave) values (p.torneo_id, 'quien:' || p.id) on conflict do nothing;
    if found then
      perform _torneo_avisar(p.torneo_id,
        case when p.arbitro is not null then array[p.arbitro]
             else array(select organizador from torneos where id = p.torneo_id
                        union select perfil_id from torneo_personas where torneo_id = p.torneo_id and rol = 'coorganizador') end,
        'Revisa quién juega', _torneo_texto_partido(p.id));
      n := n + 1;
    end if;
  end loop;
  return n;$b$)
  ) v(f, a, b) loop
    s := pg_get_functiondef(r.f::regprocedure);
    s2 := replace(s, r.a, r.b);
    if s2 = s then raise exception 'No encaja: % (%)', r.f, r.a; end if;
    execute s2;
  end loop;
end $mig$;

-- Lo ya jugado: apuntes para poder abrirlo y corregirlo en el acta nueva
do $$
declare x uuid;
begin
  for x in select p.id from torneo_partidos p where p.goles_local is not null
             and not exists (select 1 from torneo_arbitro_eventos a where a.partido_id = p.id and not a.borrado) loop
    perform _torneo_apuntes_desde_acta(x);
  end loop;
end $$;

insert into avisos_traducciones (orden, patron, idioma, plantilla)
select -1067, '^Revisa quién juega$', l.idioma,
       (array['Revisa qui juga', 'Revisa quen xoga', 'Begiratu nork jokatzen duen', 'Check who''s playing', 'Prüfe, wer spielt', 'Controlla chi gioca', 'Controleer wie speelt', 'Vérifie qui joue'])[l.n]
  from unnest(array['ca','gl','eu','en','de','it','nl','fr']) with ordinality l(idioma, n);

do $$
declare f text;
begin
  foreach f in array array['torneo_convocados_ver(uuid)', 'torneo_convocados_guardar(uuid,jsonb)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['_torneo_candidatos(uuid,uuid)', '_torneo_convocar(uuid,uuid,text)', '_torneo_apuntes_desde_acta(uuid)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
