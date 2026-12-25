-- Solo para pruebas: inscribe una liga nueva sin jugadores (0115: en un torneo solo entran ligas).
create or replace function t_equipo(p_codigo text, p_nombre text) returns uuid language plpgsql security definer set search_path = public as $$
declare t torneos; v uuid; l uuid;
begin
  select * into t from torneos where codigo = upper(trim(p_codigo));
  insert into ligas (nombre, deporte, creada_por) values ('Liga ' || p_nombre, t.deporte, auth.uid()) returning id into l;
  insert into torneo_equipos (torneo_id, liga_id, nombre, delegado, jugadores, division_id, estado)
  values (t.id, l, p_nombre, auth.uid(), 0, (select id from torneo_divisiones where torneo_id = t.id order by orden limit 1),
          case when t.organizador = auth.uid() then 'inscrito' else 'pendiente' end) returning id into v;
  return v;
end $$;
grant execute on function t_equipo(text, text) to authenticated;
-- Un jugador sin móvil en la liga de ese equipo. Devuelve su id de miembro.
create or replace function t_jugador(p_equipo uuid, p_nombre text) returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  insert into miembros (liga_id, nombre_provisional, estado) select liga_id, p_nombre, 'pendiente_registro' from torneo_equipos where id = p_equipo
  returning id into v;
  return v;
end $$;
grant execute on function t_jugador(uuid, text) to authenticated;
