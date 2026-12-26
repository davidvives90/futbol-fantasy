-- 0126 · Subastas en un aviso al día
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
begin;
select m.perfil_id as yo, m.liga_id as l1 from miembros m where m.perfil_id is not null and m.estado = 'activo' order by m.id limit 1 \gset
select id as l2 from ligas where id <> :'l1' order by id limit 1 \gset
update ligas set nombre = 'Liga A', avisos_humor = false where id = :'l1';
update ligas set nombre = 'Liga B' where id = :'l2';
delete from notificaciones where true;
update perfiles set avisos_prefs = '{}', idioma = 'es' where id = :'yo';
select t_check(notificar(array[:'yo', :'yo']::uuid[], :'l1', 'subasta', '🔨 Subasta vendida', 'Toni vendido por 46.00 M', '/fantasy') = 1, 'cuenta una persona');
select t_check((select titulo = '🔨 Subasta vendida' and cuerpo = 'Liga A: Toni vendido por 46.00 M' and push_estado = 'pendiente' from notificaciones where perfil_id = :'yo'), 'el primero del día suena y dice la liga');
update notificaciones set push_estado = 'enviada', leida = true;
select notificar(array[:'yo']::uuid[], :'l2', 'subasta', '🔨 Nueva subasta', '5 jugadores salen a subasta. ¡Puja antes de que cierren!', '/fantasy');
select notificar(array[:'yo']::uuid[], :'l2', 'subasta', '🔨 Nueva subasta', '5 jugadores salen a subasta. ¡Puja antes de que cierren!', '/fantasy');
select t_check((select count(*) = 1 and min(titulo) = '🔨 Subastas de hoy' and min(cuerpo) = E'Liga A: Toni vendido por 46.00 M\nLiga B: 5 jugadores salen a subasta'
  and min(push_estado) = 'enviada' and not bool_or(leida) from notificaciones where perfil_id = :'yo'), 'los demás se suman sin sonar ni repetirse');
select notificar(array[:'yo']::uuid[], :'l2', 'subasta', '🔨 Te han superado', 'Han pujado 50 M por Toni', '/fantasy');
select t_check((select push_estado = 'pendiente' and titulo = '🔨 Te han superado' from notificaciones where perfil_id = :'yo' and tipo = 'subasta_superada'), 'que te superen avisa al momento');
select t_check(categoria_aviso('subasta_superada') = 'fantasy', 'y sigue en Fantasy');
-- Al día siguiente empieza otro, y en su idioma
update notificaciones set creado_en = now() - interval '1 day';
update perfiles set idioma = 'en' where id = :'yo';
select notificar(array[:'yo']::uuid[], :'l1', 'subasta', '🔨 Subasta vendida', 'Toni vendido por 46.00 M', '/fantasy');
select notificar(array[:'yo']::uuid[], :'l1', 'subasta', '🔨 Subasta sin pujas', 'Marc sigue en tu equipo', '/fantasy');
select t_check((select count(*) from notificaciones where perfil_id = :'yo' and tipo = 'subasta') = 2, 'otro día, otro aviso');
select titulo, cuerpo from notificaciones where perfil_id = :'yo' and tipo = 'subasta' order by creado_en desc limit 1;
select t_check(exists (select 1 from notificaciones where perfil_id = :'yo' and titulo = '🔨 Today''s auctions' and cuerpo not like '%vendido%'), 'en inglés');
rollback;
