-- 0117 · La cuota del torneo, con el bote de la liga
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as li from ligas l
 where l.deporte = 'futbol' and exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null)
   and (select count(*) from miembros m where m.liga_id = l.id and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador) >= 2
 order by l.nombre limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'li' and m.rol = 'admin' and m.perfil_id is not null order by m.perfil_id limit 1 \gset
select m.perfil_id as j1, m.id as m1 from miembros m where m.liga_id = :'li' and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador order by m.perfil_id limit 1 \gset
select m.perfil_id as j2, m.id as m2 from miembros m where m.liga_id = :'li' and m.rol <> 'admin' and m.perfil_id is not null and m.estado = 'activo' and not m.espectador order by m.perfil_id offset 1 limit 1 \gset
select p.id as org from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) order by p.id limit 1 \gset
select set_config('request.jwt.claim.sub', :'org', false);
set role authenticated;
select crear_torneo('{"nombre":"Copa Bote","vueltas":2,"cuota_equipo":80}') as tor \gset
reset role;
select codigo as cod from torneos where id = :'tor' \gset
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select inscribir_equipo(:'cod', 'Míos', :'li') as eq \gset
select set_config('request.jwt.claim.sub', :'org', false);
select t_equipo(:'cod', 'Sueltos') as su \gset
reset role;
select t_jugador(:'su', 'Joan Pi') as joan, t_jugador(:'su', 'Oriol') as oriol \gset
update torneo_equipos set estado = 'inscrito' where torneo_id = :'tor';
select _bote_saldo(:'li') as antes \gset
insert into bote_movimientos (liga_id, importe, origen, concepto) values (:'li', 100 - :antes, 'manual', 'prueba');
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select torneo_reparto_aplicar(:'eq', 'iguales');
select torneo_reparto_aplicar(:'eq', 'bote');
reset role;
select t_check(not exists (select 1 from movimientos where torneo_equipo = :'eq'), 'con el bote, ningún jugador paga');
select t_check(_bote_saldo(:'li') = 20, 'sale del bote');
set role authenticated;
select t_check((select (x ->> 'bote_ya')::numeric = 80 and (x ->> 'bote_saldo')::numeric = 100 and x ->> 'metodo' = 'bote' from torneo_cuentas_equipo(:'eq') x), 'la pantalla lo sabe');
select torneo_reparto_aplicar(:'eq', 'bote');
reset role;
select t_check(_bote_saldo(:'li') = 20, 'repetirlo no lo duplica');
set role authenticated;
select torneo_reparto_aplicar(:'eq', 'fijos');
reset role;
select t_check(_bote_saldo(:'li') = 100, 'si se cambia, el bote lo recupera');
insert into bote_movimientos (liga_id, importe, origen, concepto) values (:'li', -70, 'gasto', 'prueba');
set role authenticated;
select t_debe_fallar(format('select torneo_reparto_aplicar(%L, %L)', :'eq', 'bote'), 'si no llega, avisa antes');
reset role;
select t_check((select sum(importe) = -80 from movimientos where torneo_equipo = :'eq'), 'y no toca lo que había');
set role authenticated;
select torneo_reparto_aplicar(:'eq', 'bote', null, null, true);
reset role;
select t_check(_bote_saldo(:'li') = -50, 'confirmándolo, sí');
set role authenticated;
select torneo_reparto_quitar(:'eq');
reset role;
select t_check(_bote_saldo(:'li') = 30, 'quitarlo devuelve el dinero al bote');
select '0117 OK';
