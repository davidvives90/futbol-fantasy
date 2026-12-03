-- 0091 · Quién cubre la plaza de un fijo de baja, y nunca más fijos que plazas
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select l.id as lg, m.perfil_id as adm from ligas l join miembros m on m.liga_id = l.id and m.rol = 'admin' and m.estado = 'activo'
 where m.perfil_id is not null
 order by (select count(*) from miembros x where x.liga_id = l.id and x.estado = 'activo') desc limit 1 \gset
select id as fa from miembros where liga_id = :'lg' and estado = 'activo' order by unido_en, id limit 1 \gset
select id as sb from miembros where liga_id = :'lg' and estado = 'activo' order by unido_en, id offset 1 limit 1 \gset
select id as rc from miembros where liga_id = :'lg' and estado = 'activo' order by unido_en, id offset 2 limit 1 \gset
update miembros set rango = 'reserva' where liga_id = :'lg' and estado = 'activo';
update miembros set rango = 'fijo' where id = :'fa';
update ligas set plazas_fijas = 1 where id = :'lg';
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
-- Una plaza de fijo y ya está ocupada: no se puede hacer fijo a otro
select t_debe_fallar($$select cambiar_rango('$$ || :'rc' || $$', 'fijo')$$, 'no más fijos que plazas');
-- Baja del fijo y quién le cubre
select registrar_ausencia(:'fa', current_date, current_date + 20, 'lesion') as au \gset
select sustituto_baja(:'au', :'sb');
reset role;
select t_check(actua_de_fijo(:'sb', now() + interval '3 days'), 'el sustituto actúa de fijo durante la baja');
select t_check(not actua_de_fijo(:'sb', now() + interval '40 days'), 'y deja de hacerlo al acabar');
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select t_debe_fallar($$select sustituto_baja('$$ || :'au' || $$', '$$ || :'fa' || $$')$$, 'no puede cubrirse a sí mismo');
select sustituto_baja(:'au', null);
reset role;
select t_check(not actua_de_fijo(:'sb', now() + interval '3 days'), 'quitar el sustituto');
select 'escenario_0091 OK';
