-- 0099 · Estadísticas sin clasificación: todo lo jugado en la liga, partido a partido, para que la app
-- calcule los últimos 5/10/15/25 partidos o todo (goles, asistencias, minutos por gol, % de victorias,
-- asistencia, media Fantasy) y dibuje las gráficas de cada jugador. Incluye el historial importado (solo en «Todo»).
create or replace function estadisticas_partidos(p_liga uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare l ligas;
begin
  select * into l from ligas where id = p_liga;
  if not found or not es_miembro(p_liga) then raise exception 'Liga no encontrada'; end if;
  return jsonb_build_object(
    'duracion', l.duracion_partido_min,
    -- partidos ya calculados, del más reciente al más antiguo
    'partidos', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'fecha', p.fecha_hora) order by p.fecha_hora desc)
                            from partidos p
                           where p.liga_id = p_liga and exists (select 1 from puntos_fantasy pf where pf.partido_id = p.id)), '[]'),
    'filas', coalesce((select jsonb_agg(jsonb_build_object(
                         'p', pf.partido_id, 'm', pf.miembro_id,
                         'g', coalesce(aj.goles, 0), 'a', coalesce(aj.asistencias, 0),
                         'v', pf.victorias, 'e', pf.empates, 'd', pf.derrotas,
                         'pts', pf.total, 'mvp', pf.es_mvp, 'nota', pf.nota_media))
                         from puntos_fantasy pf
                         join partidos p on p.id = pf.partido_id and p.liga_id = p_liga
                         left join acta_jugador aj on aj.partido_id = pf.partido_id and aj.miembro_id = pf.miembro_id), '[]'),
    'importado', coalesce((select jsonb_agg(jsonb_build_object(
                             'm', h.miembro_id, 'n', h.partidos, 'g', h.goles, 'a', h.asistencias,
                             'v', h.victorias, 'e', h.empates, 'd', h.derrotas, 'mvp', h.mvps))
                             from historial_importado h where h.liga_id = p_liga and h.partidos > 0), '[]'));
end $$;

revoke execute on function estadisticas_partidos(uuid) from public, anon;
grant execute on function estadisticas_partidos(uuid) to authenticated;
