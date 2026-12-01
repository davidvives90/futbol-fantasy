-- 0075: el admin puede mandar un aviso con su propio texto (a los convocados de un partido o a toda la liga),
-- y las subastas que lanza un mánager respetan el tipo de la liga (en una liga «ciega» no se ve quién va ganando).

create table if not exists avisos_admin (
  id        bigint generated always as identity primary key,
  liga_id   uuid not null references ligas on delete cascade,
  autor_id  uuid references miembros on delete set null,
  destino   text not null,
  texto     text not null,
  enviados  int not null default 0,
  creado_en timestamptz not null default now()
);
alter table avisos_admin enable row level security;
create index if not exists avisos_admin_liga on avisos_admin (liga_id, creado_en desc);

-- p_destino: 'liga' (todos los activos) | 'convocados' (los que van, dudan o no han contestado del partido)
--            | 'sin_responder' (los que no han contestado al partido)
create or replace function aviso_admin(p_liga uuid, p_texto text, p_destino text default 'liga',
                                       p_partido uuid default null) returns int
language plpgsql security definer set search_path = public as $$
declare v_txt text := trim(coalesce(p_texto, '')); v_perfiles uuid[]; n int; l ligas;
begin
  perform exigir_admin(p_liga);
  if char_length(v_txt) < 2 then raise exception 'Escribe el aviso'; end if;
  if char_length(v_txt) > 300 then raise exception 'El aviso es demasiado largo (300 caracteres como mucho)'; end if;
  if p_destino not in ('liga', 'convocados', 'sin_responder') then raise exception 'Destino no válido'; end if;
  if p_destino <> 'liga' and (p_partido is null or not exists (select 1 from partidos where id = p_partido and liga_id = p_liga)) then
    raise exception 'Partido no encontrado';
  end if;
  if (select count(*) from avisos_admin where liga_id = p_liga and creado_en > now() - interval '1 hour') >= 5 then
    raise exception 'Ya se han mandado 5 avisos en la última hora: espera un poco';
  end if;
  select * into l from ligas where id = p_liga;
  select coalesce(array_agg(distinct m.perfil_id), '{}') into v_perfiles
    from miembros m
   where m.liga_id = p_liga and m.estado = 'activo' and m.perfil_id is not null and m.perfil_id <> auth.uid()
     and (p_destino = 'liga'
          or (p_destino = 'convocados' and exists (select 1 from convocatorias c where c.partido_id = p_partido
                and c.miembro_id = m.id and c.estado in ('confirmado', 'duda', 'pendiente')))
          or (p_destino = 'sin_responder' and not exists (select 1 from convocatorias c where c.partido_id = p_partido
                and c.miembro_id = m.id and c.estado in ('confirmado', 'baja', 'espera'))));
  n := 0;
  if cardinality(v_perfiles) > 0 then
    -- Con la ff.sin_humor: el texto del admin llega tal cual
    perform set_config('ff.sin_humor', '1', true);
    n := notificar(v_perfiles, p_liga, 'aviso_admin', '📣 ' || l.nombre, v_txt,
                   case when p_partido is null then '/partidos' else '/partidos/' || p_partido end);
    perform set_config('ff.sin_humor', '', true);
  end if;
  insert into avisos_admin (liga_id, autor_id, destino, texto, enviados) values (p_liga, mi_miembro(p_liga), p_destino, v_txt, n);
  return n;
end $$;
revoke execute on function aviso_admin(uuid, text, text, uuid) from public, anon;
grant execute on function aviso_admin(uuid, text, text, uuid) to authenticated;

-- Los avisos del admin llegan siempre al momento (no van al resumen diario ni se silencian por categoría)
create or replace function antes_aviso_prefs() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_pref text;
begin
  if new.tipo in ('resumen_diario', 'prueba', 'aviso_admin') then return new; end if;
  select avisos_prefs ->> categoria_aviso(new.tipo) into v_pref from perfiles where id = new.perfil_id;
  if v_pref = 'resumen' then new.push_estado := 'resumen';
  elsif v_pref = 'no' then new.push_estado := 'silenciada';
  end if;
  return new;
end $$;

-- Subasta de un mánager: con el tipo de subasta de la liga (antes siempre «abierta»)
create or replace function poner_en_subasta(p_ficha uuid, p_precio numeric, p_horas int default 24) returns uuid
language plpgsql security definer set search_path = public as $$
declare f fichas; v_m uuid; v_id uuid; v_precio numeric; v_tipo text;
begin
  select * into f from fichas where id = p_ficha for update;
  if not found then raise exception 'Jugador no encontrado'; end if;
  v_m := mi_miembro(f.liga_id);
  if v_m is null or f.propietario_id is distinct from v_m then raise exception 'Ese jugador no es tuyo'; end if;
  if not mercado_abierto(f.liga_id) then raise exception 'El mercado está cerrado hasta que se calculen los puntos del partido'; end if;
  if exists (select 1 from cesiones c where c.ficha_id = p_ficha and c.estado in ('ofrecida', 'aceptada')) then
    raise exception 'Está cedido u ofrecido en cesión: retira la cesión antes';
  end if;
  if exists (select 1 from subastas s where s.ficha_id = p_ficha and s.estado = 'abierta') then
    raise exception 'Ya está en subasta';
  end if;
  v_precio := round(p_precio, 2);
  if v_precio is null or v_precio <= 0 then raise exception 'Pon un precio de salida mayor que 0'; end if;
  if p_horas not in (12, 24, 48) then raise exception 'La subasta dura 12, 24 o 48 horas'; end if;
  select coalesce(subasta_tipo, 'abierta') into v_tipo from ligas where id = f.liga_id;
  insert into subastas (liga_id, ficha_id, jugador_id, tipo, precio_salida, cierra_en, vendedor_id)
  values (f.liga_id, p_ficha, f.jugador_id, v_tipo, v_precio, now() + make_interval(hours => p_horas), v_m)
  returning id into v_id;
  if coalesce(current_setting('ff.sin_avisos', true), '') <> '1' then
    perform notificar((select coalesce(array_agg(m.perfil_id), '{}') from fantasy_managers fm
                         join miembros m on m.id = fm.miembro_id
                        where fm.liga_id = f.liga_id and m.perfil_id is not null and fm.miembro_id <> v_m),
                      f.liga_id, 'subasta', '🔨 Nueva subasta',
                      nombre_miembro(v_m) || ' subasta a ' || nombre_miembro(f.jugador_id) || ' desde ' || v_precio || ' M',
                      '/fantasy');
  end if;
  return v_id;
end $$;

-- Las que ya están abiertas en ligas «ciegas» pasan a ciegas (desde ahora nadie ve la mejor puja ni quién gana)
update subastas s set tipo = 'ciega'
  from ligas l
 where l.id = s.liga_id and l.subasta_tipo = 'ciega' and s.tipo = 'abierta' and s.estado = 'abierta';
