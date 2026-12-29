-- 0128 · El administrador corrige quién jugó y en qué equipo cuando el partido ya está marcado como jugado,
-- hasta que se cierra. Se rehacen los cobros del partido y se quitan los votos y datos de quien no jugó.
create or replace function corregir_convocatoria(p_partido uuid, p_asignacion jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare p partidos; v_ids uuid[]; v_fuera uuid[]; v_nuevos uuid[]; v_equipo int;
begin
  select * into p from partidos where id = p_partido for update;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_admin(p.liga_id);
  if p.estado not in ('post_partido', 'en_revision') then
    raise exception 'Solo se puede corregir entre que se marca como jugado y se cierra el partido';
  end if;
  select array_agg(key::uuid) into v_ids from jsonb_each_text(p_asignacion);
  if v_ids is null then raise exception 'Tiene que haber jugadores'; end if;
  if exists (select 1 from jsonb_each_text(p_asignacion) where value is null or value::int not between 1 and p.num_equipos) then
    raise exception 'Equipo no válido';
  end if;
  if (select count(*) from miembros where id = any(v_ids) and liga_id = p.liga_id and not espectador) <> cardinality(v_ids) then
    raise exception 'Jugador no válido';
  end if;
  for v_equipo in 1 .. p.num_equipos loop
    if not exists (select 1 from jsonb_each_text(p_asignacion) where value::int = v_equipo) then
      raise exception 'Cada equipo necesita al menos un jugador';
    end if;
  end loop;

  select coalesce(array_agg(miembro_id), '{}') into v_fuera from convocatorias
   where partido_id = p_partido and estado = 'confirmado' and miembro_id <> all(v_ids);
  select coalesce(array_agg(x), '{}') into v_nuevos from unnest(v_ids) x
   where not exists (select 1 from convocatorias c where c.partido_id = p_partido and c.miembro_id = x and c.estado = 'confirmado');

  -- Si jugaron más de los previstos, caben todos
  update partidos set plazas = greatest(plazas, cardinality(v_ids)) where id = p_partido;
  update convocatorias set estado = 'baja' where partido_id = p_partido and miembro_id = any(v_fuera);
  -- Los que quedaron sin contestar no jugaron
  update convocatorias set estado = 'baja'
   where partido_id = p_partido and miembro_id <> all(v_ids) and estado in ('pendiente', 'duda');
  insert into convocatorias as c (partido_id, miembro_id, estado, equipo)
  select p_partido, key::uuid, 'confirmado', value::smallint from jsonb_each_text(p_asignacion)
  on conflict (partido_id, miembro_id) do update set estado = 'confirmado', equipo = excluded.equipo
   where c.estado <> 'confirmado' or c.equipo is distinct from excluded.equipo;

  -- Quien no jugó ni vota ni sale en el acta
  if cardinality(v_fuera) > 0 then
    delete from votos_podio where partido_id = p_partido and (votante_id = any(v_fuera) or votado_id = any(v_fuera));
    delete from votos_mvp where partido_id = p_partido and (votante_id = any(v_fuera) or votado_id = any(v_fuera));
    delete from valoraciones where partido_id = p_partido and (votante_id = any(v_fuera) or votado_id = any(v_fuera));
    delete from valoracion_destacados where partido_id = p_partido and (votante_id = any(v_fuera) or votado_id = any(v_fuera));
    delete from reportes_jugador where partido_id = p_partido and sujeto_id = any(v_fuera);
    delete from disputas where partido_id = p_partido and sujeto_id = any(v_fuera);
    delete from partido_tarjetas where partido_id = p_partido and miembro_id = any(v_fuera);
  end if;

  -- Cobros del partido: se rehacen con la lista buena (las multas y los pagos no se tocan)
  if p.cargos_generados and (cardinality(v_fuera) > 0 or cardinality(v_nuevos) > 0) then
    delete from movimientos where partido_id = p_partido and tipo = 'cargo' and concepto like 'Partido %';
    delete from bote_movimientos where partido_id = p_partido and origen in ('invitados', 'sobrante', 'deficit');
    update partidos set cargos_generados = false where id = p_partido;
    perform generar_cargos(p_partido);
  end if;
  -- Las correcciones hechas a mano en Caja para este partido ya no hacen falta si dicen lo mismo
  delete from caja_asistencias ca where ca.partido = p_partido
     and ca.presente = exists (select 1 from convocatorias c where c.partido_id = p_partido and c.miembro_id = ca.miembro_id and c.estado = 'confirmado');

  if p.estado = 'en_revision' then
    perform consolidar_acta(p_partido);
  else
    perform notificar(perfiles_de_miembros(v_nuevos), p.liga_id, 'post_partido', 'Votación abierta ⚽',
                      'Pon tus notas (1 minuto)' || coalesce(' · hasta ' || fecha_corta(p.votacion_cierra), ''), '/partidos/' || p_partido);
  end if;
end $$;
revoke execute on function corregir_convocatoria(uuid, jsonb) from public, anon;
grant execute on function corregir_convocatoria(uuid, jsonb) to authenticated;
