-- 0100 · Base multideporte.
--  · deportes: catálogo con la ficha de cada deporte (formatos, cómo se gana, periodos y las jugadas que se apuntan,
--    con lo que valen en el marcador y en el Fantasy).
--  · ligas.deporte (por defecto fútbol: nada cambia para las ligas que ya existen) y ligas.reglas_deporte
--    (lo que la liga cambia de la ficha: formato, periodos, jugadas activas y sus puntos Fantasy).
--  · acta_jugador.jugadas: cuántas de cada jugada hizo cada uno (deportes que no son fútbol).
--  · calcular_puntos suma las jugadas según las reglas de la liga. En fútbol, igual que siempre.

create table if not exists deportes (
  id text primary key,
  nombre text not null,
  orden int not null default 0,
  ficha jsonb not null
);
alter table deportes enable row level security;
drop policy if exists deportes_lectura on deportes;
create policy deportes_lectura on deportes for select using (true);
grant select on deportes to anon, authenticated;

insert into deportes (id, nombre, orden, ficha) values
  ('futbol', 'Fútbol', 1, '{"unidad": "goles", "empate": true, "periodos": 2, "min_periodo": 25, "portero": true, "formatos": [{"id": "f11", "nombre": "11 × 11", "jugadores": 11}, {"id": "f8", "nombre": "8 × 8", "jugadores": 8}, {"id": "f7", "nombre": "7 × 7", "jugadores": 7}, {"id": "sala", "nombre": "Sala 5 × 5", "jugadores": 5}, {"id": "f3", "nombre": "3 × 3", "jugadores": 3}], "jugadas": []}'::jsonb),
  ('baloncesto', 'Baloncesto', 2, '{"unidad": "puntos", "empate": false, "desempate": "Prórroga de 5 min", "periodos": 4, "min_periodo": 10, "faltas_eliminacion": 5, "formatos": [{"id": "5x5", "nombre": "5 × 5", "jugadores": 5}, {"id": "3x3", "nombre": "3 × 3", "jugadores": 3}], "jugadas": [{"id": "tiro_libre", "nombre": "Tiro libre", "marcador": 1, "fantasy": 1, "activa": true}, {"id": "canasta", "nombre": "Canasta", "marcador": 2, "fantasy": 2, "activa": true}, {"id": "triple", "nombre": "Triple", "marcador": 3, "fantasy": 3, "activa": true}, {"id": "rebote", "nombre": "Rebote", "marcador": 0, "fantasy": 1, "activa": true}, {"id": "asistencia", "nombre": "Asistencia", "marcador": 0, "fantasy": 1.5, "activa": true}, {"id": "robo", "nombre": "Robo", "marcador": 0, "fantasy": 2, "activa": true}, {"id": "tapon", "nombre": "Tapón", "marcador": 0, "fantasy": 2, "activa": true}, {"id": "falta", "nombre": "Falta personal", "marcador": 0, "fantasy": -0.5, "activa": true}, {"id": "perdida", "nombre": "Pérdida", "marcador": 0, "fantasy": -1, "activa": false}]}'::jsonb),
  ('voleibol', 'Voleibol', 3, '{"unidad": "puntos", "marcador": "sets", "empate": false, "sets": {"a": 25, "ultimo": 15, "al_mejor_de": 5}, "formatos": [{"id": "6x6", "nombre": "6 × 6", "jugadores": 6}, {"id": "4x4", "nombre": "4 × 4", "jugadores": 4}, {"id": "playa", "nombre": "Playa 2 × 2", "jugadores": 2}], "jugadas": [{"id": "remate", "nombre": "Remate", "marcador": 1, "fantasy": 1, "activa": true}, {"id": "ace", "nombre": "Ace", "marcador": 1, "fantasy": 2, "activa": true}, {"id": "bloqueo", "nombre": "Bloqueo", "marcador": 1, "fantasy": 1.5, "activa": true}, {"id": "defensa", "nombre": "Defensa", "marcador": 0, "fantasy": 0.5, "activa": true}, {"id": "error", "nombre": "Error", "marcador": 0, "fantasy": -1, "activa": true}]}'::jsonb),
  ('waterpolo', 'Waterpolo', 4, '{"unidad": "goles", "empate": true, "periodos": 4, "min_periodo": 8, "portero": true, "exclusiones_eliminacion": 3, "formatos": [{"id": "7x7", "nombre": "7 × 7", "jugadores": 7}], "jugadas": [{"id": "gol", "nombre": "Gol", "marcador": 1, "fantasy": 4, "activa": true}, {"id": "asistencia", "nombre": "Asistencia", "marcador": 0, "fantasy": 2, "activa": true}, {"id": "parada", "nombre": "Parada", "marcador": 0, "fantasy": 1, "activa": true}, {"id": "penalti_parado", "nombre": "Penalti parado", "marcador": 0, "fantasy": 3, "activa": true}, {"id": "exclusion_provocada", "nombre": "Exclusión provocada", "marcador": 0, "fantasy": 1, "activa": true}, {"id": "exclusion", "nombre": "Exclusión", "marcador": 0, "fantasy": -1, "activa": true}]}'::jsonb),
  ('futbol_americano', 'Fútbol americano', 5, '{"unidad": "puntos", "empate": true, "periodos": 4, "min_periodo": 12, "formatos": [{"id": "11x11", "nombre": "11 × 11", "jugadores": 11}, {"id": "7x7", "nombre": "7 × 7", "jugadores": 7}, {"id": "flag", "nombre": "Flag 5 × 5", "jugadores": 5}], "jugadas": [{"id": "touchdown", "nombre": "Touchdown", "marcador": 6, "fantasy": 6, "activa": true}, {"id": "extra_1", "nombre": "Punto extra", "marcador": 1, "fantasy": 1, "activa": true}, {"id": "extra_2", "nombre": "Conversión de 2", "marcador": 2, "fantasy": 2, "activa": true}, {"id": "field_goal", "nombre": "Field goal", "marcador": 3, "fantasy": 3, "activa": true}, {"id": "safety", "nombre": "Safety", "marcador": 2, "fantasy": 2, "activa": true}, {"id": "pase_td", "nombre": "Pase de touchdown", "marcador": 0, "fantasy": 4, "activa": true}, {"id": "intercepcion", "nombre": "Intercepción", "marcador": 0, "fantasy": 3, "activa": true}, {"id": "sack", "nombre": "Sack", "marcador": 0, "fantasy": 2, "activa": true}, {"id": "placaje", "nombre": "Placaje / flag", "marcador": 0, "fantasy": 0.5, "activa": true}]}'::jsonb),
  ('beisbol', 'Béisbol / softball', 6, '{"unidad": "carreras", "marcador": "entradas", "empate": false, "entradas": 9, "formatos": [{"id": "beisbol", "nombre": "Béisbol 9 × 9", "jugadores": 9}, {"id": "softball", "nombre": "Softball", "jugadores": 10}], "jugadas": [{"id": "carrera", "nombre": "Carrera", "marcador": 1, "fantasy": 1, "activa": true}, {"id": "hit", "nombre": "Hit", "marcador": 0, "fantasy": 1, "activa": true}, {"id": "doble", "nombre": "Doble", "marcador": 0, "fantasy": 2, "activa": true}, {"id": "triple", "nombre": "Triple", "marcador": 0, "fantasy": 3, "activa": true}, {"id": "home_run", "nombre": "Home run", "marcador": 0, "fantasy": 4, "activa": true}, {"id": "impulsada", "nombre": "Carrera impulsada", "marcador": 0, "fantasy": 1, "activa": true}, {"id": "base_bolas", "nombre": "Base por bolas", "marcador": 0, "fantasy": 0.5, "activa": true}, {"id": "ponche", "nombre": "Ponche (lanzador)", "marcador": 0, "fantasy": 1, "activa": true}, {"id": "robo_base", "nombre": "Base robada", "marcador": 0, "fantasy": 1, "activa": true}, {"id": "error", "nombre": "Error", "marcador": 0, "fantasy": -1, "activa": true}]}'::jsonb),
  ('balonmano', 'Balonmano', 7, '{"unidad": "goles", "empate": true, "periodos": 2, "min_periodo": 30, "portero": true, "formatos": [{"id": "7x7", "nombre": "7 × 7", "jugadores": 7}], "jugadas": [{"id": "gol", "nombre": "Gol", "marcador": 1, "fantasy": 2, "activa": true}, {"id": "asistencia", "nombre": "Asistencia", "marcador": 0, "fantasy": 1, "activa": true}, {"id": "parada", "nombre": "Parada", "marcador": 0, "fantasy": 1, "activa": true}, {"id": "robo", "nombre": "Robo", "marcador": 0, "fantasy": 1, "activa": true}, {"id": "exclusion", "nombre": "Exclusión 2 min", "marcador": 0, "fantasy": -1, "activa": true}, {"id": "amarilla", "nombre": "Amarilla", "marcador": 0, "fantasy": -0.5, "activa": true}]}'::jsonb),
  ('rugby', 'Rugby', 8, '{"unidad": "puntos", "empate": true, "periodos": 2, "min_periodo": 40, "formatos": [{"id": "15", "nombre": "Rugby 15", "jugadores": 15}, {"id": "7", "nombre": "Rugby 7", "jugadores": 7}], "jugadas": [{"id": "ensayo", "nombre": "Ensayo", "marcador": 5, "fantasy": 5, "activa": true}, {"id": "conversion", "nombre": "Conversión", "marcador": 2, "fantasy": 2, "activa": true}, {"id": "golpe", "nombre": "Golpe de castigo", "marcador": 3, "fantasy": 3, "activa": true}, {"id": "drop", "nombre": "Drop", "marcador": 3, "fantasy": 3, "activa": true}, {"id": "placaje", "nombre": "Placaje", "marcador": 0, "fantasy": 0.5, "activa": true}, {"id": "amarilla", "nombre": "Amarilla", "marcador": 0, "fantasy": -2, "activa": true}]}'::jsonb),
  ('hockey', 'Hockey', 9, '{"unidad": "goles", "empate": true, "periodos": 4, "min_periodo": 15, "portero": true, "formatos": [{"id": "hierba", "nombre": "Hierba 11 × 11", "jugadores": 11}, {"id": "patines", "nombre": "Patines 5 × 5", "jugadores": 5}], "jugadas": [{"id": "gol", "nombre": "Gol", "marcador": 1, "fantasy": 4, "activa": true}, {"id": "asistencia", "nombre": "Asistencia", "marcador": 0, "fantasy": 2, "activa": true}, {"id": "parada", "nombre": "Parada", "marcador": 0, "fantasy": 1, "activa": true}, {"id": "tarjeta", "nombre": "Tarjeta", "marcador": 0, "fantasy": -1, "activa": true}]}'::jsonb),
  ('ultimate', 'Ultimate', 10, '{"unidad": "puntos", "empate": false, "objetivo": 15, "formatos": [{"id": "7x7", "nombre": "7 × 7", "jugadores": 7}, {"id": "5x5", "nombre": "5 × 5", "jugadores": 5}], "jugadas": [{"id": "punto", "nombre": "Punto (recibe en zona)", "marcador": 1, "fantasy": 3, "activa": true}, {"id": "asistencia", "nombre": "Asistencia", "marcador": 0, "fantasy": 3, "activa": true}, {"id": "defensa", "nombre": "Defensa", "marcador": 0, "fantasy": 2, "activa": true}, {"id": "perdida", "nombre": "Pérdida", "marcador": 0, "fantasy": -1, "activa": true}]}'::jsonb),
  ('otro', 'Otro deporte', 11, '{"unidad": "puntos", "empate": true, "periodos": 2, "min_periodo": 20, "formatos": [{"id": "libre", "nombre": "Libre", "jugadores": 5}], "jugadas": [{"id": "punto", "nombre": "Punto", "marcador": 1, "fantasy": 2, "activa": true}, {"id": "asistencia", "nombre": "Asistencia", "marcador": 0, "fantasy": 1, "activa": true}]}'::jsonb)
on conflict (id) do update set nombre = excluded.nombre, orden = excluded.orden, ficha = excluded.ficha;

alter table ligas add column if not exists deporte text not null default 'futbol' references deportes(id);
alter table ligas add column if not exists reglas_deporte jsonb not null default '{}'::jsonb;
alter table acta_jugador add column if not exists jugadas jsonb not null default '{}'::jsonb;

-- La ficha del deporte con lo que la liga haya cambiado encima
create or replace function reglas_deporte(p_liga uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select d.ficha
         || (l.reglas_deporte - 'jugadas')
         || jsonb_build_object('jugadas', coalesce((
              select jsonb_agg(j || coalesce(l.reglas_deporte -> 'jugadas' -> (j ->> 'id'), '{}'::jsonb) order by o)
                from jsonb_array_elements(d.ficha -> 'jugadas') with ordinality as x(j, o)), '[]'::jsonb))
    from ligas l join deportes d on d.id = l.deporte
   where l.id = p_liga
$$;
grant execute on function reglas_deporte(uuid) to authenticated;

-- Puntos Fantasy de las jugadas de un jugador (solo las activas)
create or replace function puntos_jugadas(p_liga uuid, p_jugadas jsonb) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum((j ->> 'fantasy')::numeric * coalesce((p_jugadas ->> (j ->> 'id'))::numeric, 0)), 0)
    from jsonb_array_elements(reglas_deporte(p_liga) -> 'jugadas') j
   where coalesce((j ->> 'activa')::boolean, true)
$$;
revoke execute on function puntos_jugadas(uuid, jsonb) from public, anon, authenticated;

-- Solo el admin cambia el deporte y sus reglas (los demás campos de ligas ya los protege su política)
create or replace function exigir_deporte_admin() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and (new.deporte is distinct from old.deporte or new.reglas_deporte is distinct from old.reglas_deporte)
     and not es_admin(new.id) then
    raise exception 'Solo el administrador puede cambiar el deporte';
  end if;
  return new;
end $$;
drop trigger if exists ligas_deporte_admin on ligas;
create trigger ligas_deporte_admin before update on ligas for each row execute function exigir_deporte_admin();

-- calcular_puntos (0054) + jugadas de cada deporte
create or replace function calcular_puntos(p_partido uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p partidos; l ligas; a record; v_v int; v_e int; v_d int; v_nota record; d jsonb; v_total numeric;
        v_dest jsonb; v_votos int; v_gol numeric; v_futbol boolean; v_jug numeric;
begin
  select * into p from partidos where id = p_partido for update;
  if auth.uid() is not null then perform exigir_admin(p.liga_id); end if;
  if p.estado not in ('post_partido', 'en_revision') then
    raise exception 'El partido no está pendiente de puntuar (estado: %)', p.estado;
  end if;
  if exists (select 1 from disputas where partido_id = p_partido and not resuelta) then
    raise exception 'Quedan datos en disputa por resolver';
  end if;
  if exists (select 1 from encuentros where partido_id = p_partido and goles_local is null) then
    raise exception 'El acta no está consolidada';
  end if;
  select * into l from ligas where id = p.liga_id;
  -- 0100: en los demás deportes, goles y asistencias no puntúan por su cuenta: cuentan las jugadas de su ficha
  v_futbol := l.deporte = 'futbol';
  v_gol := case when v_futbol then 1 else 0 end * regla(l.id, 'gol') * case when p.evento_especial = 'goles_dobles' then 2 else 1 end;

  delete from puntos_fantasy where partido_id = p_partido;

  for a in select aj.*, c.equipo from acta_jugador aj
             join convocatorias c on c.partido_id = aj.partido_id and c.miembro_id = aj.miembro_id
            where aj.partido_id = p_partido loop
    select count(*) filter (where gf > gc), count(*) filter (where gf = gc), count(*) filter (where gf < gc)
      into v_v, v_e, v_d
      from (select case when e.equipo_local = a.equipo then e.goles_local else e.goles_visitante end gf,
                   case when e.equipo_local = a.equipo then e.goles_visitante else e.goles_local end gc
              from encuentros e
             where e.partido_id = p_partido and a.equipo in (e.equipo_local, e.equipo_visitante)) t;

    v_nota := nota_partido(p_partido, a.miembro_id);

    d := jsonb_build_object(
      'jugado',            regla(l.id, 'jugado'),
      'resultado',         v_v * regla(l.id, 'victoria') + v_e * regla(l.id, 'empate'),
      'goles',             a.goles * v_gol,
      'asistencias',       case when v_futbol then a.asistencias * regla(l.id, 'asistencia') else 0 end,
      'paradas',           floor(a.paradas_clave / 2.0) * regla(l.id, 'parada_clave_2'),
      'penaltis_parados',  a.penaltis_parados * regla(l.id, 'penalti_parado'),
      'penaltis_fallados', a.penaltis_fallados * regla(l.id, 'penalti_fallado'),
      'autogoles',         a.autogoles * regla(l.id, 'autogol'),
      'valoracion',        puntos_por_nota(v_nota.nota, regla(l.id, 'valoracion_max')),
      'mvp',               0);
    if not v_futbol then
      v_jug := puntos_jugadas(l.id, a.jugadas);
      d := d || jsonb_build_object('jugadas', v_jug);
    end if;

    select sum(value::numeric) into v_total from jsonb_each_text(d);

    select coalesce(jsonb_object_agg(aspecto, n), '{}') into v_dest
      from (select aspecto, count(*) n from valoracion_destacados
             where partido_id = p_partido and votado_id = a.miembro_id group by aspecto) t;
    select count(*) into v_votos from votos_mvp where partido_id = p_partido and votado_id = a.miembro_id;
    if coalesce(v_nota.votantes, 0) < 3 then v_dest := '{}'; end if;
    d := d || jsonb_build_object('notas', v_nota.por_aspecto, 'destacados', v_dest, 'votos_mvp', v_votos);

    insert into puntos_fantasy (partido_id, miembro_id, posicion, victorias, empates, derrotas,
                                nota_media, num_votantes, es_mvp, desglose, total)
    values (p_partido, a.miembro_id, posicion_de(a.miembro_id), v_v, v_e, v_d, v_nota.nota, v_nota.votantes,
            false, d, v_total);
  end loop;

  perform decidir_mvp(p_partido);
  update partidos set estado = 'cerrado' where id = p_partido;
end $$;
