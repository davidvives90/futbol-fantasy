-- 0066: cuántas cuentas se han creado en los últimos 10 minutos (solo service_role).
-- Preparada para un registro sin correo de confirmación; de momento no la usa nadie.
create or replace function public.registros_recientes()
returns integer
language sql
security definer
set search_path = ''
as $$
  select count(*)::int from auth.users where created_at > now() - interval '10 minutes';
$$;

revoke all on function public.registros_recientes() from public, anon, authenticated;
grant execute on function public.registros_recientes() to service_role;
