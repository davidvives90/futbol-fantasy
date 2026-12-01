-- 0071 · Química, gala, «¿Se juega?» y publicidad
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select pa.liga_id as lg from partidos pa join puntos_fantasy pf on pf.partido_id = pa.id where pa.estado = 'cerrado'
 group by pa.liga_id order by count(*) desc limit 1 \gset
select m.perfil_id as yo, m.id as mm from miembros m join puntos_fantasy pf on pf.miembro_id = m.id
 where m.liga_id = :'lg' and m.perfil_id is not null group by m.perfil_id, m.id order by count(*) desc limit 1 \gset
select set_config('request.jwt.claim.sub', :'yo', false);
set role authenticated;
select quimica_jugador(:'mm') as q \gset
select t_check((:'q'::jsonb ? 'companeros') and (:'q'::jsonb ? 'rivales'), 'Química del jugador');
select quimica_liga(:'lg') as ql \gset
select t_check(jsonb_typeof(:'ql'::jsonb) = 'array', 'Mejores parejas');
reset role;
select coalesce((select id::text from temporadas_cerradas where liga_id = :'lg' order by hasta desc limit 1), '') as tc \gset
set role authenticated;
select gala_temporada(:'lg', nullif(:'tc', '')::uuid) as g \gset
select t_check(jsonb_array_length(:'g'::jsonb -> 'premios') >= 1, 'Gala con premios');
select t_check((:'g'::jsonb -> 'yo' ->> 'partidos')::int >= 1, 'Gala: tu temporada');
select t_debe_fallar($$select master_guardar_publicidad('{"activa":false}'::jsonb)$$, 'Publicidad: solo máster');
select t_check((config_app_publica() -> 'publicidad' ->> 'activa')::boolean, 'Publicidad pública');
reset role;
-- ¿Se juega?
insert into partidos (liga_id, fecha_hora, plazas, coste_total, estado) values (:'lg', now() + interval '2 days', 10, 0, 'abierto') returning id as pj \gset
set role authenticated;
select votar_se_juega(:'pj', false) as v \gset
select t_check((:'v'::jsonb ->> 'no')::int = 1, 'Voto «no se juega»');
select votar_se_juega(:'pj', true) as v2 \gset
select t_check((:'v2'::jsonb ->> 'si')::int = 1 and (:'v2'::jsonb ->> 'no')::int = 0, 'Cambiar el voto');
reset role;
delete from partidos where id = :'pj';
