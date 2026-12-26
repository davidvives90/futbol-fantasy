-- 0124 · Reportar y bloquear
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select set_config('request.jwt.claim.sub', '', false);
delete from reportes; delete from reportes_perfil; delete from bloqueos_persona;
alter table auth.users add column if not exists banned_until timestamptz;
create table if not exists auth.sessions (id uuid default gen_random_uuid(), user_id uuid);
-- Una liga con un admin y dos jugadores con cuenta, y con partidos
select l.id as li from ligas l where (select count(*) from miembros m where m.liga_id = l.id and m.rol <> 'admin' and m.estado = 'activo' and m.perfil_id is not null
    and not exists (select 1 from masters x where x.perfil_id = m.perfil_id)) >= 2
  and exists (select 1 from miembros m where m.liga_id = l.id and m.rol = 'admin' and m.estado = 'activo' and m.perfil_id is not null) order by l.id limit 1 \gset
select perfil_id as ad, id as mad from miembros where liga_id = :'li' and rol = 'admin' and estado = 'activo' and perfil_id is not null order by id limit 1 \gset
select perfil_id as yo, id as myo from miembros where liga_id = :'li' and rol <> 'admin' and estado = 'activo' and perfil_id is not null order by id limit 1 \gset
select perfil_id as malo, id as mmalo from miembros where liga_id = :'li' and rol <> 'admin' and estado = 'activo' and perfil_id is not null and id <> :'myo' order by id limit 1 \gset
select p.id as fu from perfiles p where not exists (select 1 from miembros m where m.liga_id = :'li' and m.perfil_id = p.id)
  and not exists (select 1 from masters x where x.perfil_id = p.id) order by p.id limit 1 \gset
update perfiles set avatar_url = 'https://x/foto.png', idioma = 'es' where id = :'malo';
update perfiles set idioma = 'en' where id = :'yo';

-- Reportar
select set_config('request.jwt.claim.sub', :'yo', false);
set role authenticated;
select t_debe_fallar('select count(*) from reportes', 'nadie lee la tabla de reportes');
select t_debe_fallar('select count(*) from bloqueos_persona', 'ni la de bloqueos');
select t_debe_fallar(format('select enviar_reporte(''jugador'', %L, %L, ''foto'', null)', :'li', :'yo'), 'no puedo reportarme');
select t_debe_fallar(format('select enviar_reporte(''jugador'', %L, %L, ''foto'', null)', :'li', :'fu'), 'ni a alguien de fuera');
select enviar_reporte('jugador', :'li', :'malo', 'foto', '  La foto no es suya ');
select enviar_reporte('jugador', :'li', :'malo', 'foto', 'La foto no es suya');
select enviar_reporte('jugador', :'li', :'ad', 'acoso', null);
select enviar_reporte('liga', :'li', null, 'texto', 'El nombre');
select t_debe_fallar(format('select reportes_liga(%L)', :'li'), 'un jugador no ve los reportes');
select t_debe_fallar('select master_reportes()', 'ni los del equipo');
reset role;
select t_check((select count(*) from reportes) = 3, 'reportar dos veces lo mismo no lo duplica');
select t_check((select count(*) from notificaciones where perfil_id = :'ad' and tipo = 'reporte' and ruta = '/liga/reportes') = 1, 'al admin le avisan de uno, no del que va sobre él');
-- El admin
select set_config('request.jwt.claim.sub', :'ad', false);
set role authenticated;
select t_check(jsonb_array_length(reportes_liga(:'li')) = 1 and reportes_liga(:'li') -> 0 ->> 'perfil' = :'malo', 'el admin ve el del jugador, no el suyo');
select t_check(not (reportes_liga(:'li')::text like '%' || :'yo' || '%'), 'y no quién lo envía');
select t_debe_fallar(format('select resolver_reportes(%L, %L, ''nada'')', :'li', :'ad'), 'no puede quitarse de encima el suyo');
select t_debe_fallar(format('select resolver_reportes(%L, %L, ''foto'')', :'li', :'yo'), 'sin reporte no se le quita la foto a nadie');
select resolver_reportes(:'li', :'malo', 'foto');
select t_check(jsonb_array_length(reportes_liga(:'li')) = 0, 'resuelto');
reset role;
select t_check((select avatar_url is null from perfiles where id = :'malo'), 'sin foto');
select t_check(exists (select 1 from notificaciones where perfil_id = :'yo' and titulo = 'We''ve reviewed your report'), 'avisa a quien lo envió, en su idioma');
select t_check(exists (select 1 from notificaciones where perfil_id = :'malo' and titulo = 'Hemos quitado tu foto'), 'y al que se queda sin foto');
-- El equipo
insert into masters (perfil_id) values (:'fu') on conflict do nothing;
select set_config('request.jwt.claim.sub', :'fu', false);
set role authenticated;
select t_check(jsonb_array_length(master_reportes()) = 3, 'el equipo los ve todos');
select id as rl from jsonb_to_recordset(master_reportes()) as x(id uuid, tipo text) where tipo = 'liga' \gset
select id as rj from jsonb_to_recordset(master_reportes()) as x(id uuid, perfil uuid) where perfil = :'malo' \gset
select t_debe_fallar(format('select master_resolver_reporte(%L, ''cuenta'')', :'rl'), 'una liga no tiene cuenta que cerrar');
select master_resolver_reporte(:'rl', 'oculta');
select master_resolver_reporte(:'rj', 'cuenta');
select t_check(jsonb_array_length(master_reportes()) = 1, 'queda uno');
reset role;
select t_check((select banned_until > now() from auth.users where id = :'malo'), 'cuenta cerrada');
select t_check((select visibilidad::text from ligas where id = :'li') = 'privada', 'la liga ya no sale en «Buscar»');
update auth.users set banned_until = null where id = :'malo';
delete from masters where perfil_id = :'fu';

-- Bloquear
select set_config('request.jwt.claim.sub', :'yo', false);
set role authenticated;
select t_debe_fallar(format('select bloquear_persona(%L, %L)', :'fu', :'li'), 'no se bloquea a alguien de fuera');
select bloquear_persona(:'malo', :'li');
select t_check(mis_bloqueados() -> 0 ->> 'id' = :'malo', 'sale en mi lista');
select t_check(he_bloqueado(:'mmalo') and not he_bloqueado(:'mad'), 'he bloqueado');
reset role;
begin;
select f.id as fi from fichas f where f.liga_id = :'li' limit 1 \gset
\if :{?fi}
update fichas set propietario_id = :'myo' where id = :'fi';
delete from notificaciones where perfil_id = :'yo';
insert into ofertas (liga_id, ficha_id, comprador_id, vendedor_id, importe, expira_en) values (:'li', :'fi', :'mmalo', :'myo', 1, now() + interval '1 day');
select t_check(not exists (select 1 from notificaciones where perfil_id = :'yo' and tipo = 'oferta'), 'su oferta no me avisa');
select set_config('request.jwt.claim.sub', :'yo', true);
select t_check(not exists (select 1 from v_mis_ofertas where comprador_id = :'mmalo' and direccion = 'recibida'), 'ni la veo');
select set_config('request.jwt.claim.sub', :'malo', true);
select t_check(exists (select 1 from v_mis_ofertas where direccion = 'enviada' and vendedor_id = :'myo'), 'él sí la ve enviada: no se entera');
\endif
rollback;
select set_config('request.jwt.claim.sub', :'yo', false);
set role authenticated;
select t_check(exportar_mis_datos() ? 'personas_bloqueadas', 'sale al descargar mis datos');
select desbloquear_persona(:'malo');
select t_check(mis_bloqueados() = '[]', 'desbloqueado');
reset role;
delete from reportes; delete from reportes_perfil;
