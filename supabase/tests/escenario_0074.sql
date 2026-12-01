-- 0074 · Coste de la pista con desglose por partido
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select l.id as lg, m.perfil_id as adm from ligas l join miembros m on m.liga_id = l.id and m.rol = 'admin' and m.estado = 'activo'
 where m.perfil_id is not null limit 1 \gset
-- Dos partidos futuros en el mismo mes, sin coste puesto
insert into partidos (liga_id, fecha_hora, plazas, num_equipos, coste_total)
values (:'lg', date_trunc('month', now()) + interval '2 months 3 days 19 hours', 10, 2, 0),
       (:'lg', date_trunc('month', now()) + interval '2 months 10 days 19 hours', 10, 2, 0);
select id as p1 from partidos where liga_id = :'lg' and fecha_hora = date_trunc('month', now()) + interval '2 months 3 days 19 hours' \gset
select id as p2 from partidos where liga_id = :'lg' and fecha_hora = date_trunc('month', now()) + interval '2 months 10 days 19 hours' \gset

-- Por partido: 60 € y 10 € de luz
update ligas set pista_importe = 60, pista_periodo = 'partido', luz_importe = 10 where id = :'lg';
select t_check((select coste_total from partidos where id = :'p1') = 60, 'Coste por partido');

select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select costes_partido(:'p1', true, 5, 'Balones', null);
reset role;
select t_check((select coste_total from partidos where id = :'p1') = 75, 'Luz + extra suman');

-- Al mes: 200 € entre los partidos del mes (los dos nuevos y los que ya hubiera ese mes)
update ligas set pista_periodo = 'mes', pista_importe = 200 where id = :'lg';
select count(*) as n_mes from partidos where liga_id = :'lg' and estado <> 'cancelado'
  and date_trunc('month', fecha_hora at time zone 'Europe/Madrid') = date_trunc('month', (select fecha_hora from partidos where id = :'p2') at time zone 'Europe/Madrid') \gset
select t_check((select coste_total from partidos where id = :'p2') = round(200.0 / :n_mes, 2), 'Mensual repartido entre los partidos del mes');

-- Coste a mano: deja de seguir a la estimación
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select costes_partido(:'p2', false, 0, null, 33);
select t_check((costes_liga(:'lg') -> 'meses') is not null, 'Histórico de costes');
reset role;
update ligas set pista_importe = 300 where id = :'lg';
select t_check((select coste_total from partidos where id = :'p2') = 33, 'El coste a mano se respeta');

-- Publicidad: se guarda
select t_check(true, 'fin 0074');
delete from partidos where id in (:'p1', :'p2');
update ligas set pista_importe = null, luz_importe = null, pista_periodo = 'partido' where id = :'lg';
