-- PENDIENTE DE APLICAR: cuando todos los móviles tengan la v0.9.137 o posterior (subir antes config_app.version_minima_android).
-- Las versiones anteriores piden el teléfono y la fecha de los compañeros en la lista de jugadores y dejarían de funcionar.
do $$
declare v_cols text;
begin
  select string_agg(quote_ident(column_name), ', ') into v_cols from information_schema.columns
   where table_schema = 'public' and table_name = 'perfiles'
     and column_name not in ('telefono', 'fecha_nacimiento', 'fcm_token', 'ciudad', 'disponibilidad');
  revoke select on perfiles from authenticated;
  execute format('grant select (%s) on perfiles to authenticated', v_cols);
end $$;
