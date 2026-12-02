-- 0084 · Entrar con enlace y votar por enlace
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select p.id as pp, p.liga_id as lg, m.perfil_id as adm
  from partidos p join miembros m on m.liga_id = p.liga_id and m.rol = 'admin' and m.estado = 'activo' and m.perfil_id is not null
 where exists (select 1 from convocatorias c where c.partido_id = p.id and c.estado = 'confirmado') limit 1 \gset
select t_check((select count(*) from miembros where codigo_acceso is null) = 0, 'todos tienen código');
select t_check((select bool_and(codigo_acceso ~ '^[A-HJKMNP-Z2-9]{7}$') from miembros), 'códigos de 7, sin letras confusas');
-- Un jugador nuevo, sin cuenta
insert into miembros (liga_id, nombre_provisional, estado) values (:'lg', 'Pepe Enlace', 'pendiente_registro') returning id as pepe, codigo_acceso as cod \gset
select t_check(length(:'cod') = 7, 'código automático al crear la ficha');
select t_check((acceso_jugador(lower(:'cod')) ->> 'nombre') = 'Pepe Enlace', 'el código encuentra al jugador (sin importar mayúsculas)');
select t_check((acceso_jugador(:'cod') ->> 'cuenta_real')::boolean = false, 'sin cuenta todavía');
-- La función crea una cuenta de enlace y la une
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000e001', 'abc@jugador.pachangafantasy.com');
insert into perfiles (id, nombre) values ('00000000-0000-0000-0000-00000000e001', 'Pepe Enlace');
select acceso_vincular(:'pepe', '00000000-0000-0000-0000-00000000e001');
select t_check((select estado::text from miembros where id = :'pepe') = 'activo', 'queda dentro de la liga');
select t_check(es_cuenta_enlace('00000000-0000-0000-0000-00000000e001'), 'es una cuenta de enlace');
select t_check((acceso_jugador(:'cod') ->> 'cuenta_real')::boolean = false, 'puede volver a entrar con su enlace');
select t_check(not es_cuenta_enlace(:'adm'), 'una cuenta normal no es de enlace');
-- Votar por enlace: solo los que jugaron
select set_config('request.jwt.claim.sub', :'adm', false);
set role authenticated;
select enlace_votacion(:'pp') as cv \gset
select t_check(enlace_votacion(:'pp') = :'cv', 'el enlace de votar es siempre el mismo');
select t_check(length(mi_enlace_acceso(:'lg')) = 7, 'cada uno ve su propio enlace');
select t_check((select count(*) from enlaces_acceso(:'lg') where nombre = 'Pepe Enlace') = 1, 'el admin ve los enlaces de los que no tienen cuenta de verdad');
reset role;
select t_check(jsonb_array_length(acceso_votacion(:'cv') -> 'jugadores') =
               (select count(*) from convocatorias c join miembros m on m.id = c.miembro_id
                 where c.partido_id = :'pp' and c.estado = 'confirmado' and m.estado in ('activo', 'pendiente_registro')),
               'la lista para votar son los que jugaron');
select t_check(acceso_votacion('NOEXISTE') is null, 'un código falso no da nada');
select t_check(acceso_permitido('1.2.3.4'), 'se permite entrar');
select t_check(has_function_privilege('authenticated', 'acceso_jugador(text)', 'execute') = false, 'la app no puede consultar códigos');
-- Unirse con sesión y código corto
insert into miembros (liga_id, nombre_provisional, estado) values (:'lg', 'Pendiente Dos', 'pendiente_registro') returning codigo_acceso as cod2 \gset
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000e002', 'dos@test');
insert into perfiles (id, nombre) values ('00000000-0000-0000-0000-00000000e002', 'Dos');
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000e002', false);
set role authenticated;
select t_check(unirse(:'cod2') = :'lg'::uuid, 'con sesión, el código corto también une');
reset role;
-- limpieza
delete from miembros where nombre_provisional in ('Pepe Enlace', 'Pendiente Dos');
delete from perfiles where id in ('00000000-0000-0000-0000-00000000e001', '00000000-0000-0000-0000-00000000e002');
delete from auth.users where id in ('00000000-0000-0000-0000-00000000e001', '00000000-0000-0000-0000-00000000e002');
select t_check(true, 'fin 0084');
