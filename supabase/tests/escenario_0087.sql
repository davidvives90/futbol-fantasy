-- 0087 · Reparto «invitados pagan tarifa, el resto entre fijos», lo que falta entre los fijos y bote sin negativos
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select l.id as lg, m.perfil_id as adm from ligas l join miembros m on m.liga_id = l.id and m.rol = 'admin' and m.estado = 'activo'
 where m.perfil_id is not null
 order by (select count(*) from miembros x where x.liga_id = l.id and x.estado = 'activo') desc limit 1 \gset
-- Cuatro miembros: tres fijos y un reserva
select id as f1 from miembros where liga_id = :'lg' and estado = 'activo' order by unido_en, id limit 1 \gset
select id as f2 from miembros where liga_id = :'lg' and estado = 'activo' order by unido_en, id offset 1 limit 1 \gset
select id as f3 from miembros where liga_id = :'lg' and estado = 'activo' order by unido_en, id offset 2 limit 1 \gset
select id as r1 from miembros where liga_id = :'lg' and estado = 'activo' order by unido_en, id offset 3 limit 1 \gset
update miembros set rango = 'reserva' where liga_id = :'lg' and estado = 'activo';
update miembros set rango = 'fijo' where id in (:'f1', :'f2', :'f3');
update ligas set precio_invitado = 5, redondeo = 0 where id = :'lg';
delete from bote_movimientos where liga_id = :'lg';

select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
-- Dos partidos de 40 €: el reserva viene a los dos, f3 solo al primero
select caja_partido_extra(:'lg', '2022-05-02', 40, null, array[:'f1', :'f2', :'f3', :'r1']::uuid[]) \gset
select caja_partido_extra(:'lg', '2022-05-09', 40, null, array[:'f1', :'f2', :'r1']::uuid[]) \gset
select caja_config_mes(:'lg', '2022-05-01', 'fijos_iguales', null);
select caja_mes(:'lg', '2022-05-01') as r \gset
select t_check((select (x ->> 'total')::numeric from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x where x ->> 'miembro_id' = :'r1') = 10, 'Reserva: 5 € por partido');
select t_check((:'r'::jsonb -> 'explicacion' ->> 'resto')::numeric = 70, 'Resto 70 €');
select t_check((select (x ->> 'total')::numeric from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x where x ->> 'miembro_id' = :'f3') = 23.33
            or (select (x ->> 'total')::numeric from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x where x ->> 'miembro_id' = :'f3') = 23.34,
               'Fijos a partes iguales aunque f3 jugara menos');
select t_check((select sum((x ->> 'total')::numeric) from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x) = 80, 'Suma el coste');
-- Según partidos: f1 y f2 jugaron 2, f3 uno → 28/28/14
select caja_config_mes(:'lg', '2022-05-01', 'fijos_partidos', null);
select caja_mes(:'lg', '2022-05-01') as r \gset
select t_check((select (x ->> 'total')::numeric from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x where x ->> 'miembro_id' = :'f3') = 14, 'Fijos según partidos');
-- El reserva paga 4 a mano: faltan 6 → entre los fijos
select caja_config_mes(:'lg', '2022-05-01', 'fijos_iguales', null);
select caja_ajuste(:'lg', '2022-05-01', :'r1', 4, 'Descuento');
select caja_mes(:'lg', '2022-05-01') as r \gset
select t_check((:'r'::jsonb ->> 'faltante_repartido')::numeric = 6, 'Faltan 6 € y se reparten');
select t_check((select sum((x ->> 'total')::numeric) from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x) = 80, 'Sigue sumando el coste');
select caja_aplicar_mes(:'lg', '2022-05-01');
reset role;
select t_check(_bote_saldo(:'lg') = 0, 'El bote queda a cero');
-- Sin repartir lo que falta: el bote quedaría en negativo y hay que confirmarlo
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select caja_config_mes(:'lg', '2022-05-01', 'fijos_iguales', null, null, false);
select t_debe_fallar($$select caja_aplicar_mes('$$ || :'lg' || $$', '2022-05-01')$$, 'sin confirmar no deja el bote en negativo');
select caja_aplicar_mes(:'lg', '2022-05-01', true);
reset role;
select t_check(_bote_saldo(:'lg') = -6, 'Confirmado: bote en -6');
-- Gastar del bote sin saldo también pide confirmación
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select t_debe_fallar($$select bote_aportar('$$ || :'lg' || $$', -10, 'Petos')$$, 'un gasto sin saldo pide confirmación');
-- Los partidos de la caja salen en la asistencia
select historial_asistencia(:'lg', 1000) as h \gset
select t_check((select (x ->> 'total_jugados')::int from jsonb_array_elements(:'h'::jsonb -> 'miembros') x where x ->> 'miembro_id' = :'r1') >= 2, 'La asistencia cuenta los partidos de la caja');
reset role;
select 'escenario_0087 OK';
