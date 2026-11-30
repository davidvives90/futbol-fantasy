-- 0069: el admin insiste con un toque a los que no han respondido a la convocatoria (como mucho cada 2 horas).
-- El aviso es de tipo «recordatorio_convocatoria»: llega con los botones «Voy» y «No voy».
create or replace function insistir_convocatoria(p_partido uuid) returns int
language plpgsql security definer set search_path = public as $$
declare p partidos; v_ok int; v_perfiles uuid[];
begin
  select * into p from partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  perform exigir_admin(p.liga_id);
  if p.fecha_hora < now() or p.estado not in ('abierto', 'completo') then
    raise exception 'Este partido ya no admite respuestas';
  end if;
  insert into recordatorios_enviados (partido_id, tipo, creado_en) values (p_partido, 'insistir_manual', now())
  on conflict (partido_id, tipo) do update set creado_en = now()
   where recordatorios_enviados.creado_en < now() - interval '2 hours';
  get diagnostics v_ok = row_count;
  if v_ok = 0 then raise exception 'Ya se ha insistido hace poco: prueba dentro de un rato'; end if;
  select coalesce(array_agg(m.perfil_id), '{}') into v_perfiles
    from miembros m
   where m.liga_id = p.liga_id and m.estado = 'activo' and m.perfil_id is not null
     and not exists (select 1 from convocatorias c where c.partido_id = p.id and c.miembro_id = m.id
                       and c.estado in ('confirmado', 'duda', 'baja', 'espera'));
  if cardinality(v_perfiles) = 0 then return 0; end if;
  return notificar(v_perfiles, p.liga_id, 'recordatorio_convocatoria', '¿Vienes al partido? ⚽',
                   'Partido del ' || fecha_corta(p.fecha_hora) || ': responde con un toque',
                   '/partidos/' || p_partido);
end $$;
revoke execute on function insistir_convocatoria(uuid) from public, anon;
grant execute on function insistir_convocatoria(uuid) to authenticated;
