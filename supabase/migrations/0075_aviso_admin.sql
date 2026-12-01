-- 0075: el admin manda un aviso (notificación push) a los jugadores de su liga: a todos o solo a los apuntados
-- a un partido. Hasta 5 avisos al día por liga, para no saturar. Tipo «mensaje_admin» (categoría «otros»).
create or replace function avisar_liga(p_liga uuid, p_texto text, p_partido uuid default null,
                                       p_destino text default 'todos') returns int
language plpgsql security definer set search_path = public as $$
declare v_perfiles uuid[]; v_titulo text; v_hoy int;
begin
  perform exigir_admin(p_liga);
  p_texto := trim(coalesce(p_texto, ''));
  if char_length(p_texto) < 3 then raise exception 'Escribe el aviso'; end if;
  if char_length(p_texto) > 300 then raise exception 'Como mucho 300 caracteres'; end if;
  if p_destino not in ('todos', 'convocados', 'sin_responder') then raise exception 'Destino no válido'; end if;
  select count(distinct creado_en) into v_hoy from notificaciones
   where liga_id = p_liga and tipo = 'mensaje_admin' and creado_en > now() - interval '24 hours';
  if v_hoy >= 5 then raise exception 'Ya has mandado 5 avisos hoy: prueba mañana'; end if;

  select coalesce(array_agg(distinct m.perfil_id), '{}') into v_perfiles
    from miembros m
   where m.liga_id = p_liga and m.estado = 'activo' and m.perfil_id is not null and m.perfil_id <> auth.uid()
     and (p_destino = 'todos' or p_partido is null
          or (p_destino = 'convocados' and exists (select 1 from convocatorias c where c.partido_id = p_partido
                and c.miembro_id = m.id and c.estado in ('confirmado', 'duda', 'pendiente')))
          or (p_destino = 'sin_responder' and not exists (select 1 from convocatorias c where c.partido_id = p_partido
                and c.miembro_id = m.id and c.estado in ('confirmado', 'baja', 'espera'))));
  if cardinality(v_perfiles) = 0 then return 0; end if;
  v_titulo := '📣 ' || (select nombre from ligas where id = p_liga);
  perform set_config('ff.sin_humor', '1', true); -- el texto del admin, tal cual
  return notificar(v_perfiles, p_liga, 'mensaje_admin', v_titulo, p_texto,
                   case when p_partido is null then '/inicio' else '/partidos/' || p_partido end);
end $$;
revoke execute on function avisar_liga(uuid, text, uuid, text) from public, anon;
grant execute on function avisar_liga(uuid, text, uuid, text) to authenticated;
