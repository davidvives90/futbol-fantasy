-- 0073 · Actividad real de los usuarios
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select id as yo from perfiles limit 1 \gset
select set_config('request.jwt.claim.sub', :'yo', false);
set role authenticated;
select marcar_actividad();
select marcar_actividad();
reset role;
select t_check((select count(*) from actividad_dias where perfil_id = :'yo') = 1, 'Actividad: una fila por día');
select t_check((select ultima_actividad is not null from perfiles where id = :'yo'), 'Actividad: última actividad guardada');
