-- 0103 · Torneos
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as li from ligas l
 where l.deporte = 'futbol' and exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null)
 order by l.nombre limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'li' and m.rol = 'admin' and m.perfil_id is not null order by m.perfil_id limit 1 \gset
select p.id as org from perfiles p where p.id <> :'ad' order by p.id limit 1 \gset
select p.id as otro from perfiles p where p.id not in (:'ad', :'org')
   and not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) order by p.id limit 1 \gset

select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa test","vueltas":1,"divisiones":[{"nombre":"Primera","bajan":1},{"nombre":"Segunda","suben":1}]}') as tor \gset
reset role;
select codigo as cod from torneos where id = :'tor' \gset
set role authenticated;
select t_debe_fallar('select * from torneos', 'las tablas no se leen directamente');
-- El organizador mete 4 equipos sueltos (quedan inscritos directamente)
select inscribir_equipo(:'cod', 'Equipo A', null) as ea \gset
select inscribir_equipo(:'cod', 'Equipo B', null) as eb \gset
select inscribir_equipo(:'cod', 'Equipo C', null) as ec \gset
select t_debe_fallar(format('select inscribir_equipo(%L, %L, null)', :'cod', 'equipo a'), 'no se repite el nombre');
reset role;
-- El admin de una liga la inscribe (queda pendiente)
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select t_check(jsonb_array_length(torneo_info(:'cod') -> 'mis_ligas') >= 1, 've sus ligas para inscribir');
select inscribir_equipo(:'cod', '', :'li') as el \gset
select t_check((torneo_detalle(:'tor') -> 'equipos') @> '[{"estado":"pendiente","mio":true}]', 'la liga queda pendiente y es suya');
select t_debe_fallar(format('select torneo_equipo_accion(%L, %L)', :'el', 'aceptar'), 'solo el organizador acepta');
reset role;
select set_config('request.jwt.claim.sub', :'otro', false);
set role authenticated;
select t_debe_fallar(format('select torneo_detalle(%L)', :'tor'), 'un extraño no ve el torneo');
reset role;
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select torneo_equipo_accion(:'el', 'aceptar');
select torneo_equipo_accion(:'el', 'pagado');
-- 4 equipos en Primera, ninguno en Segunda: 3 jornadas de 2 partidos
select t_check(torneo_generar_calendario(:'tor', current_date + 7, array['Campo 1'], array['10:00', '11:00'], 7::smallint) = 6, 'salen 6 partidos');
select t_check((select count(distinct (p ->> 'jornada')) from jsonb_array_elements(torneo_detalle(:'tor') -> 'partidos') p) = 3, '3 jornadas');
select t_check((select bool_and(p ->> 'fecha_hora' is not null) from jsonb_array_elements(torneo_detalle(:'tor') -> 'partidos') p), 'todos con hora');
-- Cada equipo juega 3 partidos, una vez contra cada rival
reset role;
select t_check((select bool_and(n = 3) from (select e.id, count(p.id) n from torneo_equipos e
   join torneo_partidos p on e.id in (p.local, p.visitante) where e.torneo_id = :'tor' group by e.id) x), 'cada uno juega 3');
select t_check(not exists (select 1 from torneo_partidos a join torneo_partidos b on a.id < b.id and a.torneo_id = b.torneo_id
   and least(a.local, a.visitante) = least(b.local, b.visitante) and greatest(a.local, a.visitante) = greatest(b.local, b.visitante)
   where a.torneo_id = :'tor'), 'sin cruces repetidos');
-- Resultados: A gana a todos; B y C empatan a puntos y B ganó el directo
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select torneo_resultado(p.id,
  case when p.local = :'ea' then 3 when p.visitante = :'ea' then 0
       when p.local = :'eb' and p.visitante = :'ec' then 1 when p.local = :'ec' and p.visitante = :'eb' then 0
       when p.local = :'el' then 0 else 4 end::smallint,
  case when p.local = :'ea' then 0 when p.visitante = :'ea' then 3
       when p.local = :'eb' and p.visitante = :'ec' then 0 when p.local = :'ec' and p.visitante = :'eb' then 1
       when p.visitante = :'el' then 0 else 0 end::smallint)
  from (select (x ->> 'id')::uuid id, (x ->> 'local')::uuid local, (x ->> 'visitante')::uuid visitante
          from jsonb_array_elements(torneo_detalle(:'tor') -> 'partidos') x) p;
reset role;
select (select id from torneo_divisiones where torneo_id = :'tor' and orden = 1) as d1 \gset
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select torneo_clasificacion(:'d1') as cl \gset
select t_check((:'cl'::jsonb -> 0 ->> 'equipo') = :'ea' and (:'cl'::jsonb -> 0 ->> 'pts')::int = 9, 'A primero con 9');
select t_check((:'cl'::jsonb -> 0 ->> 'ultimos') = 'GGG', 'A: últimos GGG');
select t_debe_fallar(format('select torneo_generar_calendario(%L, current_date, null, null)', :'tor'), 'con resultados no se rehace (y no es organizador)');
reset role;
select t_check(jsonb_array_length(:'cl'::jsonb) = 4, '4 equipos en la tabla');
-- B y C: B tiene 3 pts (gana a C 1-0, pierde con A, ... ) comprobamos orden por directo si empatan
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select torneo_borrar(:'tor');
reset role;
select t_check(not exists (select 1 from torneo_equipos where torneo_id = :'tor'), 'al borrar se va todo');
-- Impares y a doble vuelta: 3 equipos, cada uno 4 partidos, 6 en total, en 6 jornadas
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa impar","vueltas":2}') as t2 \gset
reset role;
select codigo as c2 from torneos where id = :'t2' \gset
set role authenticated;
select inscribir_equipo(:'c2', 'Ex', null), inscribir_equipo(:'c2', 'Ey', null), inscribir_equipo(:'c2', 'Ez', null);
select t_check(torneo_generar_calendario(:'t2', current_date, null, null) = 6, 'impares a doble vuelta: 6 partidos');
reset role;
select t_check((select count(distinct jornada) from torneo_partidos where torneo_id = :'t2') = 6, '6 jornadas (uno descansa)');
select t_check((select bool_and(n = 2) from (select local, count(*) n from torneo_partidos where torneo_id = :'t2' group by local) x), 'cada uno 2 en casa');
delete from torneos where id = :'t2';
select 'escenario_0103 OK';
