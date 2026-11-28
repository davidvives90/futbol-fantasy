-- 0064 · Asistencia completa y resumen de la porra más claro
--  · historial_asistencia: cuenta todos los partidos ya jugados (aunque su fecha sea futura: un partido cerrado antes
--    de tiempo), periodo elegible (hasta toda la historia) y totales de cada uno: jugados, %, último partido y racha.
--  · ranking_porra: además del balance, lo cobrado y lo jugado (boletos + bote).

create or replace function historial_asistencia(p_liga uuid, p_partidos int default 12) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not es_miembro(p_liga) then raise exception 'No perteneces a esta liga'; end if;
  return (
    with todos as (
      select id, fecha_hora from partidos
       where liga_id = p_liga and estado in ('jugado', 'post_partido', 'en_revision', 'cerrado')),
    pa as (select * from todos order by fecha_hora desc limit greatest(1, least(coalesce(p_partidos, 12), 1000))),
    mi as (select id, unido_en from miembros where liga_id = p_liga and estado = 'activo'),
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

create or replace function ranking_porra(p_liga uuid, p_desde timestamptz default null) returns jsonb
language sql stable security definer set search_path = public as $$
  with b as (
    select a.miembro_id, count(*) boletos, count(*) filter (where a.estado = 'ganada') aciertos,
           sum(a.retorno - a.importe) beneficio, sum(a.importe) apostado, sum(a.retorno) cobrado
      from apuestas a join partidos p on p.id = a.partido_id
     where a.liga_id = p_liga and a.estado in ('ganada', 'perdida', 'parcial')
       and (p_desde is null or p.fecha_hora >= p_desde)
     group by a.miembro_id),
  q as (
    select qq.miembro_id, count(*) quinielas, count(*) filter (where qq.acierto = 'pleno') plenos,
           count(*) filter (where qq.acierto in ('pleno', 'signo')) signos, sum(qq.premio - qq.importe) neto_bote,
           sum(qq.premio) premios_bote, sum(qq.importe) jugado_bote
      from quinielas qq join partidos p on p.id = qq.partido_id
     where qq.liga_id = p_liga and qq.acierto in ('pleno', 'signo', 'nada')
       and (p_desde is null or p.fecha_hora >= p_desde)
     group by qq.miembro_id)
  select case when not es_miembro(p_liga) then '[]'::jsonb else coalesce(jsonb_agg(x order by x.beneficio_total desc, x.aciertos desc), '[]') end
    from (select coalesce(b.miembro_id, q.miembro_id) miembro_id, nombre_miembro(coalesce(b.miembro_id, q.miembro_id)) nombre,
                 coalesce(b.boletos, 0) boletos, coalesce(b.aciertos, 0) aciertos,
                 round(coalesce(b.beneficio, 0), 2) beneficio, round(coalesce(b.apostado, 0), 2) apostado,
                 coalesce(q.quinielas, 0) quinielas, coalesce(q.plenos, 0) plenos, coalesce(q.signos, 0) signos,
                 round(coalesce(q.premios_bote, 0), 2) premios_bote,
                 round(coalesce(b.cobrado, 0) + coalesce(q.premios_bote, 0), 2) cobrado,
                 round(coalesce(b.apostado, 0) + coalesce(q.jugado_bote, 0), 2) jugado,
                 round(coalesce(b.beneficio, 0) + coalesce(q.neto_bote, 0), 2) beneficio_total
            from b full join q on q.miembro_id = b.miembro_id) x
$$;
