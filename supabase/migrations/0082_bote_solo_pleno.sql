-- 0082: el bote de la porra es estricto. Solo cobra quien clava el resultado exacto (pleno), que se reparte el bote
-- entero. Acertar solo el ganador o el empate ya no cobra nada: o es acierto o se pierde la entrada.
-- Si nadie hace pleno, todo el bote pasa al siguiente partido.
create or replace function liquidar_bote(p_partido uuid)
returns integer language plpgsql security definer set search_path = public as $$
declare p partidos; l ligas; v_g1 int; v_g2 int; v_bote numeric; v_ent numeric; v_plenos int;
        v_pp numeric := 0; v_pagado numeric := 0; q record; v_acum numeric;
begin
  select * into p from partidos where id = p_partido;
  if not exists (select 1 from quinielas where partido_id = p_partido and acierto is null) then return 0; end if;
  select * into l from ligas where id = p.liga_id;
  if p.estado = 'cancelado' then
    for q in select * from quinielas where partido_id = p_partido and acierto is null loop
      if exists (select 1 from fantasy_managers where liga_id = q.liga_id and miembro_id = q.miembro_id) then
        perform mover_saldo(q.liga_id, q.miembro_id, q.importe, 'porra_devolucion', null, p_partido);
      end if;
      update quinielas set acierto = 'anulada', premio = q.importe where id = q.id;
    end loop;
    return 1;
  end if;
  if p.estado <> 'cerrado' then return 0; end if;

  select coalesce(sum(case when equipo_local = 1 then goles_local when equipo_visitante = 1 then goles_visitante else 0 end), 0),
         coalesce(sum(case when equipo_local = 2 then goles_local when equipo_visitante = 2 then goles_visitante else 0 end), 0)
    into v_g1, v_g2 from encuentros where partido_id = p_partido;

  v_acum := porra_bote_asegurar(l.id);
  select sum(importe) into v_ent from quinielas where partido_id = p_partido and acierto is null;
  v_bote := v_acum + v_ent;
  update quinielas set acierto = case when goles1 = v_g1 and goles2 = v_g2 then 'pleno' else 'nada' end, premio = 0
   where partido_id = p_partido and acierto is null;
  select count(*) filter (where acierto = 'pleno') into v_plenos from quinielas where partido_id = p_partido;
  if v_plenos > 0 then v_pp := floor(v_bote / v_plenos * 100) / 100; end if;

  for q in select * from quinielas where partido_id = p_partido and acierto = 'pleno' loop
    update quinielas set premio = v_pp where id = q.id;
    if exists (select 1 from fantasy_managers where liga_id = q.liga_id and miembro_id = q.miembro_id) then
      perform mover_saldo(q.liga_id, q.miembro_id, v_pp, 'porra_premio', null, p_partido);
    end if;
    v_pagado := v_pagado + v_pp;
  end loop;

  update porra_botes set acumulado = v_bote - v_pagado where liga_id = l.id;
  insert into porra_bote_partidos (partido_id, liga_id, bote, entradas, plenos, signos, premio_pleno, premio_signo, arrastre,
                                   goles1, goles2)
  values (p_partido, l.id, v_bote, v_ent, v_plenos, 0, v_pp, 0, v_bote - v_pagado, v_g1, v_g2)
  on conflict (partido_id) do nothing;

  if coalesce(current_setting('ff.sin_avisos', true), '') <> '1' then
    perform notificar((select coalesce(array_agg(m.perfil_id), '{}') from quinielas q2 join miembros m on m.id = q2.miembro_id
                        where q2.partido_id = p_partido and m.perfil_id is not null),
                      l.id, 'porra',
                      case when v_plenos > 0 then '💰 ¡Bote repartido!' else '💰 Bote desierto: se acumula' end,
                      case when v_plenos = 0
                           then 'Nadie acertó el ' || v_g1 || '-' || v_g2 || '. El próximo partido hay ' || (v_bote - v_pagado) || ' M en juego'
                           else v_plenos || ' plenos y 0 aciertos del 1X2 con el ' || v_g1 || '-' || v_g2
                                || '. Siguiente bote: ' || (v_bote - v_pagado) || ' M' end,
                      '/partidos/' || p_partido);
  end if;
  return 1;
end $$;
