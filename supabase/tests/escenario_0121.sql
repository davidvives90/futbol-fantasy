-- 0121 · Permisos y perfil privado
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select t_check(not exists (select 1 from information_schema.role_table_grants g join pg_class c on c.relname = g.table_name and c.relkind = 'v'
  where g.table_schema = 'public' and g.grantee in ('anon', 'authenticated') and g.privilege_type <> 'SELECT'), 'las vistas son solo de lectura');
select t_check(not exists (select 1 from information_schema.role_table_grants where table_schema = 'public'
  and grantee in ('anon', 'authenticated') and privilege_type in ('TRUNCATE', 'TRIGGER')), 'nadie puede vaciar tablas');
select t_check((select string_agg(distinct p.proname, ',' order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.prosecdef and p.proname not like 't\_%' and has_function_privilege('anon', p.oid, 'execute'))
  = 'config_app_publica,invitacion_info,invitacion_publica,liga_publica,torneo_publico', 'sin sesión, solo lo público');
select m.liga_id as li, m.perfil_id as yo from miembros m where m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo'
   and exists (select 1 from partidos p where p.liga_id = m.liga_id) order by m.id limit 1 \gset
select id as pa from partidos where liga_id = :'li' limit 1 \gset
select m.perfil_id as otro from miembros m where m.liga_id = :'li' and m.perfil_id <> :'yo' and m.estado = 'activo' order by m.id limit 1 \gset
select p.id as fu from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) order by p.id limit 1 \gset
update ligas set ciudad = 'Palma', visibilidad = 'publica' where id = :'li';
select set_config('request.jwt.claim.sub', :'yo', false);
set role authenticated;
select t_debe_fallar(format('delete from v_progreso_post_partido where partido_id = %L', :'pa'), 'un jugador no borra partidos por la vista');
select t_debe_fallar(format('update v_progreso_post_partido set votacion_cierra = now() where partido_id = %L', :'pa'), 'ni los cambia');
select t_check(exists (select 1 from ligas where id = :'li'), 'un miembro ve su liga');
select guardar_mi_perfil('{"nombre":"Yo Mismo","telefono":"600111222","fecha_nacimiento":"1990-01-01","dorsal":7,"id":"00000000-0000-0000-0000-000000000000"}');
select t_check(mi_perfil() ->> 'telefono' = '600111222' and (mi_perfil() ->> 'dorsal')::int = 7, 'guardo y leo mi perfil');
select t_check((select edad from perfiles where id = :'yo') = extract(year from age((now() at time zone 'Europe/Madrid')::date, '1990-01-01')), 'y la edad sale sola');
reset role;
select set_config('request.jwt.claim.sub', :'fu', false);
set role authenticated;
select t_check(not exists (select 1 from ligas where id = :'li'), 'de una liga abierta, la gente de fuera no lee la fila (Bizum, código)');
select t_check(jsonb_typeof(mis_solicitudes()) = 'array', 'mis solicitudes');
reset role;
begin;
\ir ../pendientes/perfil_privado_cierre.sql
select set_config('request.jwt.claim.sub', :'yo', false);
set local role authenticated;
select t_debe_fallar(format('select telefono from perfiles where id = %L', :'otro'), 'cierre: no se lee el teléfono de otro');
select t_check((select count(nombre) + count(edad) * 0 from perfiles where id = :'otro') = 1, 'cierre: sí el nombre y la edad');
select t_check(mi_perfil() ->> 'telefono' = '600111222', 'cierre: el mío sí');
select guardar_mi_perfil(mi_perfil() || '{"dorsal":8}');
rollback;
