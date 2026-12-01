-- 0072: el panel máster ve qué ligas van sin publicidad
create or replace function master_ligas() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform exigir_master();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', l.id, 'nombre', l.nombre, 'creado_en', l.creada_en, 'sin_publicidad', l.sin_publicidad,
      'miembros', (select count(*) from miembros m where m.liga_id = l.id and m.estado = 'activo'),
      'admins', (select string_agg(coalesce(p.nombre, m.nombre_provisional), ', ') from miembros m left join perfiles p on p.id = m.perfil_id
                  where m.liga_id = l.id and m.rol = 'admin' and m.estado = 'activo'),
      'partidos', (select count(*) from partidos pa where pa.liga_id = l.id),
      'proximo', (select min(fecha_hora) from partidos pa where pa.liga_id = l.id and pa.fecha_hora > now()
                   and pa.estado not in ('cancelado', 'cerrado')),
      'disputas', (select count(*) from disputas d join partidos pa on pa.id = d.partido_id
                    where pa.liga_id = l.id and not d.resuelta))
      order by l.creada_en desc) from ligas l), '[]');
end $$;
