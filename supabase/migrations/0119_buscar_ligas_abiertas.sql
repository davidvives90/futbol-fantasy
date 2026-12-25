-- 0119 · Buscar partidos y ligas en una pantalla: ligas abiertas por nombre o por ciudad, con los mismos datos
-- que ya daba buscar_juego (deporte, nivel, precio, próximo partido…). Las mías salen con su estado.
create or replace function buscar_ligas_abiertas(p_texto text, p_deporte text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_t text := trim(coalesce(p_texto, '')); v_c text;
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  if length(v_t) < 2 or not _puede_buscar(auth.uid()) then return '[]'::jsonb; end if;
  v_c := _ciudad(v_t);
  return coalesce((
    select jsonb_agg(x.j order by x.nombre) from (
      select l.nombre, jsonb_build_object(
          'id', l.id, 'nombre', l.nombre, 'deporte', l.deporte, 'ciudad', l.ciudad, 'campo', l.campo_nombre,
          'nivel', l.nivel_juego, 'precio', l.precio_estimado, 'descripcion', l.descripcion, 'fantasy', l.fantasy_activo,
          'jugadores', (select count(*) from miembros m where m.liga_id = l.id and m.estado = 'activo' and not m.espectador),
          'proximo', (select min(p.fecha_hora) from partidos p where p.liga_id = l.id and p.fecha_hora > now()),
          'aprobacion', l.requiere_aprobacion,
          'mi_estado', (select m.estado from miembros m where m.liga_id = l.id and m.perfil_id = auth.uid())) j
        from ligas l
       where l.visibilidad = 'publica' and (p_deporte is null or l.deporte = p_deporte)
         and (_ciudad(l.ciudad) = v_c
              or position(v_c in _ciudad(l.ciudad)) = 1
              or position(v_c in _ciudad(l.nombre)) > 0)
         and not exists (select 1 from miembros m where m.liga_id = l.id and m.perfil_id = auth.uid()
                           and m.estado in ('expulsado', 'rechazado'))
         and not exists (select 1 from bloqueos_liga b where b.liga_id = l.id and b.perfil_id = auth.uid())
       order by l.nombre limit 30) x), '[]');
end $$;
revoke execute on function buscar_ligas_abiertas(text, text) from public, anon;
grant execute on function buscar_ligas_abiertas(text, text) to authenticated;
