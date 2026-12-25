-- 0119 · Buscar ligas abiertas por nombre o ciudad
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as li from ligas l
 where exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null)
 order by l.nombre limit 1 \gset
select p.id as fu from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) and _puede_buscar(p.id) order by p.id limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'li' and m.rol = 'admin' and m.perfil_id is not null limit 1 \gset
update ligas set nombre = 'Zancadilla Fútbol Club', ciudad = 'Alcalá de Henares', visibilidad = 'publica', deporte = 'futbol' where id = :'li';
select set_config('request.jwt.claim.sub', :'fu', false);
set role authenticated;
select t_check(jsonb_array_length(buscar_ligas_abiertas('zancadilla futbol')) = 1, 'por nombre, sin tildes');
select t_check(jsonb_array_length(buscar_ligas_abiertas('alcala de')) = 1, 'por el principio de la ciudad');
select t_check(jsonb_array_length(buscar_ligas_abiertas('zancadilla', 'baloncesto')) = 0, 'solo de ese deporte');
select t_check(jsonb_array_length(buscar_ligas_abiertas('z')) = 0, 'al menos 2 letras');
select t_check(jsonb_array_length(buscar_ligas_abiertas('%%')) = 0, 'sin comodines');
reset role;
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select t_check(buscar_ligas_abiertas('zancadilla') #>> '{0,mi_estado}' = 'activo', 'la mía sale con «Ya estás»');
reset role;
update ligas set visibilidad = 'privada' where id = :'li';
select set_config('request.jwt.claim.sub', :'fu', false);
set role authenticated;
select t_check(jsonb_array_length(buscar_ligas_abiertas('zancadilla')) = 0, 'las privadas no salen');
reset role;
