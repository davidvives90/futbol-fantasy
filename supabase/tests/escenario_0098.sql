-- 0098 · Apertura aleatoria en las 3 horas siguientes al partido anterior
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as li from ligas l limit 1 \gset
update ligas set modo_convocatoria = 'apertura', apertura_aleatoria = true, duracion_partido_min = 60 where id = :'li';
insert into partidos (liga_id, fecha_hora, plazas) values (:'li', now() - interval '61 minutes', 10) returning id as p1 \gset
insert into partidos (liga_id, fecha_hora, plazas) values (:'li', now() + interval '7 days', 10) returning id as p2 \gset
select t_check(_desfase_apertura(:'p2') between 0 and 179, 'desfase entre 0 y 179 min');
select t_check(_desfase_apertura(:'p2') = _desfase_apertura(:'p2'), 'desfase estable');
select max(fecha_hora) + interval '60 minutes' as ini from partidos
 where liga_id = :'li' and fecha_hora < (select fecha_hora from partidos where id = :'p2') and estado <> 'cancelado' \gset
select t_check(_base_convocatoria(:'p2') >= :'ini'::timestamptz and _base_convocatoria(:'p2') < :'ini'::timestamptz + interval '180 minutes', 'se abre dentro de la ventana');
-- Lo visible: el final de la ventana (fin del anterior + 3 h), nunca la hora exacta
select t_check(_abre_visible(:'p2', now() + interval '1 minute')
               = now() + interval '1 minute' + make_interval(mins => 180 - _desfase_apertura(:'p2')), 'visible = final de ventana');
select t_check(_abre_visible(:'p2', now() - interval '1 minute') is null, 'ya abierta → null');
select t_check(not has_function_privilege('authenticated', 'convocatoria_abre_para(uuid, uuid)', 'execute'), 'hora exacta oculta');
select t_check(has_function_privilege('authenticated', 'convocatoria_abierta(uuid)', 'execute'), 'se puede preguntar si está abierta');
update ligas set apertura_aleatoria = false where id = :'li';
select t_check(_base_convocatoria(:'p2') = :'ini'::timestamptz
               + make_interval(hours => (select horas_apertura_convocatoria from ligas where id = :'li')), 'sin aleatoria, como antes');
delete from partidos where id in (:'p1', :'p2');
update ligas set apertura_aleatoria = true where id = :'li';
