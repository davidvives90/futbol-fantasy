-- Cuenta y liga de ejemplo para los revisores de Google Play. Se puede ejecutar una sola vez.
do $rev$
declare
  v_mail text := 'davidvives90+revision@gmail.com';
  u uuid; l uuid; yo uuid; m uuid[]; p uuid; f timestamptz; k int; i int; gl int; gv int; g int; eq jsonb; jug jsonb; x uuid; r jsonb;
  goles int[]; asis int[]; a int; b int;
  nombres text[] := array['Marc Soler','Pau Ferrer','Jordi Puig','Àlex Romero','Sergio Molina','Toni Vidal','Hugo Ramos','Nil Costa','Carles Bosch','Iván Ortega','Raúl Peña','Dani Serra','Biel Roca'];
  pos text[] := array['defensa','medio','delantero','medio','defensa','delantero','medio','defensa','portero','delantero','medio','defensa','delantero'];
begin
  if exists (select 1 from auth.users where email = v_mail) then raise exception 'La cuenta ya existe'; end if;
  u := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, confirmation_token, recovery_token,
      email_change_token_new, email_change, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', u, 'authenticated', 'authenticated', v_mail, '', now(), '', '', '', '',
      '{"provider":"email","providers":["email"]}', '{"email_verified":true}', now(), now());
  insert into auth.identities (id, user_id, provider, provider_id, identity_data, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), u, 'email', u::text, jsonb_build_object('sub', u, 'email', v_mail, 'email_verified', false, 'phone_verified', false), null, now(), now());
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u::text, true);
  perform setseed(0.42);
  insert into perfiles (id, nombre, posicion, dorsal, fecha_nacimiento, idioma) values (u, 'Alex Prueba', 'portero', 1, '1990-01-01', 'es')
  on conflict (id) do update set nombre = excluded.nombre, posicion = excluded.posicion, dorsal = excluded.dorsal, fecha_nacimiento = excluded.fecha_nacimiento;

  l := crear_liga(jsonb_build_object('nombre', 'Liga de ejemplo', 'ciudad', 'Barcelona', 'campo_nombre', 'Pista municipal', 'precio_estimado', 5,
    'jugadores_por_equipo', 7, 'num_equipos', 2, 'visibilidad', 'privada', 'requiere_aprobacion', true));
  update ligas set nivel = 'medio', modo_convocatoria = 'apertura', modo_valoracion = 'podio', solo_mejor = true, modalidad = 'f7', fantasy_activo = true,
    modo_inicio = 'reparto', reparto_inicial = 5, valor_base = 50, quien_rellena = 'arbitro', prediccion_activa = true, apertura_aleatoria = false,
    pista_importe = 70, pista_periodo = 'partido', normas = E'1. Puntualidad: cinco minutos antes en el campo.\n2. Si no puedes venir, avisa el día antes.\n3. Se paga antes del siguiente partido.' where id = l;
  perform precrear_jugadores(l, nombres);
  select id into yo from miembros where liga_id = l and perfil_id = u;
  update miembros set rango = 'fijo', estado = case when perfil_id is null then estado else 'activo' end where liga_id = l;
  for i in 1 .. array_length(nombres, 1) loop
    update miembros set posicion = pos[i]::posicion_campo where liga_id = l and nombre_provisional = nombres[i];
  end loop;
  select array[yo] || array_agg(id order by array_position(nombres, nombre_provisional)) into m from miembros where liga_id = l and perfil_id is null;

  for k in reverse 6 .. -1 loop                    -- seis jugados, uno con equipos y otro abierto
    f := date_trunc('day', now()) + interval '19 hours 30 minutes' - make_interval(days => 7 * k - 3);
    p := crear_partido(l, f, 70, 14::smallint, 2::smallint, null, true);
    if k = -1 then
      update convocatorias set estado = 'confirmado' where partido_id = p and miembro_id = any(m[2:9]);
      exit;
    end if;
    for i in 1 .. 14 loop
      insert into convocatorias (partido_id, miembro_id, estado) values (p, m[i], 'confirmado')
      on conflict (partido_id, miembro_id) do update set estado = 'confirmado';
    end loop;
    select jsonb_object_agg(z, case when n <= 7 then 1 else 2 end) into eq from (select z, row_number() over (order by random()) n from unnest(m) z) q;
    perform guardar_equipos(p, eq);
    continue when k = 0;
    perform marcar_jugado(p);
    gl := 1 + floor(random() * 6)::int; gv := 1 + floor(random() * 6)::int;
    goles := array_fill(0, array[14]); asis := array_fill(0, array[14]);
    for g in 1 .. gl + gv loop
      select n into a from (select n from generate_series(2, 14) n where (eq ->> m[n]::text)::int = case when g <= gl then 1 else 2 end and n <> 10
        order by random() / case when pos[n - 1] = 'delantero' then 4 else 1 end limit 1) q;
      goles[a] := goles[a] + 1;
      if random() < 0.7 then
        select n into b from (select n from generate_series(1, 14) n where (eq ->> m[n]::text)::int = case when g <= gl then 1 else 2 end and n <> a order by random() limit 1) q;
        asis[b] := asis[b] + 1;
      end if;
    end loop;
    select jsonb_agg(jsonb_build_object('sujeto_id', m[n], 'goles', goles[n], 'asistencias', asis[n], 'autogoles', 0, 'paradas_clave', 0, 'penaltis_parados', 0, 'penaltis_fallados', 0))
      into jug from generate_series(1, 14) n;
    select m[n] into x from generate_series(2, 14) n order by goles[n] * 2 + asis[n] desc, random() limit 1;
    perform enviar_post_partido(p, jsonb_build_array(jsonb_build_object('n', 1, 'goles_local', gl, 'goles_visitante', gv)), jug, null, null, array[x]);
    r := to_jsonb(cerrar_post_partido(p));
    raise notice '% %-% %', f::date, gl, gv, r;
    update partidos set creado_en = f - interval '6 days' where id = p;
    if k = 4 then perform entrar_fantasy(l); end if;
  end loop;
  for i in 2 .. 9 loop perform registrar_pago(m[i], 5 * i, null, 'Efectivo', 'pago'); end loop;
  delete from notificaciones where perfil_id = u;
end $rev$;
