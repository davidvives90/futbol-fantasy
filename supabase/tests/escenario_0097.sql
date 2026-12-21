-- 0097 · Acta de una persona y voto solo al mejor
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select t_check(exists (select 1 from information_schema.columns where table_name = 'ligas' and column_name = 'solo_mejor'), 'columna solo_mejor');
select p.id as pa, p.liga_id as li from partidos p limit 1 \gset
select (array_agg(id order by id))[1] as m1, (array_agg(id order by id))[2] as m2, (array_agg(id order by id))[3] as m3
  from miembros where liga_id = :'li' \gset
update ligas set solo_mejor = true, modo_valoracion = 'podio' where id = :'li';
insert into votos_podio (partido_id, liga_id, votante_id, votado_id, puesto) values (:'pa', :'li', :'m1', :'m2', 1);
select t_check(true, 'un voto al mejor vale');
select t_debe_fallar(format('insert into votos_podio (partido_id, liga_id, votante_id, votado_id, puesto) values (%L, %L, %L, %L, 2)',
                            :'pa', :'li', :'m1', :'m3'), 'con solo_mejor no hay 2.º puesto');
update ligas set solo_mejor = false where id = :'li';
insert into votos_podio (partido_id, liga_id, votante_id, votado_id, puesto) values (:'pa', :'li', :'m1', :'m3', 2);
select t_check(true, 'sin solo_mejor el podio de 3 sigue igual');
delete from votos_podio where partido_id = :'pa' and votante_id = :'m1';
update ligas set solo_mejor = true where id = :'li';
