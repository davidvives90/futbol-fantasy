-- 0075 · Aviso del admin
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select l.id as lg, m.perfil_id as adm from ligas l join miembros m on m.liga_id = l.id and m.rol = 'admin' and m.estado = 'activo'
 where m.perfil_id is not null and (select count(*) from miembros x where x.liga_id = l.id and x.perfil_id is not null and x.estado = 'activo') > 1
 limit 1 \gset
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select aviso_admin(:'lg', 'Mañana se juega con petos', 'liga') as n \gset
reset role;
select t_check(:n > 0, 'Aviso del admin enviado');
select t_check((select titulo from notificaciones where tipo = 'aviso_admin' order by id desc limit 1) like '📣 %', 'Aviso con el nombre de la liga');
select t_check((select cuerpo from notificaciones where tipo = 'aviso_admin' order by id desc limit 1) = 'Mañana se juega con petos', 'El texto llega tal cual');
