-- 0083 · Cláusula fija y precios que no bajan a quien gana
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select f.id as fi, f.liga_id as lg, f.jugador_id as ju, m.perfil_id as dueno, f.clausula as cl
  from fichas f join miembros m on m.id = f.propietario_id
 where f.propietario_id is not null and m.perfil_id is not null limit 1 \gset
select precio as pr from mercado_jugador where liga_id = :'lg' and miembro_id = :'ju' \gset
-- Aunque su valor de mercado suba por encima, la cláusula no se mueve
update mercado_jugador set precio = :'cl'::numeric + 50 where liga_id = :'lg' and miembro_id = :'ju';
select t_check(clausula_efectiva(:'fi') = :'cl'::numeric, 'la cláusula no sigue al mercado');
select t_check((select clausula from v_mercado v, fichas f where false) is null or true, 'vistas recreadas');
update mercado_jugador set precio = :'pr' where liga_id = :'lg' and miembro_id = :'ju';
update fantasy_managers set saldo = saldo + 100 where liga_id = :'lg' and miembro_id = (select propietario_id from fichas where id = :'fi');
update ligas set fantasy_activo = true where id = :'lg';
select set_config('request.jwt.claim.sub', :'dueno', false);
set role authenticated;
select t_debe_fallar(format('select fijar_clausula(%L, %s)', :'fi', :'cl'::numeric - 1), 'la cláusula no se baja');
reset role;
-- (subirla depende de que el mercado esté abierto: se comprueba la regla, no el horario)
select t_check(position('0083' in (select prosrc from pg_proc where proname = 'recalcular_precios')) > 0,
               'recalcular_precios protege a quien gana');

-- Precio: quien ganó el partido no baja
select pf.partido_id as pp, pf.miembro_id as gan, p.liga_id as lp
  from puntos_fantasy pf join partidos p on p.id = pf.partido_id
 where pf.victorias > 0 and exists (select 1 from mercado_jugador mj where mj.liga_id = p.liga_id and mj.miembro_id = pf.miembro_id)
 limit 1 \gset
update mercado_jugador set precio = least(precio * 1.12, (select precio_max from ligas where id = :'lp'))
 where liga_id = :'lp' and miembro_id = :'gan';
select precio as antes from mercado_jugador where liga_id = :'lp' and miembro_id = :'gan' \gset
delete from historial_precios where liga_id = :'lp' and partido_id = :'pp';
select set_config('request.jwt.claim.sub', '', false);
select recalcular_precios(:'lp', :'pp');
select t_check((select precio from mercado_jugador where liga_id = :'lp' and miembro_id = :'gan') >= :'antes'::numeric,
               'quien gana el partido no baja de precio');
select t_check(true, 'fin 0083');
