-- 0125 · Menos avisos: los logros van juntos en uno solo y el resumen diario no repite lo que ya está en la lista

-- Un solo aviso de logros por persona hasta que lo lee: los siguientes se suman a él, sin volver a sonar.
create or replace function _avisar_logros(p_perfil uuid, p_liga uuid, p_lineas text[], p_ruta text) returns void
language plpgsql security definer set search_path = public as $$
declare v_idi text; v_lineas text[]; a notificaciones; n int;
begin
  if p_perfil is null or coalesce(cardinality(p_lineas), 0) = 0 then return; end if;
  select coalesce(idioma, 'es') into v_idi from perfiles where id = p_perfil;
  -- «X consigue «Y»» o, si es mío, solo el nombre del logro
  select array_agg(case when l ~ ' consigue «.+»$' then traducir_aviso(l, v_idi) else _logro_en(l, v_idi) end order by k)
    into v_lineas from unnest(p_lineas) with ordinality x(l, k);
  select * into a from notificaciones
   where perfil_id = p_perfil and tipo = 'logro' and not leida and creado_en > now() - interval '7 days'
     and titulo not like '🏅 % · %' and cuerpo not like '%!'      -- los avisos antiguos, de uno en uno, se quedan como están
   order by creado_en desc limit 1 for update;
  if found then
    v_lineas := string_to_array(a.cuerpo, E'\n')
                || array(select l from unnest(v_lineas) with ordinality x(l, k) where l <> all (string_to_array(a.cuerpo, E'\n')) order by k);
  end if;
  n := cardinality(v_lineas);
  if a.id is not null then
    update notificaciones set titulo = '🏅 ' || traducir_aviso(n || ' logros nuevos', v_idi), cuerpo = array_to_string(v_lineas, E'\n'),
           creado_en = now(), liga_id = p_liga,
           -- Logros míos en varias ligas: se abre la pantalla con todas
           ruta = p_ruta || case when liga_id is distinct from p_liga
                                  and exists (select 1 from miembros where perfil_id = p_perfil and p_ruta = '/logros/' || id) then '?todas=1' else '' end
     where id = a.id and n > cardinality(string_to_array(a.cuerpo, E'\n'));
  else
    insert into notificaciones (perfil_id, liga_id, tipo, titulo, cuerpo, ruta)
    values (p_perfil, p_liga, 'logro',
            '🏅 ' || traducir_aviso(case when n = 1 then 'Logro nuevo' else n || ' logros nuevos' end, v_idi),
            array_to_string(v_lineas, E'\n'), p_ruta);
  end if;
end $$;
revoke execute on function _avisar_logros(uuid, uuid, text[], text) from public, anon, authenticated;

create or replace function evaluar_logros(p_miembro uuid, p_partido uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare v_liga uuid; v_perfil uuid; m jsonb; c record; n int; k int := 0; v_nuevos text[] := '{}';
        v_mios text[] := '{}'; v_sonados text[] := '{}'; v_nombre text; r record;
begin
  select liga_id, perfil_id into v_liga, v_perfil from miembros where id = p_miembro;
  if v_liga is null then return 0; end if;
  m := metricas_logros(p_miembro);
  for c in select * from logros_catalogo where coalesce((m ->> familia)::numeric, 0) >= umbral order by orden loop
    insert into logros (liga_id, miembro_id, tipo, partido_id) values (v_liga, p_miembro, c.codigo, p_partido)
    on conflict (miembro_id, tipo) do nothing;
    get diagnostics n = row_count;
    if n > 0 then k := k + 1; v_nuevos := v_nuevos || c.codigo; end if;
  end loop;
  if k > 0 and coalesce(current_setting('ff.sin_avisos', true), '') <> '1' then
    for c in select distinct on (familia) * from logros_catalogo where codigo = any (v_nuevos) order by familia, nivel desc loop
      -- 0125: con la porra apagada, sus logros tampoco se avisan
      continue when c.categoria = 'porra' and not porra_global();
      v_nombre := nombre_logro(c.codigo);
      v_mios := v_mios || v_nombre;
      -- Los más difíciles se cuentan a toda la liga
      if c.nivel >= 4 or (c.categoria = 'humor' and c.nivel >= 2) then
        v_sonados := v_sonados || (nombre_miembro(p_miembro) || ' consigue «' || v_nombre || '»');
      end if;
    end loop;
    perform _avisar_logros(v_perfil, v_liga, v_mios, '/logros/' || p_miembro);
    if cardinality(v_sonados) > 0 then
      for r in select perfil_id from miembros where liga_id = v_liga and estado = 'activo' and perfil_id is distinct from v_perfil loop
        perform _avisar_logros(r.perfil_id, v_liga, v_sonados, '/logros/' || p_miembro);
      end loop;
    end if;
  end if;
  return k;
end $$;

-- Resumen diario: si solo hay una novedad se manda esa misma, sin crear otra; si hay varias, el resumen suena en el
-- móvil pero no cuenta como nuevo en la campana (las novedades ya están ahí).
create or replace function enviar_resumen_diario() returns integer
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in
    select perfil_id, count(*) as cuantos, max(id) as id,
           string_agg(distinct titulo, ' · ') filter (where titulo is not null) as titulos,
           (array_agg(liga_id order by creado_en desc))[1] as liga
      from notificaciones
     where push_estado = 'resumen' and creado_en > now() - interval '36 hours'
     group by perfil_id
  loop
    if r.cuantos = 1 then
      update notificaciones set push_estado = 'pendiente' where id = r.id;
    else
      insert into notificaciones (perfil_id, liga_id, tipo, titulo, cuerpo, ruta, leida)
      values (r.perfil_id, r.liga, 'resumen_diario', 'Tienes ' || r.cuantos || ' novedades', left(r.titulos, 180), '/avisos', true);
      update notificaciones set push_estado = 'resumida'
       where perfil_id = r.perfil_id and push_estado = 'resumen';
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

-- Las frases con humor son del comienzo de la subasta: salían también en «X es tuyo» o «Te han superado»
do $mig$
declare d text; n text;
begin
  d := pg_get_functiondef('notificar(uuid[],uuid,text,text,text,text)'::regprocedure);
  n := replace(d, 'case when v_liga_humor and coalesce(pf.avisos_humor, true)',
                  'case when v_liga_humor and coalesce(pf.avisos_humor, true) and (p_tipo <> ''subasta'' or p_titulo = ''🔨 Nueva subasta'')');
  if n = d then raise exception 'No encaja: notificar'; end if;
  execute n;
end $mig$;

insert into avisos_traducciones (idioma, orden, patron, plantilla)
select i, -1320 - k, p, t from (values
  (1, '^Logro nuevo$', array['Assoliment nou', 'Logro novo', 'Lorpen berria', 'New achievement', 'Neuer Erfolg', 'Nuovo traguardo', 'Nieuwe prestatie', 'Nouveau succès']),
  (2, '^([0-9]+) logros nuevos$', array['\1 assoliments nous', '\1 logros novos', '\1 lorpen berri', '\1 new achievements', '\1 neue Erfolge', '\1 nuovi traguardi', '\1 nieuwe prestaties', '\1 nouveaux succès'])
) v(k, p, ts) cross join lateral unnest(array['ca', 'gl', 'eu', 'en', 'de', 'it', 'nl', 'fr'], ts) as x(i, t);
