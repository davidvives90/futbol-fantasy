-- Permisos por columna: la app lee de miembros todas las columnas menos las secretas.
-- (Una columna nueva sin su grant rompe la lista de jugadores: pasó con «espectador».)
\set ON_ERROR_STOP 1
reset role;
select t_check(not exists (
  select 1 from information_schema.columns c
   where c.table_schema = 'public' and c.table_name = 'miembros'
     and c.column_name not in ('codigo_acceso', 'contacto', 'token_calendario', 'token_invitacion')
     and not has_column_privilege('authenticated', 'public.miembros', c.column_name, 'SELECT')),
  'authenticated puede leer todas las columnas no secretas de miembros');
select 'escenario_permisos OK';
