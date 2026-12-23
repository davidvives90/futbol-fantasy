-- 0105 · Pulido multideporte:
--  · Cada deporte trae sus posiciones, el sitio donde se juega, lo que se trae y cómo se llaman los periodos.
--  · Cada jugador elige una o dos posiciones del deporte de su liga (en fútbol sigue la posición de siempre).
--    Se usan para hacer equipos nivelados por posición y para dibujar la alineación del Fantasy.

update deportes set ficha = ficha || x.extra::jsonb
  from (values
    ('futbol', '{"lugar": "campo", "material": "petos", "periodo": "parte", "posiciones": [
       {"id": "portero", "nombre": "Portero"}, {"id": "defensa", "nombre": "Defensa"},
       {"id": "medio", "nombre": "Medio"}, {"id": "delantero", "nombre": "Delantero"}]}'),
    ('baloncesto', '{"lugar": "pista", "material": "petos", "periodo": "cuarto", "posiciones": [
       {"id": "base", "nombre": "Base"}, {"id": "escolta", "nombre": "Escolta"}, {"id": "alero", "nombre": "Alero"},
       {"id": "ala_pivot", "nombre": "Ala-pívot"}, {"id": "pivot", "nombre": "Pívot"}]}'),
    ('voleibol', '{"lugar": "pista", "material": "petos", "periodo": "set", "posiciones": [
       {"id": "colocador", "nombre": "Colocador"}, {"id": "opuesto", "nombre": "Opuesto"}, {"id": "central", "nombre": "Central"},
       {"id": "receptor", "nombre": "Receptor"}, {"id": "libero", "nombre": "Líbero"}]}'),
    ('waterpolo', '{"lugar": "piscina", "material": "gorros", "periodo": "parcial", "posiciones": [
       {"id": "portero", "nombre": "Portero"}, {"id": "boya", "nombre": "Boya"}, {"id": "defensa", "nombre": "Defensa"},
       {"id": "extremo", "nombre": "Extremo"}, {"id": "lanzador", "nombre": "Lanzador"}]}'),
    ('futbol_americano', '{"lugar": "campo", "material": "petos", "periodo": "cuarto", "posiciones": [
       {"id": "quarterback", "nombre": "Quarterback"}, {"id": "receptor", "nombre": "Receptor"},
       {"id": "corredor", "nombre": "Corredor"}, {"id": "linea", "nombre": "Línea"}, {"id": "defensa", "nombre": "Defensa"}]}'),
    ('beisbol', '{"lugar": "campo", "material": "guante", "periodo": "entrada", "posiciones": [
       {"id": "lanzador", "nombre": "Lanzador"}, {"id": "receptor", "nombre": "Receptor"},
       {"id": "cuadro", "nombre": "Cuadro"}, {"id": "jardinero", "nombre": "Jardinero"}]}'),
    ('balonmano', '{"lugar": "pista", "material": "petos", "periodo": "parte", "posiciones": [
       {"id": "portero", "nombre": "Portero"}, {"id": "extremo", "nombre": "Extremo"}, {"id": "lateral", "nombre": "Lateral"},
       {"id": "central", "nombre": "Central"}, {"id": "pivote", "nombre": "Pivote"}]}'),
    ('rugby', '{"lugar": "campo", "material": "petos", "periodo": "parte", "posiciones": [
       {"id": "delantero", "nombre": "Delantero"}, {"id": "medio", "nombre": "Medio"},
       {"id": "tres_cuartos", "nombre": "Tres cuartos"}, {"id": "zaguero", "nombre": "Zaguero"}]}'),
    ('hockey', '{"lugar": "pista", "material": "petos", "periodo": "cuarto", "posiciones": [
       {"id": "portero", "nombre": "Portero"}, {"id": "defensa", "nombre": "Defensa"},
       {"id": "medio", "nombre": "Medio"}, {"id": "delantero", "nombre": "Delantero"}]}'),
    ('ultimate', '{"lugar": "campo", "material": "petos", "periodo": "tiempo", "posiciones": [
       {"id": "handler", "nombre": "Handler"}, {"id": "cutter", "nombre": "Cutter"}]}'),
    ('otro', '{"lugar": "campo", "material": "petos", "periodo": "parte", "posiciones": []}')
  ) as x(id, extra)
 where deportes.id = x.id;

alter table miembros add column if not exists posiciones text[] not null default '{}'
  check (coalesce(array_length(posiciones, 1), 0) <= 2);

-- El jugador elige sus posiciones en una liga (una o dos, de las del deporte)
create or replace function mis_posiciones(p_liga uuid, p_posiciones text[]) returns void
language plpgsql security definer set search_path = public as $$
declare v_validas text[]; v_m uuid;
begin
  select id into v_m from miembros where liga_id = p_liga and perfil_id = auth.uid() and estado = 'activo';
  if v_m is null then raise exception 'No estás en esta liga'; end if;
  select coalesce(array_agg(p ->> 'id'), '{}') into v_validas
    from jsonb_array_elements(coalesce(reglas_deporte(p_liga) -> 'posiciones', '[]')) p;
  if not (coalesce(p_posiciones, '{}') <@ v_validas) then raise exception 'Posición no válida para este deporte'; end if;
  if coalesce(array_length(p_posiciones, 1), 0) > 2 then raise exception 'Como mucho dos posiciones'; end if;
  update miembros set posiciones = coalesce(p_posiciones, '{}') where id = v_m;
end $$;
revoke execute on function mis_posiciones(uuid, text[]) from public, anon;
grant execute on function mis_posiciones(uuid, text[]) to authenticated;

grant select (posiciones) on miembros to authenticated;   -- miembros tiene permisos por columna (0006)
