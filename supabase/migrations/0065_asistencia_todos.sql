-- 0065 · La asistencia recoge a todos: con app, jugadores de liga sin app (pre-creados) y antiguos que jugaron.
create or replace function historial_asistencia(p_liga uuid, p_partidos int default 12) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not es_miembro(p_liga) then raise exception 'No perteneces a esta liga'; end if;
  return (
    with todos as (
      select id, fecha_hora from partidos
       where liga_id = p_liga and estado in ('jugado', 'post_partido', 'en_revision', 'cerrado')),
    pa as (select * from todos order by fecha_hora desc limit greatest(1, least(coalesce(p_partidos, 12), 1000))),
    -- Todos: con la app, jugadores de liga (pre-creados, sin app) y antiguos que llegaron a jugar
    mi as (select m.id, m.unido_en, m.estado, m.perfil_id is not null real from miembros m
            where m.liga_id = p_liga
              and (m.estado in ('activo', 'pendiente_registro')
                   or exists (select 1 from convocatorias c join todos t on t.id = c.partido_id
                               where c.miembro_id = m.id and c.estado = 'confirmado'))),
    celdas as (
      select mi.id miembro_id, t.id partido_id, t.fecha_hora, t.id in (select id from pa) en_periodo,
             case when c.estado = 'confirmado' then 'J'
                  when esta_de_baja(mi.id, t.fecha_hora) then 'B'
                  when t.fecha_hora < mi.unido_en - interval '1 day' then null
                  when c.estado = 'baja' then 'D'
                  else 'N' end as e
        from mi cross join todos t
        left join convocatorias c on c.partido_id = t.id and c.miembro_id = mi.id),
    agg as (
      select miembro_id,
             jsonb_agg(e order by fecha_hora desc) filter (where en_periodo) estados,
             count(*) filter (where en_periodo and e = 'J') j,
             count(*) filter (where en_periodo and e in ('J', 'D', 'N')) cuentan,
             count(*) filter (where e = 'J') tj,
             count(*) filter (where e in ('J', 'D', 'N')) tcuentan,
             max(fecha_hora) filter (where e = 'J') ultimo
        from celdas group by miembro_id),
    racha as (   -- partidos seguidos jugando, del más reciente hacia atrás (las bajas no cortan la racha)
      select miembro_id, count(*) n from (
        select miembro_id, e, sum(case when e in ('D', 'N') then 1 else 0 end)
                 over (partition by miembro_id order by fecha_hora desc) cortes
          from celdas where e is not null) z
       where cortes = 0 and e = 'J' group by miembro_id)
    select jsonb_build_object(
      'total_partidos', (select count(*) from todos),
      'partidos', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'fecha', fecha_hora) order by fecha_hora desc) from pa), '[]'),
      'miembros', coalesce((select jsonb_agg(jsonb_build_object(
          'miembro_id', a.miembro_id,
          'real', (select real from mi where mi.id = a.miembro_id),
          'estado', (select estado from mi where mi.id = a.miembro_id),
          'estados', coalesce(a.estados, '[]'),
          'jugados', a.j,
          'pct', case when a.cuentan > 0 then round(100.0 * a.j / a.cuentan) end,
          'total_jugados', a.tj,
          'total_pct', case when a.tcuentan > 0 then round(100.0 * a.tj / a.tcuentan) end,
          'importados', coalesce((select sum(h.partidos) from historial_importado h where h.miembro_id = a.miembro_id), 0),
          'ultimo', a.ultimo,
          'racha', coalesce(r.n, 0),
          'baja', (select jsonb_build_object('id', x.id, 'desde', x.desde, 'hasta', x.hasta, 'motivo', x.motivo, 'nota', x.nota)
                     from ausencias x where x.miembro_id = a.miembro_id
                      and coalesce(x.hasta, 'infinity'::date) >= (now() at time zone 'Europe/Madrid')::date
                    order by x.desde limit 1))
          order by a.tj desc, a.j desc)
        from agg a left join racha r on r.miembro_id = a.miembro_id), '[]'))
  );
end $$;

