-- 0120 · Ligas públicas con ciudad, buscador y avisos de solicitudes
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
select t_check(_misma_ciudad('Palma', 'palma de mallorca') and _misma_ciudad('Palma, Illes Balears', 'PALMA')
  and _misma_ciudad('L’Hospitalet de Llobregat', 'hospitalet') and _misma_ciudad('A Coruña', 'la coruña'), 'la misma ciudad escrita de varias formas');
select t_check(not _misma_ciudad('Palma', 'Palmanova') and not _misma_ciudad(null, 'Palma') and not _misma_ciudad('Palma', ''), 'y las que no lo son');
select l.id as li from ligas l
 where exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.perfil_id is not null and m.estado = 'activo')
 order by l.nombre limit 1 \gset
select m.perfil_id as ad from miembros m where m.liga_id = :'li' and m.rol = 'admin' and m.perfil_id is not null and m.estado = 'activo' limit 1 \gset
select p.id as fu from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id)
   and not exists (select 1 from bloqueos_liga b where b.liga_id = :'li' and b.perfil_id = p.id) and _puede_buscar(p.id) order by p.id limit 1 \gset
select p.id as fu2 from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id)
   and not exists (select 1 from bloqueos_liga b where b.liga_id = :'li' and b.perfil_id = p.id) and _puede_buscar(p.id) and p.id <> :'fu' order by p.id limit 1 \gset
update ligas set visibilidad = 'privada', ciudad = null, nombre = 'Viernes Lasalle', campo_nombre = 'Son Moix', requiere_aprobacion = true where id = :'li';

select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select t_debe_fallar(format('update ligas set visibilidad = ''publica'' where id = %L', :'li'), 'sin ciudad no se puede abrir');
select t_debe_fallar(format('update ligas set visibilidad = ''publica'', ciudad = ''  '' where id = %L', :'li'), 'ni con la ciudad en blanco');
select t_debe_fallar('select crear_liga(''{"nombre":"Sin ciudad","visibilidad":"publica"}'')', 'ni crearla ya abierta');
update ligas set visibilidad = 'publica', ciudad = ' Palma ' where id = :'li';
select t_check((select ciudad from ligas where id = :'li') = 'Palma', 'con ciudad sí, y sin espacios de más');
select t_debe_fallar(format('update ligas set ciudad = null where id = %L', :'li'), 'abierta, no se le puede quitar la ciudad');
reset role;

select set_config('request.jwt.claim.sub', :'fu', false);
set role authenticated;
select t_check(buscar_ligas_abiertas(x) #>> '{0,nombre}' = 'Viernes Lasalle', 'se encuentra con: ' || x)
  from unnest(array['Palma', 'palma de mallorca', 'Palma, Illes Balears', 'pal', 'viernes', 'la salle', 'son moix']) x;
select t_check(jsonb_array_length(buscar_ligas_abiertas('palmanova')) = 0, 'otra ciudad, no');
select t_check(buscar_juego('Palma de Mallorca') #>> '{ligas,0,nombre}' = 'Viernes Lasalle', 'también por la búsqueda de partidos');
select solicitar_unirse(:'li');
reset role;
select t_check((select count(*) from notificaciones where perfil_id = :'ad' and tipo = 'solicitud' and titulo = 'Nueva solicitud para entrar'
  and cuerpo like '%quiere entrar en Viernes Lasalle' and ruta = '/liga') = 1, 'el admin recibe el aviso');
select id as mfu from miembros where liga_id = :'li' and perfil_id = :'fu' \gset
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select aprobar_solicitud(:'mfu', true);
reset role;
select t_check((select count(*) from notificaciones where perfil_id = :'fu' and titulo = '¡Ya estás en Viernes Lasalle!') = 1, 'y quien lo pidió, que ya está');
select t_check((select rango::text from miembros where id = :'mfu') = 'reserva', 'entra como reserva');

-- Rechazado: aviso sin liga (no se puede abrir) y no puede repetir
select set_config('request.jwt.claim.sub', :'fu2', false);
set role authenticated;
select solicitar_unirse(:'li');
reset role;
select id as mfu2 from miembros where liga_id = :'li' and perfil_id = :'fu2' \gset
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select aprobar_solicitud(:'mfu2', false);
reset role;
select t_check((select count(*) from notificaciones where perfil_id = :'fu2' and titulo = 'Esta vez no ha podido ser' and liga_id is null) = 1, 'aviso de que no');
delete from miembros where id = :'mfu2';

-- Plaza en un partido
insert into partidos (liga_id, fecha_hora, plazas, estado) values (:'li', now() + interval '9 days', 10, 'abierto') returning id as pa \gset
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select publicar_plazas(:'pa', 2::smallint, null, null, 5, true);
reset role;
select set_config('request.jwt.claim.sub', :'fu2', false);
set role authenticated;
select t_check(pedir_plaza(:'pa') = 'pendiente', 'pide plaza');
reset role;
select t_check((select count(*) from notificaciones where perfil_id = :'ad' and titulo = 'Piden plaza en tu partido' and ruta = '/partidos/' || :'pa') = 1, 'aviso al admin');
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select responder_plaza((select (x ->> 'id')::uuid from jsonb_array_elements(solicitudes_plaza_partido(:'pa')) x limit 1), true);
reset role;
select t_check((select count(*) from notificaciones where perfil_id = :'fu2' and titulo = '¡Tienes plaza! ✅') = 1, 'aviso de que tiene plaza');

select t_check(traducir_aviso('Ana quiere entrar en Los Lunes', 'en') = 'Ana wants to join Los Lunes', 'en inglés');
select t_check(traducir_aviso('Ana quiere jugar Copa', 'en') <> 'Ana wants to join Copa', 'sin pisar a otros avisos');
select t_check(traducir_aviso('Ana · partido del vie 26/12 20:30', 'fr') = 'Ana · match du ven 26/12 20:30', 'en francés');
select categoria_aviso('solicitud');
