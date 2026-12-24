-- 0107 · Estadísticas › «Todas tus ligas»: mis números sumados de todas mis ligas y una fila por liga.
-- Cuenta lo jugado en la app (puntos_fantasy + acta) y lo importado de antes (historial_importado).
create or replace function mis_estadisticas_todas() returns jsonb
language sql stable security definer set search_path = public as $$
  with mios as (
    select m.id, m.liga_id, l.nombre, l.deporte from miembros m join ligas l on l.id = m.liga_id
     where m.perfil_id = auth.uid() and m.estado = 'activo'
  ), app as (
    select pf.miembro_id, count(*) pj, sum(coalesce(aj.goles, 0)) g, sum(coalesce(aj.asistencias, 0)) a,
           sum(pf.victorias) v, sum(pf.empates) e, sum(pf.derrotas) d, count(*) filter (where pf.es_mvp) mvp
      from puntos_fantasy pf
      left join acta_jugador aj on aj.partido_id = pf.partido_id and aj.miembro_id = pf.miembro_id
     where pf.miembro_id in (select id from mios)
     group by pf.miembro_id
  ), imp as (
    select h.miembro_id, sum(h.partidos) pj, sum(h.goles) g, sum(h.asistencias) a, sum(h.victorias) v,
           sum(h.empates) e, sum(h.derrotas) d, sum(h.mvps) mvp
      from historial_importado h where h.miembro_id in (select id from mios) group by h.miembro_id
  ), filas as (
    select mi.liga_id, mi.nombre, mi.deporte,
           coalesce(app.pj, 0) + coalesce(imp.pj, 0) pj, coalesce(app.g, 0) + coalesce(imp.g, 0) g,
           coalesce(app.a, 0) + coalesce(imp.a, 0) a, coalesce(app.v, 0) + coalesce(imp.v, 0) v,
           coalesce(app.e, 0) + coalesce(imp.e, 0) e, coalesce(app.d, 0) + coalesce(imp.d, 0) d,
           coalesce(app.mvp, 0) + coalesce(imp.mvp, 0) mvp
      from mios mi left join app on app.miembro_id = mi.id left join imp on imp.miembro_id = mi.id
  )
  select jsonb_build_object(
    'totales', (select jsonb_build_object('pj', coalesce(sum(pj), 0), 'g', coalesce(sum(g), 0), 'a', coalesce(sum(a), 0),
                                          'v', coalesce(sum(v), 0), 'e', coalesce(sum(e), 0), 'd', coalesce(sum(d), 0),
                                          'mvp', coalesce(sum(mvp), 0)) from filas),
    'fiabilidad', _fiabilidad(auth.uid()),
    'ligas', coalesce((select jsonb_agg(jsonb_build_object('liga_id', liga_id, 'nombre', nombre, 'deporte', deporte,
                                                           'pj', pj, 'g', g, 'a', a, 'v', v, 'e', e, 'd', d, 'mvp', mvp)
                                        order by pj desc, nombre) from filas), '[]'))
$$;
revoke execute on function mis_estadisticas_todas() from public, anon;
grant execute on function mis_estadisticas_todas() to authenticated;
