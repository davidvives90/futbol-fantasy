-- 0115 · En un torneo solo entran ligas de la app
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as li from ligas l
 where l.deporte = 'futbol' and exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null)
   and (select count(*) from miembros m where m.liga_id = l.id and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador) >= 2
 order by l.nombre limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'li' and m.rol = 'admin' and m.perfil_id is not null order by m.perfil_id limit 1 \gset
select m.perfil_id as j1, m.id as m1 from miembros m where m.liga_id = :'li' and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador order by m.perfil_id limit 1 \gset
select m.perfil_id as j2, m.id as m2 from miembros m where m.liga_id = :'li' and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador order by m.perfil_id offset 1 limit 1 \gset
select p.id as org from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) order by p.id limit 1 \gset
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa Ligas","vueltas":2}') as tor \gset
reset role;
select codigo as cod from torneos where id = :'tor' \gset
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select t_debe_fallar(format('select inscribir_equipo(%L, %L, null)', :'cod', 'Suelto'), 'el administrador de una liga no puede inscribir un equipo suelto');
select inscribir_equipo(:'cod', '', :'li') as eq \gset
select set_config('request.jwt.claim.sub', :'org', false);
select t_debe_fallar(format('select inscribir_equipo(%L, %L, null)', :'cod', 'Suelto'), 'la organización tampoco');
reset role;
select t_check((select count(*) = 1 and bool_and(liga_id = :'li') from torneo_equipos where torneo_id = :'tor'), 'solo está la liga');
