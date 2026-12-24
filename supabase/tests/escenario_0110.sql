-- 0110 · Cuadros con exentos, mejores terceros y promoción
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select p.id as org from perfiles p order by p.id limit 1 \gset
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
-- Eliminatoria con 6 equipos: 2 exentos
select crear_torneo('{"nombre":"Copa Seis","formato":"eliminatoria"}') as tor \gset
reset role;
select codigo as cod from torneos where id = :'tor' \gset
set role authenticated;
select inscribir_equipo(:'cod', 'E' || g, null) from generate_series(1, 6) g;
select t_check(torneo_generar_playoffs(:'tor', 1::smallint, false, false, now(), null) = 6, 'cuadro de 6');
reset role;
select t_check((select count(*) from torneo_exentos where torneo_id = :'tor' and ronda = 8) = 2, 'dos exentos');
select t_check((select count(*) from torneo_partidos where torneo_id = :'tor' and ronda = 8) = 2, 'dos partidos de cuartos');
set role authenticated;
select torneo_resultado(id, 1::smallint, 0::smallint) from (select (x ->> 'id')::uuid id from jsonb_array_elements(torneo_detalle(:'tor') -> 'partidos') x) p;
reset role;
select t_check((select count(*) from torneo_partidos where torneo_id = :'tor' and ronda = 4) = 2, 'semifinales con los exentos');
set role authenticated;
select torneo_resultado(id, 1::smallint, 0::smallint) from (select (x ->> 'id')::uuid id from jsonb_array_elements(torneo_detalle(:'tor') -> 'partidos') x where (x ->> 'ronda')::int = 4) p;
select torneo_resultado(id, 1::smallint, 0::smallint) from (select (x ->> 'id')::uuid id from jsonb_array_elements(torneo_detalle(:'tor') -> 'partidos') x where (x ->> 'ronda')::int = 2) p;
reset role;
select t_check((select estado from torneos where id = :'tor') = 'terminado', 'termina con exentos');
-- Grupos con mejores terceros: 3 grupos de 3, pasan 2 + 2 mejores terceros = 8
set role authenticated;
select crear_torneo('{"nombre":"Mundial","formato":"grupos","divisiones":[{"nombre":"A"},{"nombre":"B"},{"nombre":"C"}]}') as gr \gset
reset role;
select codigo as cg from torneos where id = :'gr' \gset
set role authenticated;
select inscribir_equipo(:'cg', d || g, null) from (values ('A'), ('B'), ('C')) v(d), generate_series(1, 3) g;
reset role;
update torneo_equipos e set division_id = (select id from torneo_divisiones where torneo_id = :'gr' and nombre = left(e.nombre, 1))
 where torneo_id = :'gr';
set role authenticated;
select torneo_generar_calendario(:'gr', current_date, null, null);
select torneo_resultado(id, 1::smallint, 1::smallint) from (select (x ->> 'id')::uuid id from jsonb_array_elements(torneo_detalle(:'gr') -> 'partidos') x) p;
select t_check(torneo_generar_playoffs(:'gr', 2::smallint, false, false, now(), null, 2::smallint) = 8, '2 por grupo + 2 mejores terceros');
-- Promoción: Primera (4) y Segunda (4), bajan 1 directo, 1 de promoción
select crear_torneo('{"nombre":"Liga Promo","divisiones":[{"nombre":"Primera","bajan":1},{"nombre":"Segunda","suben":1}]}') as lp \gset
reset role;
select codigo as cp, (select id from torneo_divisiones where torneo_id = :'lp' and orden = 1) as d1,
       (select id from torneo_divisiones where torneo_id = :'lp' and orden = 2) as d2 from torneos where id = :'lp' \gset
set role authenticated;
select inscribir_equipo(:'cp', 'P' || g, null) from generate_series(1, 4) g;
select inscribir_equipo(:'cp', 'S' || g, null) from generate_series(1, 4) g;
reset role;
update torneo_equipos set division_id = :'d2' where torneo_id = :'lp' and nombre like 'S%';
set role authenticated;
select torneo_editar_division(:'d1', null, null, 1::smallint);
select torneo_generar_calendario(:'lp', current_date, null, null);
reset role;
-- gana siempre el de número menor
set role authenticated;
select torneo_resultado(p.id,
   (case when l.nombre < v.nombre then 2 else 0 end)::smallint, (case when l.nombre < v.nombre then 0 else 2 end)::smallint)
  from (select (x ->> 'id')::uuid id, (x ->> 'local')::uuid lo, (x ->> 'visitante')::uuid vi from jsonb_array_elements(torneo_detalle(:'lp') -> 'partidos') x) p
  join lateral (select x ->> 'nombre' nombre from jsonb_array_elements(torneo_detalle(:'lp') -> 'equipos') x where (x ->> 'id')::uuid = p.lo) l on true
  join lateral (select x ->> 'nombre' nombre from jsonb_array_elements(torneo_detalle(:'lp') -> 'equipos') x where (x ->> 'id')::uuid = p.vi) v on true;
select t_check(torneo_generar_promocion(:'lp', false, now(), null) = 1, 'un cruce de promoción');
reset role;
select t_check(exists (select 1 from torneo_partidos p join torneo_equipos a on a.id = p.local join torneo_equipos b on b.id = p.visitante
                        where p.torneo_id = :'lp' and p.fase = 'promocion' and a.nombre = 'S2' and b.nombre = 'P3'), '3.º de Primera contra 2.º de Segunda');
select id as pp from torneo_partidos where torneo_id = :'lp' and fase = 'promocion' \gset
set role authenticated;
select torneo_resultado(:'pp', 2::smallint, 2::smallint, 0::smallint, 0::smallint, 5::smallint, 4::smallint);
select torneo_nueva_temporada(:'lp', 'Liga Promo 2') as lp2 \gset
reset role;
select t_check((select d.orden from torneo_equipos e join torneo_divisiones d on d.id = e.division_id where e.torneo_id = :'lp2' and e.nombre = 'S2') = 1, 'S2 sube por la promoción');
select t_check((select d.orden from torneo_equipos e join torneo_divisiones d on d.id = e.division_id where e.torneo_id = :'lp2' and e.nombre = 'P3') = 2, 'P3 baja por la promoción');
select t_check((select d.orden from torneo_equipos e join torneo_divisiones d on d.id = e.division_id where e.torneo_id = :'lp2' and e.nombre = 'S1') = 1, 'S1 sube directo');
select t_check((select d.orden from torneo_equipos e join torneo_divisiones d on d.id = e.division_id where e.torneo_id = :'lp2' and e.nombre = 'P4') = 2, 'P4 baja directo');
select t_check((select count(*) from torneo_equipos where torneo_id = :'lp2') = 8, 'están los 8');
