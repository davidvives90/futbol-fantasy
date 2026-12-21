-- 0096 · Invitación con el código de la liga: quedarse con la ficha creada a mano (y fusionar si ya estaba duplicado)
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select l.id as li, l.codigo_invitacion as cod from ligas l limit 1 \gset
select p.id as pe from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id) limit 1 \gset
insert into miembros (liga_id, nombre_provisional, estado) values (:'li', 'Ficha Manual 0096', 'pendiente_registro') returning id as fi \gset
select set_config('request.jwt.claim.sub', :'pe', false);
set role authenticated;
select t_check((invitacion_info(:'cod') ->> 'tipo') = 'liga', 'código de liga');
select t_check(exists (select 1 from jsonb_array_elements(invitacion_info(:'cod') -> 'fichas') x where x ->> 'miembro_id' = :'fi'), 'la ficha manual se ofrece');
-- Entra como nuevo (como hasta ahora) → duplicado
select unirse(:'cod');
reset role;
select t_check((select count(*) from miembros where liga_id = :'li' and (perfil_id = :'pe' or id = :'fi')) = 2, 'duplicado antes de arreglarlo');
select set_config('request.jwt.claim.sub', :'pe', false);
set role authenticated;
select t_check(exists (select 1 from jsonb_array_elements(invitacion_info(:'cod') -> 'fichas') x where x ->> 'miembro_id' = :'fi'), 'ya dentro: sigue ofreciendo la ficha para fusionar');
select unirse_ficha(:'cod', :'fi');
reset role;
select t_check((select perfil_id from miembros where id = :'fi') = :'pe'::uuid, 'la ficha manual queda con su cuenta');
select t_check((select estado::text from miembros where id = :'fi') = 'activo', 'y activa');
select t_check((select count(*) from miembros where liga_id = :'li' and perfil_id = :'pe') = 1, 'sin duplicado');
select set_config('request.jwt.claim.sub', :'pe', false);
set role authenticated;
select t_debe_fallar($$select unirse_ficha('$$ || :'cod' || $$', '$$ || :'fi' || $$')$$, 'una ficha con cuenta no se vuelve a reclamar');
reset role;
select t_check((select column_default from information_schema.columns where table_name = 'ligas' and column_name = 'fantasy_activo') = 'false', 'ligas nuevas sin Fantasy');
select 'escenario_0096 OK';
