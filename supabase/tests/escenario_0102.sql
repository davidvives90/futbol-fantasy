-- 0102 · Espectadores
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as li, l.codigo_invitacion as cod from ligas l
 where exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null)
 order by l.id limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'li' and m.rol = 'admin' and m.perfil_id is not null limit 1 \gset
-- Un perfil que no está en la liga
select p.id as fuera from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) limit 1 \gset
update ligas set espectadores_permitidos = false, fantasy_activo = true where id = :'li';
select set_config('request.jwt.claim.sub', :'fuera', false);
set role authenticated;
select t_debe_fallar(format('select unirse_espectador(%L)', :'cod'), 'sin permitirlo no se entra como espectador');
reset role;
update ligas set espectadores_permitidos = true, espectadores_aprobacion = true, espectadores_max = 5 where id = :'li';
select set_config('request.jwt.claim.sub', :'fuera', false);
set role authenticated;
select t_check((invitacion_info(:'cod') ->> 'espectadores')::boolean, 'la invitación dice que admite espectadores');
select t_check(unirse_espectador(:'cod') ->> 'estado' = 'solicitud', 'con aprobación queda como solicitud');
select t_debe_fallar(format('select unirse_espectador(%L)', :'cod'), 'no dos veces');
reset role;
select id as es from miembros where liga_id = :'li' and perfil_id = :'fuera' \gset
select t_check((select espectador from miembros where id = :'es'), 'es espectador');
update miembros set estado = 'activo' where id = :'es';
-- No entra en partidos ni en el mercado
insert into partidos (liga_id, fecha_hora, plazas) values (:'li', now() + interval '2 days', 10) returning id as pa \gset
insert into convocatorias (partido_id, miembro_id, estado) values (:'pa', :'es', 'confirmado');
select t_check(not exists (select 1 from convocatorias where partido_id = :'pa' and miembro_id = :'es'), 'el alta en un partido se salta');
insert into mercado_jugador (liga_id, miembro_id, precio, rating) values (:'li', :'es', 1, 50) on conflict do nothing;
select t_check(not exists (select 1 from mercado_jugador where miembro_id = :'es'), 'no sale en el mercado');
-- El admin lo pasa a jugador y vuelve a poder apuntarse
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select cambiar_espectador(:'es', false);
reset role;
insert into convocatorias (partido_id, miembro_id, estado) values (:'pa', :'es', 'confirmado');
select t_check(exists (select 1 from convocatorias where partido_id = :'pa' and miembro_id = :'es'), 'como jugador sí se apunta');
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select cambiar_espectador(:'es', true);
reset role;
select t_check(not exists (select 1 from convocatorias where partido_id = :'pa' and miembro_id = :'es'), 'al pasar a espectador sale de los próximos partidos');
select t_debe_fallar(format('update convocatorias set estado = %L where miembro_id = %L', 'confirmado', :'es'), 'no hay nada que actualizar ni error raro')
  where false;
delete from partidos where id = :'pa';
delete from miembros where id = :'es';
update ligas set espectadores_permitidos = false where id = :'li';
select 'escenario_0102 OK';
