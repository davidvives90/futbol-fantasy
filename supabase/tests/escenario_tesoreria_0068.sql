-- 0068 · Tesorería: reglas de reparto, redondeo al bote, tarifa plana, cuota mensual y objetivos del bote
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select p.liga_id as lg from partidos p group by p.liga_id order by count(*) desc limit 1 \gset
select m.perfil_id as adm from miembros m where m.liga_id = :'lg' and m.rol = 'admin' and m.perfil_id is not null limit 1 \gset

create temp table tt_m (g int, id uuid);
select set_config('t.lg', :'lg', false);
create or replace function pg_temp.nuevo_partido(p_liga uuid, p_coste numeric) returns uuid language plpgsql as $$
declare v uuid; r record;
begin
  insert into partidos (liga_id, fecha_hora, plazas, coste_total, estado)
  values (p_liga, now() - interval '2 days', 10, p_coste, 'cerrado') returning id into v;
  alter table convocatorias disable trigger user;
  for r in select * from tt_m loop
    insert into convocatorias (partido_id, miembro_id, estado) values (v, r.id, 'confirmado');
  end loop;
  alter table convocatorias enable trigger user;
  return v;
end $$;
do $$
declare i int; v uuid;
begin
  for i in 1..10 loop
    insert into miembros (liga_id, nombre_provisional, estado, rol, rango)
    values (current_setting('t.lg')::uuid, 'Tes ' || i, 'pendiente_registro', 'jugador',
            (case when i <= 8 then 'fijo' else 'invitado' end)::rango_jugador) returning id into v;
    insert into tt_m values (i, v);
  end loop;
end $$;

-- A) Invitados 5 € + resto entre fijos, redondeo 0,50: campo 60 € → 50/8 = 6,25 → 6,50; al bote 2,00
update ligas set modo_cobro = 'invitados_resto', precio_invitado = 5, redondeo = 0.5 where id = :'lg';
select pg_temp.nuevo_partido(:'lg', 60) as pa \gset
select generar_cargos(:'pa');
select desglose_cobro from partidos where id = :'pa';
select t_check((select count(*) from movimientos where partido_id = :'pa' and importe = -5) = 2, 'A: invitados pagan 5');
select t_check((select count(*) from movimientos where partido_id = :'pa' and importe = -6.5) = 8, 'A: fijos pagan 6,50');
select t_check((select importe from bote_movimientos where partido_id = :'pa') = 2, 'A: 2 € al bote');
select t_check((desglose_cobro ->> 'cuota_exacta')::numeric = 6.25, 'A: cuota exacta 6,25 en el desglose') from partidos where id = :'pa';

-- B) Tarifa plana 6 € para todos: 10 × 6 = 60, campo 50 → 10 € al bote
update ligas set modo_cobro = 'tarifa_plana', tarifa_plana = 6, redondeo = 0 where id = :'lg';
select pg_temp.nuevo_partido(:'lg', 50) as pb \gset
select generar_cargos(:'pb');
select t_check((select count(*) from movimientos where partido_id = :'pb' and importe = -6) = 10, 'B: todos pagan 6');
select t_check((select importe from bote_movimientos where partido_id = :'pb') = 10, 'B: 10 € al bote');
-- B2) Tarifa plana que no llega: campo 70 → el bote pone 10
select pg_temp.nuevo_partido(:'lg', 70) as pb2 \gset
select generar_cargos(:'pb2');
select t_check((select importe from bote_movimientos where partido_id = :'pb2') = -10, 'B2: el bote cubre 10 €');

-- C) Reparto igual exacto: 55 € entre 10 → 5,50 cada uno, nada al bote
update ligas set modo_cobro = 'por_partido', redondeo = 0 where id = :'lg';
select pg_temp.nuevo_partido(:'lg', 55) as pc \gset
select generar_cargos(:'pc');
select t_check((select sum(importe) from movimientos where partido_id = :'pc') = -55, 'C: se cobra exactamente el campo');
select t_check(not exists (select 1 from bote_movimientos where partido_id = :'pc'), 'C: nada al bote');
-- C2) Reparto igual con redondeo a 1 €: 53 / 10 = 5,30 → 6 → 7 € al bote
update ligas set redondeo = 1 where id = :'lg';
select pg_temp.nuevo_partido(:'lg', 53) as pc2 \gset
select generar_cargos(:'pc2');
select t_check((select count(*) from movimientos where partido_id = :'pc2' and importe = -6) = 10, 'C2: redondeo a 6');
select t_check((select importe from bote_movimientos where partido_id = :'pc2') = 7, 'C2: 7 € al bote');

-- D) Cuota mensual: fijos sin cargo por partido; invitados (5 €) íntegros al bote
update ligas set modo_cobro = 'cuota_mensual', cuota_mensual = 20, redondeo = 0 where id = :'lg';
select pg_temp.nuevo_partido(:'lg', 60) as pd \gset
select generar_cargos(:'pd');
select t_check((select count(*) from movimientos where partido_id = :'pd') = 2, 'D: solo pagan los invitados');
select t_check((select importe from bote_movimientos where partido_id = :'pd') = 10, 'D: 10 € de invitados al bote');
-- Repetir no duplica
update partidos set cargos_generados = false where id = :'pd';
select generar_cargos(:'pd');
select t_check((select count(*) from bote_movimientos where partido_id = :'pd') = 1, 'D: el bote no se duplica');

-- Como admin: cuota mensual y objetivos
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select cobrar_cuota_mensual(:'lg', date '2026-11-01');
select t_debe_fallar($$select cobrar_cuota_mensual(current_setting('t.lg')::uuid, date '2026-11-15')$$, 'D: no se cobra dos veces el mismo mes');
reset role;
select t_check((select count(*) from movimientos m join tt_m t on t.id = m.miembro_id where concepto = 'Cuota 11/2026') = 8,
               'D: cuota cargada a los 8 fijos de prueba');
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select coalesce((bote_resumen(:'lg') ->> 'saldo')::numeric, 0) as saldo0 \gset
select bote_crear_objetivo(:'lg', 'Balón', 35) as obj \gset
select bote_crear_objetivo(:'lg', 'Petos', 25) as obj2 \gset
select bote_resumen(:'lg') as r \gset
select t_check(((:'r'::jsonb -> 'objetivos' -> 0 ->> 'llevamos')::numeric) = least(greatest(:saldo0, 0), 35), 'E: el primer objetivo se llena primero');
select bote_aportar(:'lg', 100, 'Lo que había antes');
select bote_conseguir(:'obj', 32);
select bote_resumen(:'lg') as r2 \gset
select t_check((:'r2'::jsonb ->> 'saldo')::numeric = :saldo0 + 100 - 32, 'E: comprar descuenta lo gastado');
select t_check(jsonb_array_length(:'r2'::jsonb -> 'objetivos') = 1, 'E: queda un objetivo activo');
select t_debe_fallar($$select bote_conseguir('$$ || :'obj' || $$'::uuid)$$, 'E: no se compra dos veces');
reset role;

-- Limpieza
delete from bote_movimientos where liga_id = :'lg';
delete from bote_objetivos where liga_id = :'lg';
delete from cuotas_cobradas where liga_id = :'lg';
delete from movimientos where miembro_id in (select id from tt_m);
delete from partidos where id in (:'pa', :'pb', :'pb2', :'pc', :'pc2', :'pd');
delete from miembros where id in (select id from tt_m);
update ligas set modo_cobro = 'por_partido', redondeo = 0, tarifa_plana = null, cuota_mensual = null, precio_invitado = null where id = :'lg';
