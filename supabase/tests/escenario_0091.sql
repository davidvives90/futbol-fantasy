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
-- 0092 · Tarjetas: doble amarilla = roja y sanción
reset role;
select p.id as pt from partidos p where p.liga_id = :'lg' order by p.fecha_hora limit 1 \gset
update ligas set tarjetas_activas = true, sancion_roja = 10 where id = :'lg';
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select poner_tarjetas(:'pt', :'sb', 2, false);
reset role;
select t_check((select roja from partido_tarjetas where partido_id = :'pt' and miembro_id = :'sb'), 'doble amarilla es roja');
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select t_check(coalesce((sanciones_liga(:'lg') ->> :'sb')::int, 0) > 0 or (select count(*) from partidos q, partidos p where p.id = :'pt' and q.liga_id = :'lg' and q.fecha_hora > p.fecha_hora and q.estado in ('jugado','post_partido','en_revision','cerrado')) >= 10, 'queda sancionado');
select poner_tarjetas(:'pt', :'sb', 0, false);
select t_check(sanciones_liga(:'lg') ->> :'sb' is null, 'sin tarjetas, sin sanción');
reset role;
select 'escenario_0092 OK';
-- 0093 · Un móvil y un navegador por cuenta
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select t_check(registrar_actividad('movil-uno-1234', 'android', 'Móvil 1') = 'ok', 'primer móvil');
select t_check(registrar_actividad('web-uno-12345', 'web', 'Chrome') = 'ok', 'y la web a la vez');
select t_check(registrar_actividad('movil-dos-1234', 'android', 'Móvil 2') = 'ok', 'segundo móvil');
select t_check(registrar_actividad('movil-uno-1234', 'android', 'Móvil 1') = 'cerrada', 'el primero queda cerrado');
select t_check(registrar_actividad('web-uno-12345', 'web', 'Chrome') = 'ok', 'la web sigue');
select t_check(dispositivo_entrar('movil-uno-1234', 'android', 'Móvil 1') = 'ok', 'al volver a entrar, vuelve a ser el activo');
select t_check(registrar_actividad('movil-dos-1234', 'android', 'Móvil 2') = 'cerrada', 'y el otro se cierra');
reset role;
select 'escenario_0093 OK';
-- 0094 · Con los equipos hechos, quien entra va al equipo con menos jugadores
reset role;
select p.id as pe, m.perfil_id as ape from partidos p join miembros m on m.liga_id = p.liga_id and m.rol = 'admin' and m.estado = 'activo' and m.perfil_id is not null
 where p.estado = 'equipos_hechos' and p.num_equipos = 2 order by p.id, m.id limit 1 \gset
select set_config('request.jwt.claim.sub', :'ape', false);
select c.miembro_id as cm from convocatorias c where c.partido_id = :'pe' and c.equipo is not null order by c.miembro_id limit 1 \gset
update convocatorias set equipo = null, estado = 'baja' where partido_id = :'pe' and miembro_id = :'cm';
update convocatorias set estado = 'confirmado' where partido_id = :'pe' and miembro_id = :'cm';
select t_check((select equipo is not null or estado = 'espera' from convocatorias where partido_id = :'pe' and miembro_id = :'cm'), 'vuelve con equipo (o a la espera si no cabe)');
select 'escenario_0094 OK';
