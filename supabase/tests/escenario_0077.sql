-- 0077 · Clausulazo: aviso a quien se lo hacen, diciendo quién
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select m.liga_id as lg, m.id as b from miembros m where cardinality(perfiles_de_miembros(array[m.id])) = 1
   and (select count(*) from miembros x where x.liga_id = m.liga_id) >= 3 limit 1 \gset
select id as a from miembros where liga_id = :'lg' and id <> :'b' order by unido_en limit 1 \gset
select id as j from miembros where liga_id = :'lg' and id not in (:'a', :'b') order by unido_en limit 1 \gset
insert into transacciones_fantasy (liga_id, manager_id, jugador_id, tipo, importe, saldo_despues)
values (:'lg', :'a', :'j', 'clausula_pagada', -12.5, 0);
insert into transacciones_fantasy (liga_id, manager_id, jugador_id, tipo, importe, saldo_despues)
values (:'lg', :'b', :'j', 'clausula_cobrada', 12.5, 0);
select t_check((select titulo from notificaciones where tipo = 'clausulazo' order by id desc limit 1) like '💥%', 'Clausulazo: título');
select t_check((select cuerpo from notificaciones where tipo = 'clausulazo' order by id desc limit 1) like nombre_miembro(:'a') || ' te ha quitado a%', 'Clausulazo: dice quién');
select t_check(categoria_aviso('clausulazo') = 'fantasy', 'Clausulazo en la categoría Fantasy');
delete from transacciones_fantasy where liga_id = :'lg' and jugador_id = :'j' and importe in (-12.5, 12.5) and saldo_despues = 0;
