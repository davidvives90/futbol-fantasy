-- 0121 · Repaso de seguridad antes de Google Play
--  · las vistas son solo de lectura (v_progreso_post_partido dejaba cambiar y borrar partidos a cualquier miembro)
--  · sin sesión solo se puede llamar a lo público (invitación, torneo público y configuración)
--  · una liga abierta ya no enseña su fila entera (Bizum, código): para la gente de fuera está el buscador
--  · la edad va aparte de la fecha de nacimiento, y cada uno lee y guarda su perfil con dos funciones
do $$
declare r record;
begin
  for r in select c.oid::regclass as t, c.relkind, c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'public' and c.relkind in ('r', 'v', 'p', 'm') loop
    if r.relkind = 'v' then
      execute format('revoke insert, update, delete, truncate, references, trigger on %s from anon, authenticated', r.t);
    else
      execute format('revoke truncate, references, trigger on %s from anon, authenticated', r.t);
    end if;
  end loop;
  for r in select p.oid::regprocedure as f, p.proname, has_function_privilege('authenticated', p.oid, 'execute') as con_sesion
             from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.prokind = 'f' and has_function_privilege('anon', p.oid, 'execute')
              and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
              and p.proname not in ('config_app_publica', 'invitacion_info', 'torneo_publico') loop
    if r.con_sesion then execute format('grant execute on function %s to authenticated, service_role', r.f); end if;
    execute format('revoke execute on function %s from public, anon', r.f);
  end loop;
  for r in select p.oid::regprocedure as f from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname in ('_normalizar', 'ajustar_plantilla', 'factor_precio_copia', 'factor_puntos_copia',
              '_max_racha', 'porra_retorno', '_codigo_corto', '_poner_codigo_acceso', '_caja_repartir', '_bote_saldo',
              'alineacion_libre_sin_roles', '_bote_no_negativo', '_ciudad', 'plazas_reservadas_fijos', '_trg_coste_manual',
              'repartir_enteros', 'mediana_ponderada') loop
    execute format('alter function %s set search_path = public, extensions', r.f);
  end loop;
end $$;

alter policy liga_leer on ligas using (es_miembro(id));

create or replace function mis_solicitudes() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(l.nombre order by l.nombre), '[]')
    from miembros m join ligas l on l.id = m.liga_id
   where m.perfil_id = auth.uid() and m.estado = 'solicitud'
$$;

-- La edad, aparte de la fecha
alter table perfiles add column if not exists edad smallint;
comment on column perfiles.edad is 'Años cumplidos (0121): lo que ven los demás en vez de la fecha de nacimiento';
create or replace function _poner_edad() returns trigger
language plpgsql set search_path = public as $$
begin
  new.edad := extract(year from age((now() at time zone 'Europe/Madrid')::date, new.fecha_nacimiento));
  return new;
end $$;
create or replace trigger t_edad before insert or update of fecha_nacimiento, edad on perfiles
  for each row execute function _poner_edad();
update perfiles set edad = null where fecha_nacimiento is not null;
grant select (edad) on perfiles to authenticated;

create or replace function actualizar_edades() returns void
language sql security definer set search_path = public as $$
  update perfiles set edad = edad
   where fecha_nacimiento is not null
     and to_char(fecha_nacimiento, 'MMDD') in (to_char(now() at time zone 'Europe/Madrid', 'MMDD'),
                                               to_char((now() at time zone 'Europe/Madrid') - interval '1 day', 'MMDD'))
$$;

create or replace function mi_perfil() returns jsonb
language sql stable security definer set search_path = public as $$
  select to_jsonb(p) - 'fcm_token' from perfiles p where p.id = auth.uid()
$$;

create or replace function guardar_mi_perfil(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); n perfiles;
begin
  if v_uid is null then raise exception 'Hay que iniciar sesión'; end if;
  n := jsonb_populate_record(null::perfiles, p);
  insert into perfiles as a (id, nombre, apodo, avatar_url, posicion, telefono, dorsal, fecha_nacimiento)
  values (v_uid, n.nombre, n.apodo, n.avatar_url, n.posicion, n.telefono, n.dorsal, n.fecha_nacimiento)
  on conflict (id) do update set nombre = excluded.nombre, apodo = excluded.apodo, avatar_url = excluded.avatar_url,
    posicion = excluded.posicion, telefono = excluded.telefono, dorsal = excluded.dorsal, fecha_nacimiento = excluded.fecha_nacimiento;
end $$;

revoke execute on function mis_solicitudes(), mi_perfil(), guardar_mi_perfil(jsonb), _poner_edad(), actualizar_edades() from public, anon;
grant execute on function mis_solicitudes(), mi_perfil(), guardar_mi_perfil(jsonb) to authenticated;
revoke execute on function actualizar_edades(), _poner_edad() from authenticated;

do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule('ff_edades', '7 23 * * *', 'select public.actualizar_edades()');
  end if;
end $$;
