-- 0123 · Logros sin porra
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select id as mi, perfil_id as pe from miembros where perfil_id is not null and estado = 'activo' order by id limit 1 \gset
select set_config('request.jwt.claim.sub', :'pe', false);
begin;
update config_app set porra_global = true;
select t_check((logros_perfil(:'mi', 'es') ->> 'total')::int = (select count(*) from logros_catalogo), 'con porra, todos');
update config_app set porra_global = false;
select t_check((logros_perfil(:'mi', 'es') ->> 'total')::int = (select count(*) from logros_catalogo where categoria <> 'porra')
  and not (logros_perfil(:'mi', 'es') -> 'logros') @> '[{"categoria":"porra"}]'
  and jsonb_array_length(logros_perfil(:'mi', 'es') -> 'logros') = (logros_perfil(:'mi', 'es') ->> 'total')::int, 'sin porra, sus logros no salen');
rollback;
