-- 0098 · La convocatoria se abre a una hora al azar en las 3 horas siguientes al partido anterior.
--  · ligas.apertura_aleatoria (por defecto sí): la ventana empieza al acabar el partido anterior y dura 3 horas.
--    Dentro de ella, cada partido se abre en un minuto al azar (fijo para ese partido, calculado con una sal secreta),
--    así los reservas no esperan a una hora fija. Sin aleatoria, como antes (horas_apertura_convocatoria).
--  · La app no recibe la hora exacta: mientras no se abre, ve el FINAL de la ventana (mi_agenda, resumen_compartir)
--    y pregunta «¿ya está abierta?» con convocatoria_abierta(). El aviso «Ya puedes apuntarte» sale a la hora real.

alter table ligas add column if not exists apertura_aleatoria boolean not null default true;

create table if not exists _secretos (clave text primary key, valor text not null);
alter table _secretos enable row level security;
revoke all on _secretos from public, anon, authenticated;
insert into _secretos (clave, valor) values ('sal_apertura', md5(random()::text || clock_timestamp()::text))
on conflict (clave) do nothing;

-- Minutos (0–179) que se retrasa la apertura de este partido dentro de su ventana
create or replace function _desfase_apertura(p_partido uuid) returns int
language sql stable security definer set search_path = public as $$
  select (abs(hashtext(p_partido::text || coalesce((select valor from _secretos where clave = 'sal_apertura'), ''))) % 180)::int
$$;

create or replace function _base_convocatoria(p_partido uuid) returns timestamptz
language sql stable security definer set search_path = public as $$
  select (select max(a.fecha_hora) from partidos a
           where a.liga_id = p.liga_id and a.fecha_hora < p.fecha_hora and a.estado <> 'cancelado')
         + make_interval(mins => l.duracion_partido_min)
         + case when l.apertura_aleatoria then make_interval(mins => _desfase_apertura(p.id))
                else make_interval(hours => l.horas_apertura_convocatoria) end
    from partidos p join ligas l on l.id = p.liga_id where p.id = p_partido
$$;

-- Lo que ve la app de una apertura: null si ya está abierta; con aleatoria, el final de la ventana (no la hora exacta)
create or replace function _abre_visible(p_partido uuid, p_abre timestamptz) returns timestamptz
language sql stable security definer set search_path = public as $$
  select case when p_abre is null or p_abre <= now() then null
              when l.apertura_aleatoria then p_abre + make_interval(mins => 180 - _desfase_apertura(p_partido))
              else p_abre end
    from partidos p join ligas l on l.id = p.liga_id where p.id = p_partido
$$;

-- ¿Puedo apuntarme ya a este partido? (sin revelar cuándo)
create or replace function convocatoria_abierta(p_partido uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(convocatoria_abre_para(p.id, mi_miembro(p.liga_id)) <= now(), true)
    from partidos p where p.id = p_partido
$$;

-- convocatoria_abre_para devolvía la hora exacta a cualquiera: ahora solo la usa el servidor
revoke execute on function convocatoria_abre_para(uuid, uuid) from authenticated;
revoke execute on function _desfase_apertura(uuid), _abre_visible(uuid, timestamptz) from public, anon, authenticated;
grant execute on function convocatoria_abierta(uuid) to authenticated;

create or replace function mi_agenda(p_dias int default 30)
returns table (partido_id uuid, liga_id uuid, liga text, fecha timestamptz, hora_confirmada boolean, campo text,
               plazas int, ocupadas int, estado_partido text, miembro_id uuid, rango text, mi_estado text,
               puesto int, abre_en timestamptz, soy_admin boolean)
language sql stable security definer set search_path = public as $$
  select p.id, l.id, l.nombre, p.fecha_hora, p.hora_confirmada, l.campo_nombre,
         p.plazas::int, plazas_ocupadas(p.id), p.estado::text, m.id, m.rango::text, c.estado::text,
         case when c.estado = 'espera' then
           (select count(*)::int + 1 from convocatorias c2 join miembros m2 on m2.id = c2.miembro_id
             where c2.partido_id = p.id and c2.estado = 'espera'
               and case when l.modo_convocatoria in ('libre', 'minimo') then c2.inscrito_en < c.inscrito_en
                        else ((m2.rango = 'fijo')::int > (m.rango = 'fijo')::int
                              or ((m2.rango = 'fijo') = (m.rango = 'fijo') and c2.inscrito_en < c.inscrito_en)) end) end,
         _abre_visible(p.id, convocatoria_abre_para(p.id, m.id)),
         m.rol = 'admin'
    from miembros m
    join ligas l on l.id = m.liga_id
    join partidos p on p.liga_id = m.liga_id
    left join convocatorias c on c.partido_id = p.id and c.miembro_id = m.id
   where m.perfil_id = (select auth.uid()) and m.estado = 'activo'
     and p.estado in ('abierto', 'completo', 'equipos_hechos')
     and p.fecha_hora > now() - interval '3 hours'
     and p.fecha_hora < now() + make_interval(days => least(greatest(coalesce(p_dias, 30), 1), 120))
   order by p.fecha_hora
$$;

create or replace function resumen_compartir(p_partido uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p partidos; l ligas;
begin
  select * into p from partidos where id = p_partido;
  if not found or not es_miembro(p.liga_id) then raise exception 'Partido no encontrado'; end if;
  select * into l from ligas where id = p.liga_id;
  return jsonb_build_object(
    'liga', l.nombre,
    'fecha', p.fecha_hora,
    'estado', p.estado,
    'campo', l.campo_nombre,
    'plazas', p.plazas,
    'abre_en', _abre_visible(p.id, convocatoria_abre_en(p.id)),
    'apertura_aleatoria', l.apertura_aleatoria,
    'confirmados', coalesce((select jsonb_agg(nombre_miembro(miembro_id) order by inscrito_en)
                               from convocatorias where partido_id = p.id and estado = 'confirmado'), '[]'),
    'espera', coalesce((select jsonb_agg(nombre_miembro(miembro_id) order by inscrito_en)
                          from convocatorias where partido_id = p.id and estado = 'espera'), '[]'),
    'equipos', coalesce((select jsonb_object_agg(equipo, nombres) from (
                  select equipo, jsonb_agg(nombre_miembro(miembro_id) order by nombre_miembro(miembro_id)) nombres
                    from convocatorias where partido_id = p.id and estado = 'confirmado' and equipo is not null
                   group by equipo) e), '{}'),
    'encuentros', coalesce((select jsonb_agg(jsonb_build_object('n', n, 'local', equipo_local, 'visitante', equipo_visitante,
                                                                'goles_local', goles_local, 'goles_visitante', goles_visitante) order by n)
                              from encuentros where partido_id = p.id), '[]'),
    'goleadores', coalesce((select jsonb_agg(jsonb_build_object('nombre', nombre_miembro(miembro_id), 'goles', goles)
                                             order by goles desc, nombre_miembro(miembro_id))
                              from acta_jugador where partido_id = p.id and goles > 0), '[]'),
    'mvp', (select jsonb_agg(nombre_miembro(miembro_id)) from puntos_fantasy where partido_id = p.id and es_mvp),
    'mejor_nota', (select jsonb_build_object('nombre', nombre_miembro(miembro_id), 'nota', round(nota_media, 1))
                     from puntos_fantasy where partido_id = p.id and nota_media is not null
                    order by nota_media desc limit 1),
    'farolillo', case when l.avisos_humor then
                   (select jsonb_build_object('nombre', nombre_miembro(miembro_id), 'nota', round(nota_media, 1))
                      from puntos_fantasy where partido_id = p.id and nota_media is not null and num_votantes >= 2
                     order by nota_media, total limit 1) end,
    'fantasy_top', case when l.fantasy_activo then
                     (select jsonb_build_object('nombre', nombre_miembro(manager_id), 'puntos', round(puntos, 1))
                        from puntos_manager where partido_id = p.id order by puntos desc limit 1) end);
end $$;

