-- 0124 · Reportar y bloquear a personas de tus ligas, y reportar una liga (lo pide Google a las apps con fotos y textos)
--  · Los reportes de un jugador los ven los administradores de esa liga (salvo que el reportado sea uno de ellos) y el equipo.
--  · Los de una liga, solo el equipo. Nunca se dice al administrador ni al reportado quién lo ha enviado.
--  · Bloquear es personal: sin su foto (en la app), sin sus ofertas y sin avisos suyos. El otro no se entera.

create table if not exists bloqueos_persona (
  perfil_id uuid not null references perfiles(id) on delete cascade,
  bloqueado uuid not null references perfiles(id) on delete cascade,
  liga_id   uuid references ligas(id) on delete set null,
  creado_en timestamptz not null default now(),
  primary key (perfil_id, bloqueado),
  check (perfil_id <> bloqueado)
);
create index if not exists bloqueos_persona_bloqueado on bloqueos_persona (bloqueado);

create table if not exists reportes (
  id            uuid primary key default gen_random_uuid(),
  tipo          text not null check (tipo in ('jugador', 'liga')),
  reportado     uuid references perfiles(id) on delete cascade,
  liga_id       uuid references ligas(id) on delete cascade,
  reportador    uuid references perfiles(id) on delete set null,
  motivo        text not null check (motivo in ('foto', 'texto', 'acoso', 'suplantacion', 'engano', 'otra')),
  texto         text check (length(texto) <= 500),
  estado_liga   text not null default 'pendiente' check (estado_liga in ('pendiente', 'foto', 'expulsado', 'nada')),
  estado_equipo text not null default 'pendiente' check (estado_equipo in ('pendiente', 'foto', 'cuenta', 'escudo', 'oculta', 'nada')),
  resuelto_liga_por uuid references perfiles(id) on delete set null,
  avisado       boolean not null default false,
  creado_en     timestamptz not null default now(),
  check ((tipo = 'jugador') = (reportado is not null))
);
create index if not exists reportes_liga on reportes (liga_id, creado_en desc);
create index if not exists reportes_reportado on reportes (reportado);
create index if not exists reportes_reportador on reportes (reportador);
create index if not exists reportes_equipo on reportes (creado_en desc) where estado_equipo = 'pendiente';

alter table bloqueos_persona enable row level security;
alter table reportes enable row level security;
revoke all on bloqueos_persona, reportes from public, anon, authenticated;

-- ── Bloquear ────────────────────────────────────────────────────────────────
create or replace function _le_bloquea(p_quien uuid, p_a uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from bloqueos_persona where perfil_id = p_quien and bloqueado = p_a)
$$;

-- ¿He bloqueado yo a la persona de esta ficha de liga? (para las vistas)
create or replace function he_bloqueado(p_miembro uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from bloqueos_persona b join miembros m on m.perfil_id = b.bloqueado
                  where m.id = p_miembro and b.perfil_id = auth.uid())
$$;

create or replace function bloquear_persona(p_perfil uuid, p_liga uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or p_perfil is null or p_perfil = auth.uid() then raise exception 'No válido'; end if;
  if not es_miembro(p_liga) or not exists (select 1 from miembros where liga_id = p_liga and perfil_id = p_perfil) then
    raise exception 'Solo puedes bloquear a alguien de tus ligas';
  end if;
  insert into bloqueos_persona (perfil_id, bloqueado, liga_id) values (auth.uid(), p_perfil, p_liga) on conflict do nothing;
end $$;

create or replace function desbloquear_persona(p_perfil uuid) returns void
language sql security definer set search_path = public as $$
  delete from bloqueos_persona where perfil_id = auth.uid() and bloqueado = p_perfil
$$;

create or replace function mis_bloqueados() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', b.bloqueado, 'nombre', coalesce(p.apodo, p.nombre), 'liga', l.nombre)
                            order by coalesce(p.apodo, p.nombre)), '[]')
    from bloqueos_persona b join perfiles p on p.id = b.bloqueado left join ligas l on l.id = b.liga_id
   where b.perfil_id = auth.uid()
$$;

-- ── Reportar ────────────────────────────────────────────────────────────────
create or replace function _es_admin_de(p_perfil uuid, p_liga uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from miembros where liga_id = p_liga and perfil_id = p_perfil and rol = 'admin' and estado = 'activo')
$$;

create or replace function enviar_reporte(p_tipo text, p_liga uuid, p_perfil uuid, p_motivo text, p_texto text) returns void
language plpgsql security definer set search_path = public as $$
declare v_yo uuid := auth.uid(); v_texto text := nullif(left(trim(coalesce(p_texto, '')), 500), ''); v_nuevo boolean := false;
begin
  if v_yo is null then raise exception 'Hay que iniciar sesión'; end if;
  if p_tipo = 'jugador' then
    if p_perfil is null or p_perfil = v_yo then raise exception 'No válido'; end if;
    if not es_miembro(p_liga) then raise exception 'No estás en esa liga'; end if;
    if not (exists (select 1 from miembros where liga_id = p_liga and perfil_id = p_perfil)
            or exists (select 1 from solicitudes_plaza s join partidos p on p.id = s.partido_id
                        where p.liga_id = p_liga and s.perfil_id = p_perfil)) then
      raise exception 'Solo puedes reportar a alguien de tu liga o que haya pedido plaza';
    end if;
  elsif p_tipo = 'liga' then
    p_perfil := null;
    if not exists (select 1 from ligas where id = p_liga and (visibilidad = 'publica' or es_miembro(id))) then
      raise exception 'Liga no encontrada';
    end if;
  else
    raise exception 'No válido';
  end if;
  if (select count(*) from reportes where reportador = v_yo and creado_en > now() - interval '1 day') >= 20 then
    raise exception 'Has enviado muchos reportes hoy. Prueba mañana';
  end if;

  -- Si ya lo había reportado y sigue sin revisar, se actualiza
  update reportes set motivo = p_motivo, texto = v_texto, creado_en = now()
   where reportador = v_yo and tipo = p_tipo and liga_id = p_liga and reportado is not distinct from p_perfil
     and estado_liga = 'pendiente' and estado_equipo = 'pendiente';
  if not found then
    insert into reportes (tipo, reportado, liga_id, reportador, motivo, texto) values (p_tipo, p_perfil, p_liga, v_yo, p_motivo, v_texto);
    v_nuevo := true;
  end if;

  if p_tipo = 'jugador' then
    insert into reportes_perfil (reportado, reportador, liga_id, motivo) values (p_perfil, v_yo, p_liga, left(v_texto, 300))
    on conflict (reportado, reportador) do update set motivo = excluded.motivo, creado_en = now();
  end if;

  if v_nuevo then
    if p_tipo = 'jugador' and not _es_admin_de(p_perfil, p_liga) then
      perform notificar((select array_agg(perfil_id) from miembros where liga_id = p_liga and rol = 'admin' and estado = 'activo'
                          and perfil_id is distinct from v_yo), p_liga, 'reporte',
                        'Nuevo reporte en tu liga', 'Míralo y decide qué hacer', '/liga/reportes');
    end if;
    perform notificar((select array_agg(perfil_id) from masters where perfil_id <> v_yo), null, 'reporte',
                      'Reporte por revisar', case p_tipo when 'liga' then 'De una liga' else 'De un jugador' end, '/master');
  end if;
end $$;

-- Las versiones anteriores de la app siguen usando esta
create or replace function reportar_jugador(p_perfil uuid, p_liga uuid, p_motivo text) returns void
language sql security definer set search_path = public as $$
  select enviar_reporte('jugador', p_liga, p_perfil, 'otra', p_motivo)
$$;

create or replace function _avisar_reportadores(p_ids uuid[]) returns void
language plpgsql security definer set search_path = public as $$
declare v_quien uuid[];
begin
  with x as (update reportes set avisado = true where id = any(p_ids) and not avisado returning reportador)
  select array_agg(reportador) into v_quien from x;
  perform notificar(v_quien, null, 'reporte', 'Hemos revisado tu reporte', 'Gracias por avisar', null);
end $$;

create or replace function _quitar_foto(p_perfil uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update perfiles set avatar_url = null where id = p_perfil and avatar_url is not null;
  if found then
    perform notificar(array[p_perfil], null, 'reporte', 'Hemos quitado tu foto', 'No cumplía las normas. Puedes poner otra en tu perfil', '/liga?tab=perfil');
  end if;
end $$;

-- Administrador: reportes pendientes de su liga, uno por persona y sin decir quién los envía
create or replace function reportes_liga(p_liga uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform exigir_admin(p_liga);
  return coalesce((select jsonb_agg(x order by x ->> 'fecha' desc) from (
    select jsonb_build_object('perfil', r.reportado, 'nombre', coalesce(p.apodo, p.nombre), 'foto', p.avatar_url,
             'miembro', (select m.id from miembros m where m.liga_id = p_liga and m.perfil_id = r.reportado and m.estado = 'activo'),
             'fecha', max(r.creado_en), 'n', count(*),
             'motivos', array_agg(distinct r.motivo),
             'textos', coalesce(jsonb_agg(r.texto order by r.creado_en) filter (where r.texto is not null), '[]')) x
      from reportes r join perfiles p on p.id = r.reportado
     where r.liga_id = p_liga and r.tipo = 'jugador' and r.estado_liga = 'pendiente' and r.estado_equipo = 'pendiente'
       and not _es_admin_de(r.reportado, p_liga)
     group by r.reportado, p.apodo, p.nombre, p.avatar_url) t), '[]');
end $$;

create or replace function resolver_reportes(p_liga uuid, p_perfil uuid, p_accion text) returns void
language plpgsql security definer set search_path = public as $$
declare v_ids uuid[]; v_m uuid;
begin
  perform exigir_admin(p_liga);
  if p_accion not in ('foto', 'expulsado', 'nada') then raise exception 'No válido'; end if;
  select array_agg(id) into v_ids from reportes
   where liga_id = p_liga and reportado = p_perfil and tipo = 'jugador' and estado_liga = 'pendiente' and estado_equipo = 'pendiente';
  if v_ids is null or _es_admin_de(p_perfil, p_liga) then raise exception 'Ese reporte ya está revisado'; end if;
  if p_accion = 'foto' then
    perform _quitar_foto(p_perfil);
  elsif p_accion = 'expulsado' then
    select id into v_m from miembros where liga_id = p_liga and perfil_id = p_perfil and estado = 'activo';
    if v_m is not null then perform expulsar(v_m); end if;
  end if;
  update reportes set estado_liga = p_accion, resuelto_liga_por = auth.uid() where id = any(v_ids);
  perform _avisar_reportadores(v_ids);
end $$;

-- ── Equipo (cuenta máster) ──────────────────────────────────────────────────
create or replace function master_reportes() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform exigir_master();
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'tipo', r.tipo, 'motivo', r.motivo, 'texto', r.texto, 'fecha', r.creado_en,
             'estado_liga', r.estado_liga, 'perfil', r.reportado, 'nombre', p.nombre, 'apodo', p.apodo, 'foto', p.avatar_url,
             'liga_id', r.liga_id, 'liga', l.nombre, 'escudo', l.logo_url, 'descripcion', l.descripcion, 'normas', l.normas,
             'reportador', q.nombre, 'es_admin', _es_admin_de(r.reportado, r.liga_id),
             'total', (select count(distinct x.reportador) from reportes x where x.tipo = r.tipo
                         and case r.tipo when 'liga' then x.liga_id = r.liga_id else x.reportado = r.reportado end))
             order by r.creado_en desc)
      from reportes r left join perfiles p on p.id = r.reportado left join ligas l on l.id = r.liga_id
      left join perfiles q on q.id = r.reportador
     where r.estado_equipo = 'pendiente'), '[]');
end $$;

create or replace function master_resolver_reporte(p_id uuid, p_accion text) returns void
language plpgsql security definer set search_path = public as $$
declare r reportes; v_ids uuid[];
begin
  perform exigir_master();
  select * into r from reportes where id = p_id;
  if not found then raise exception 'Reporte no encontrado'; end if;
  if not (p_accion = 'nada' or (r.tipo = 'jugador' and p_accion in ('foto', 'cuenta')) or (r.tipo = 'liga' and p_accion in ('escudo', 'oculta'))) then
    raise exception 'No válido';
  end if;
  if p_accion = 'cuenta' and exists (select 1 from masters where perfil_id = r.reportado) then
    raise exception 'No se puede cerrar una cuenta máster';
  end if;
  case p_accion
    when 'foto' then perform _quitar_foto(r.reportado);
    when 'cuenta' then
      update auth.users set banned_until = '2999-01-01' where id = r.reportado;
      delete from auth.sessions where user_id = r.reportado;
    when 'escudo' then update ligas set logo_url = null where id = r.liga_id;
    when 'oculta' then update ligas set visibilidad = 'privada' where id = r.liga_id;
    else null;
  end case;
  -- Todos los pendientes de la misma persona (o de la misma liga) quedan resueltos
  with x as (update reportes set estado_equipo = p_accion
              where estado_equipo = 'pendiente' and tipo = r.tipo
                and case r.tipo when 'liga' then liga_id = r.liga_id else reportado = r.reportado end returning id)
  select array_agg(id) into v_ids from x;
  if p_accion = 'nada' and r.tipo = 'jugador' then
    delete from reportes_perfil where reportado = r.reportado;  -- vuelve a salir en «Buscar»
  end if;
  perform auditar_master('reporte_' || p_accion, r.liga_id, jsonb_build_object('reporte', p_id, 'perfil', r.reportado));
  perform _avisar_reportadores(v_ids);
end $$;

-- ── Bloqueados: sin sus ofertas, sus cesiones ni avisos con su nombre ───────
do $mig$
declare d text; n text;
begin
  d := rtrim(trim(pg_get_viewdef('v_mis_ofertas'::regclass)), ';');
  n := regexp_replace(d, '\sWHERE\s+(.*)$', E'\n WHERE (\\1) AND NOT (mi_miembro(o.liga_id) = o.vendedor_id AND he_bloqueado(o.comprador_id))');
  if n = d then raise exception 'No encaja: v_mis_ofertas'; end if;
  execute 'create or replace view v_mis_ofertas as ' || n;
  d := rtrim(trim(pg_get_viewdef('v_cesiones_disponibles'::regclass)), ';');
  n := regexp_replace(d, '\sWHERE\s+(.*)$', E'\n WHERE (\\1) AND NOT he_bloqueado(c.propietario_id)');
  if n = d then raise exception 'No encaja: v_cesiones_disponibles'; end if;
  execute 'create or replace view v_cesiones_disponibles as ' || n;

  d := pg_get_functiondef('notif_oferta()'::regprocedure);
  n := replace(d, 'if tg_op = ''INSERT'' and new.estado = ''pendiente'' then',
    'if tg_op = ''INSERT'' and new.estado = ''pendiente'' then
    -- 0124: quien ha bloqueado al comprador no recibe su oferta
    if _le_bloquea((select perfil_id from miembros where id = new.vendedor_id), (select perfil_id from miembros where id = new.comprador_id)) then
      return null;
    end if;');
  if n = d then raise exception 'No encaja: notif_oferta'; end if;
  execute n;

  d := pg_get_functiondef('notif_transaccion()'::regprocedure);
  n := replace(d, 'coalesce(nombre_miembro(v_quien), ''Otro mánager'')',
    'coalesce(case when not _le_bloquea((select perfil_id from miembros where id = new.manager_id), (select perfil_id from miembros where id = v_quien))
                                    then nombre_miembro(v_quien) end, ''Otro mánager'')');
  if n = d then raise exception 'No encaja: notif_transaccion'; end if;
  execute n;

  d := pg_get_functiondef('exportar_mis_datos()'::regprocedure);
  n := replace(d, '''notificaciones_recibidas''',
    '''personas_bloqueadas'', (select coalesce(jsonb_agg(jsonb_build_object(''nombre'', p.nombre, ''fecha'', b.creado_en)), ''[]'')
                               from bloqueos_persona b join perfiles p on p.id = b.bloqueado where b.perfil_id = v_uid),
    ''reportes_enviados'', (select coalesce(jsonb_agg(jsonb_build_object(''tipo'', r.tipo, ''motivo'', r.motivo, ''texto'', r.texto, ''fecha'', r.creado_en)), ''[]'')
                             from reportes r where r.reportador = v_uid),
    ''notificaciones_recibidas''');
  if n = d then raise exception 'No encaja: exportar_mis_datos'; end if;
  execute n;
end $mig$;

-- ── Avisos en los demás idiomas ─────────────────────────────────────────────
insert into avisos_traducciones (idioma, orden, patron, plantilla)
select i, -1300 - k, '^' || replace(es, '.', '\.') || '$', t from (values
  (1, 'Nuevo reporte en tu liga', array['Nova denúncia a la teva lliga', 'Nova denuncia na túa liga', 'Salaketa berria zure ligan', 'New report in your league', 'Neue Meldung in deiner Liga', 'Nuova segnalazione nella tua lega', 'Nieuwe melding in je competitie', 'Nouveau signalement dans ta ligue']),
  (2, 'Míralo y decide qué hacer', array['Mira-ho i decideix què fer', 'Mírao e decide que facer', 'Begiratu eta erabaki zer egin', 'Take a look and decide what to do', 'Sieh sie dir an und entscheide', 'Dai un''occhiata e decidi cosa fare', 'Bekijk hem en beslis wat je doet', 'Regarde et décide quoi faire']),
  (3, 'Hemos revisado tu reporte', array['Hem revisat la teva denúncia', 'Revisamos a túa denuncia', 'Zure salaketa berrikusi dugu', 'We''ve reviewed your report', 'Wir haben deine Meldung geprüft', 'Abbiamo controllato la tua segnalazione', 'We hebben je melding bekeken', 'Nous avons examiné ton signalement']),
  (4, 'Gracias por avisar', array['Gràcies per avisar', 'Grazas por avisar', 'Eskerrik asko abisatzeagatik', 'Thanks for letting us know', 'Danke für den Hinweis', 'Grazie per averci avvisato', 'Bedankt voor je melding', 'Merci de nous avoir prévenus']),
  (5, 'Hemos quitado tu foto', array['Hem tret la teva foto', 'Quitamos a túa foto', 'Zure argazkia kendu dugu', 'We''ve removed your photo', 'Wir haben dein Foto entfernt', 'Abbiamo tolto la tua foto', 'We hebben je foto verwijderd', 'Nous avons retiré ta photo']),
  (6, 'No cumplía las normas. Puedes poner otra en tu perfil', array['No complia les normes. Pots posar-ne una altra al teu perfil', 'Non cumpría as normas. Podes poñer outra no teu perfil', 'Ez zituen arauak betetzen. Beste bat jar dezakezu zure profilean', 'It didn''t follow the rules. You can add another in your profile', 'Es verstieß gegen die Regeln. Du kannst in deinem Profil ein anderes einstellen', 'Non rispettava le regole. Puoi metterne un''altra nel tuo profilo', 'Hij voldeed niet aan de regels. Je kunt een andere in je profiel zetten', 'Elle ne respectait pas les règles. Tu peux en mettre une autre dans ton profil'])
) v(k, es, ts) cross join lateral unnest(array['ca', 'gl', 'eu', 'en', 'de', 'it', 'nl', 'fr'], ts) as x(i, t);

do $$
declare f text;
begin
  foreach f in array array['bloquear_persona(uuid,uuid)', 'desbloquear_persona(uuid)', 'mis_bloqueados()', 'he_bloqueado(uuid)',
    'enviar_reporte(text,uuid,uuid,text,text)', 'reportar_jugador(uuid,uuid,text)', 'reportes_liga(uuid)',
    'resolver_reportes(uuid,uuid,text)', 'master_reportes()', 'master_resolver_reporte(uuid,text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['_le_bloquea(uuid,uuid)', '_es_admin_de(uuid,uuid)', '_avisar_reportadores(uuid[])', '_quitar_foto(uuid)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
