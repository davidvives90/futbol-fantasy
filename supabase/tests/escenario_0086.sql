-- 0086 · Eliminar una liga
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select l.id as lg, l.nombre as nom,
       (select perfil_id from miembros where liga_id = l.id and rol = 'admin' and estado = 'activo' and perfil_id is not null limit 1) as adm,
       (select perfil_id from miembros where liga_id = l.id and rol = 'jugador' and estado = 'activo' and perfil_id is not null limit 1) as jug
  from ligas l order by (select count(*) from partidos p where p.liga_id = l.id) desc limit 1 \gset
select t_check((select count(*) from partidos where liga_id = :'lg') > 0, 'la liga tiene partidos');
-- Un jugador no puede
select set_config('request.jwt.claim.sub', :'jug', false);
set role authenticated;
select t_debe_fallar($$select eliminar_liga('$$ || :'lg' || $$', '$$ || replace(:'nom', '''', '''''') || $$')$$, 'un jugador no puede eliminarla');
select t_debe_fallar($$select resumen_eliminar_liga('$$ || :'lg' || $$')$$, 'un jugador no ve el resumen');
-- Ni borrando directamente la fila
delete from ligas where id = :'lg';
reset role;
select t_check(exists (select 1 from ligas where id = :'lg'), 'el delete directo no hace nada');
-- El admin: primero el resumen, luego con el nombre exacto
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select t_check((resumen_eliminar_liga(:'lg') ->> 'partidos')::int > 0, 'el resumen cuenta los partidos');
select t_debe_fallar($$select eliminar_liga('$$ || :'lg' || $$', 'otro nombre')$$, 'con otro nombre no se elimina');
select eliminar_liga(:'lg', '  ' || upper(:'nom') || ' ');
reset role;
select t_check(not exists (select 1 from ligas where id = :'lg'), 'la liga ya no existe');
select t_check(not exists (select 1 from partidos where liga_id = :'lg'), 'ni sus partidos');
select t_check(not exists (select 1 from miembros where liga_id = :'lg'), 'ni sus miembros');
select t_check(exists (select 1 from auditoria_master where accion = 'eliminar_liga' and detalle ->> 'liga_id' = :'lg'), 'queda constancia');
select 'escenario_0086 OK';
