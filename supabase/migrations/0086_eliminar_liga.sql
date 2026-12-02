-- 0086 · Eliminar una liga, de forma explícita: solo un admin, escribiendo el nombre exacto de la liga.
-- Antes se ve qué se va a perder. Ya no se puede borrar una liga directamente desde la tabla.

drop policy if exists liga_borrar on ligas;

/** Lo que se perdería al eliminar la liga (para enseñarlo antes de confirmar). */
create or replace function resumen_eliminar_liga(p_liga uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform exigir_admin(p_liga);
  return jsonb_build_object(
    'nombre', (select nombre from ligas where id = p_liga),
    'jugadores', (select count(*) from miembros where liga_id = p_liga and estado in ('activo', 'pendiente_registro')),
    'partidos', (select count(*) from partidos where liga_id = p_liga),
    'movimientos', (select count(*) from movimientos where liga_id = p_liga),
    'pendiente', (select coalesce(sum(abs(s)), 0) from (
                    select sum(importe) s from movimientos where liga_id = p_liga and miembro_id is not null
                     group by miembro_id having sum(importe) <> 0) x),
    'fantasy', (select coalesce(fantasy_activo, false) from ligas where id = p_liga));
end $$;

/** Elimina la liga y todo lo suyo. No se puede deshacer. */
create or replace function eliminar_liga(p_liga uuid, p_nombre text)
returns void language plpgsql security definer set search_path = public as $$
declare l ligas;
begin
  perform exigir_admin(p_liga);
  select * into l from ligas where id = p_liga for update;
  if l.id is null then raise exception 'La liga no existe'; end if;
  if lower(btrim(coalesce(p_nombre, ''))) <> lower(btrim(l.nombre)) then
    raise exception 'El nombre no coincide: escribe «%» para eliminarla', l.nombre;
  end if;
  insert into auditoria_master (perfil_id, accion, liga_id, detalle)
  values (auth.uid(), 'eliminar_liga', null,
          jsonb_build_object('liga_id', l.id, 'nombre', l.nombre, 'creada_en', l.creada_en,
                             'miembros', (select count(*) from miembros where liga_id = p_liga),
                             'partidos', (select count(*) from partidos where liga_id = p_liga)));
  delete from ligas where id = p_liga;
end $$;

revoke all on function resumen_eliminar_liga(uuid) from public, anon;
revoke all on function eliminar_liga(uuid, text) from public, anon;
grant execute on function resumen_eliminar_liga(uuid) to authenticated;
grant execute on function eliminar_liga(uuid, text) to authenticated;
