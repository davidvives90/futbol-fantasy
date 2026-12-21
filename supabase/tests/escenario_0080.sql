-- 0080 · Caja por meses: hoja del mes, meses especiales y cuadre
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select l.id as lg, m.perfil_id as adm from ligas l join miembros m on m.liga_id = l.id and m.rol = 'admin' and m.estado = 'activo'
 where m.perfil_id is not null and (select count(*) from miembros x where x.liga_id = l.id) >= 3
 order by l.id limit 1 \gset
select id as m1 from miembros where liga_id = :'lg' order by unido_en, id limit 1 \gset
select id as m2 from miembros where liga_id = :'lg' order by unido_en, id offset 1 limit 1 \gset
select id as m3 from miembros where liga_id = :'lg' order by unido_en, id offset 2 limit 1 \gset
select modo_cobro as modo_antes, redondeo as red_antes from ligas where id = :'lg' \gset
update ligas set modo_cobro = 'por_partido', redondeo = 0 where id = :'lg';

select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
-- Un mes de antes de usar la app: dos partidos apuntados solo para la caja
select caja_partido_extra(:'lg', '2023-03-05', 30, 'Pista 1', array[:'m1', :'m2', :'m3']::uuid[]) as px1 \gset
select caja_partido_extra(:'lg', '2023-03-12', 20, null, array[:'m1', :'m2']::uuid[]) as px2 \gset
select caja_mes(:'lg', '2023-03-01') as r \gset
select t_check((:'r'::jsonb ->> 'coste')::numeric = 50, 'Coste del mes = suma de los partidos');
select t_check((select (x ->> 'total')::numeric from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x where x ->> 'miembro_id' = :'m1') = 20, 'Por partido: 10 + 10');
select t_check((select (x ->> 'total')::numeric from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x where x ->> 'miembro_id' = :'m3') = 10, 'Solo uno: 10');

-- Recaudación especial: balón de 30 € entre los que jugaron
select caja_extra(:'lg', '2023-03-01', 'Balón', 30, 'jugadores') as ex \gset
-- Y el total de m3 puesto a mano
select caja_ajuste(:'lg', '2023-03-20', :'m3', 5, 'Le invitamos');
-- (0087) Aquí se prueba que lo perdonado lo pone el bote: sin repartir lo que falta entre los fijos
select caja_config_mes(:'lg', '2023-03-01', 'normal', null, null, false);
select caja_mes(:'lg', '2023-03-01') as r \gset
select t_check((select (x ->> 'total')::numeric from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x where x ->> 'miembro_id' = :'m1') = 30, 'Pista + balón');
select t_check((select (x ->> 'total')::numeric from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x where x ->> 'miembro_id' = :'m3') = 5, 'Total a mano');
select t_check((:'r'::jsonb ->> 'pendiente')::numeric > 0, 'Hay cambios sin pasar a las cuentas');

-- Aplicar
select caja_aplicar_mes(:'lg', '2023-03-01', true);
reset role;
select t_check((select count(*) from movimientos where liga_id = :'lg' and mes_caja = '2023-03-01') = 3, 'Un apunte por jugador');
select t_check((select importe from movimientos where liga_id = :'lg' and mes_caja = '2023-03-01' and miembro_id = :'m1') = -30, 'A m1 se le apuntan 30');
select t_check((select importe from bote_movimientos where liga_id = :'lg' and mes_caja = '2023-03-01' and origen = 'recaudacion') = 30, 'El balón, al bote');
select t_check((select importe from bote_movimientos where liga_id = :'lg' and mes_caja = '2023-03-01' and origen = 'cuadre') = -15, 'Lo que se le perdona a m3 lo pone el bote');

-- Volver a aplicar no duplica
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select caja_aplicar_mes(:'lg', '2023-03-01', true);
select caja_mes(:'lg', '2023-03-01') as r \gset
select t_check((:'r'::jsonb ->> 'pendiente')::numeric = 0, 'Tras aplicar, nada pendiente');
reset role;
select t_check((select count(*) from movimientos where liga_id = :'lg' and mes_caja = '2023-03-01') = 3, 'Aplicar dos veces no duplica');

-- Mes especial: a partes iguales con la factura real
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select caja_config_mes(:'lg', '2023-03-01', 'iguales', 60);
select caja_ajuste(:'lg', '2023-03-01', :'m3', null);
select caja_mes(:'lg', '2023-03-01') as r \gset
select t_check((select (x ->> 'pista')::numeric from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x where x ->> 'miembro_id' = :'m3') = 20, 'A partes iguales: 60 entre 3');
-- Según partidos: m1 y m2 jugaron 2, m3 uno → 24/24/12
select caja_config_mes(:'lg', '2023-03-01', 'partidos', 60);
select caja_mes(:'lg', '2023-03-01') as r \gset
select t_check((select (x ->> 'pista')::numeric from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x where x ->> 'miembro_id' = :'m3') = 12, 'Según partidos');
-- Asistencia corregida: m2 no fue al segundo
select caja_asistencia(:'lg', :'px2', :'m2', false);
select caja_mes(:'lg', '2023-03-01') as r \gset
select t_check((select (x ->> 'partidos')::int from jsonb_array_elements(:'r'::jsonb -> 'jugadores') x where x ->> 'miembro_id' = :'m2') = 1, 'Asistencia corregida');
select t_check(jsonb_array_length(caja_meses_lista(:'lg')) >= 2, 'Lista de meses con el de 2023');
reset role;

-- Un jugador que no es admin no puede tocar nada
select perfil_id as nadm from miembros where liga_id = :'lg' and rol <> 'admin' and perfil_id is not null and estado = 'activo' limit 1 \gset
select set_config('request.jwt.claim.sub', :'nadm', false);
set role authenticated;
do $$ begin
  perform caja_ajuste((select liga_id from miembros where perfil_id = current_setting('request.jwt.claim.sub')::uuid limit 1), '2023-03-01',
                      (select id from miembros limit 1), 1);
  raise exception 'debía fallar';
exception when others then
  if sqlerrm = 'debía fallar' then raise; end if;
end $$;
select t_check(caja_mes(:'lg', '2023-03-01') is not null, 'Los jugadores ven la hoja del mes');
reset role;

-- Limpieza
delete from movimientos where liga_id = :'lg' and mes_caja = '2023-03-01';
delete from bote_movimientos where liga_id = :'lg' and mes_caja = '2023-03-01';
delete from caja_asistencias where liga_id = :'lg';
delete from caja_partidos_extra where liga_id = :'lg';
delete from caja_extras where liga_id = :'lg';
delete from caja_ajustes where liga_id = :'lg';
delete from caja_meses where liga_id = :'lg';
update ligas set modo_cobro = :'modo_antes', redondeo = :'red_antes' where id = :'lg';
select t_check(true, 'fin 0080');
