-- 0120 · Ligas públicas que se encuentran de verdad:
--  · para estar abierta, una liga necesita su ciudad (y sin ella no sale en el buscador)
--  · «Palma», «Palma de Mallorca» y «Palma, Illes Balears» son la misma ciudad
--  · por nombre se busca sin contar los espacios («la salle» = «Lasalle») y también por el campo
--  · avisos: al admin cuando alguien pide entrar o pide plaza, y a quien lo pidió cuando le responden
create or replace function _ciudad_base(p text) returns text
language sql immutable set search_path = public as $$
  select nullif(regexp_replace(trim(split_part(_ciudad(p), ',', 1)), '^(l''|la |el |els |les |las |los |a |o )', ''), '')
$$;
create or replace function _misma_ciudad(a text, b text) returns boolean
language sql immutable set search_path = public as $$
  select coalesce(x = y or starts_with(x, y || ' ') or starts_with(y, x || ' '), false)
    from (select _ciudad_base(a) x, _ciudad_base(b) y) t
$$;
create or replace function _pegado(p text) returns text
language sql immutable set search_path = public as $$ select replace(coalesce(_ciudad(p), ''), ' ', '') $$;

create or replace function liga_publica_con_ciudad() returns trigger
language plpgsql set search_path = public as $$
begin
  new.ciudad := nullif(trim(new.ciudad), '');
  if new.visibilidad = 'publica' and new.ciudad is null
     and (tg_op = 'INSERT' or new.visibilidad is distinct from old.visibilidad or new.ciudad is distinct from nullif(trim(old.ciudad), '')) then
    raise exception 'Para abrir la liga, pon antes su ciudad: se busca por ciudad';
  end if;
  return new;
end $$;
drop trigger if exists t_liga_publica_con_ciudad on ligas;
create trigger t_liga_publica_con_ciudad before insert or update of visibilidad, ciudad on ligas
  for each row execute function liga_publica_con_ciudad();

do $mig$
declare d text; n text;
begin
  d := pg_get_functiondef('buscar_juego(text,text)'::regprocedure);
  n := replace(d, '_ciudad(l.ciudad) = v_c', '_misma_ciudad(l.ciudad, p_ciudad)');
  if n = d then raise exception 'No encaja: buscar_juego'; end if;
  execute n;
end $mig$;

create or replace function buscar_ligas_abiertas(p_texto text, p_deporte text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_t text := trim(coalesce(p_texto, '')); v_c text; v_p text;
begin
  if auth.uid() is null then raise exception 'Hay que iniciar sesión'; end if;
  if length(v_t) < 2 or not _puede_buscar(auth.uid()) then return '[]'::jsonb; end if;
  v_c := _ciudad_base(v_t);
  v_p := _pegado(v_t);
  return coalesce((
    select jsonb_agg(x.j order by x.nombre) from (
      select l.nombre, jsonb_build_object(
          'id', l.id, 'nombre', l.nombre, 'deporte', l.deporte, 'ciudad', l.ciudad, 'campo', l.campo_nombre,
          'nivel', l.nivel_juego, 'precio', l.precio_estimado, 'descripcion', l.descripcion, 'fantasy', l.fantasy_activo,
          'jugadores', (select count(*) from miembros m where m.liga_id = l.id and m.estado = 'activo' and not m.espectador),
          'proximo', (select min(p.fecha_hora) from partidos p where p.liga_id = l.id and p.fecha_hora > now()),
          'aprobacion', l.requiere_aprobacion,
          'mi_estado', (select m.estado from miembros m where m.liga_id = l.id and m.perfil_id = auth.uid())) j
        from ligas l
       where l.visibilidad = 'publica' and nullif(trim(l.ciudad), '') is not null
         and (p_deporte is null or l.deporte = p_deporte)
         and (_misma_ciudad(l.ciudad, v_t)
              or starts_with(_ciudad_base(l.ciudad), v_c)   -- mientras se escribe
              or position(v_p in _pegado(l.nombre)) > 0
              or position(v_p in _pegado(l.campo_nombre)) > 0)
         and not exists (select 1 from miembros m where m.liga_id = l.id and m.perfil_id = auth.uid()
                           and m.estado in ('expulsado', 'rechazado'))
         and not exists (select 1 from bloqueos_liga b where b.liga_id = l.id and b.perfil_id = auth.uid())
       order by l.nombre limit 30) x), '[]');
end $$;

-- Avisos de las solicitudes de liga
create or replace function notif_solicitud_liga() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_liga text; v_nombre text; v_admins uuid[];
begin
  if new.perfil_id is null then return null; end if;
  select nombre into v_liga from ligas where id = new.liga_id;
  if new.estado = 'solicitud' and (tg_op = 'INSERT' or old.estado is distinct from 'solicitud') then
    select nombre into v_nombre from perfiles where id = new.perfil_id;
    select array_agg(perfil_id) into v_admins from miembros
     where liga_id = new.liga_id and rol = 'admin' and estado = 'activo' and perfil_id is not null;
    perform notificar(v_admins, new.liga_id, 'solicitud', 'Nueva solicitud para entrar',
                      coalesce(v_nombre, 'Alguien') || ' quiere entrar en ' || v_liga, '/liga');
  elsif tg_op = 'UPDATE' and old.estado = 'solicitud' and auth.uid() is distinct from new.perfil_id then
    if new.estado = 'activo' then
      perform notificar(array[new.perfil_id], new.liga_id, 'solicitud', '¡Ya estás en ' || v_liga || '!',
                        'El administrador ha aceptado tu solicitud', '/liga');
    elsif new.estado = 'rechazado' then
      -- Sin liga: no es la suya y al tocar el aviso no se puede abrir
      perform notificar(array[new.perfil_id], null, 'solicitud', 'Esta vez no ha podido ser',
                        v_liga || ' no ha aceptado tu solicitud', '/partidos');
    end if;
  end if;
  return null;
end $$;
drop trigger if exists t_notif_solicitud on miembros;
create trigger t_notif_solicitud after insert or update of estado on miembros
  for each row execute function notif_solicitud_liga();

-- Avisos de quien pide plaza en un partido
create or replace function notif_solicitud_plaza() returns trigger
language plpgsql security definer set search_path = public as $$
declare p partidos; v_nombre text; v_admins uuid[];
begin
  select * into p from partidos where id = new.partido_id;
  if tg_op = 'INSERT' then
    select nombre into v_nombre from perfiles where id = new.perfil_id;
    select array_agg(perfil_id) into v_admins from miembros
     where liga_id = p.liga_id and rol = 'admin' and estado = 'activo' and perfil_id is not null;
    perform notificar(v_admins, p.liga_id, 'solicitud',
                      case when new.estado = 'aceptada' then 'Alguien ha cogido plaza en tu partido' else 'Piden plaza en tu partido' end,
                      coalesce(v_nombre, 'Alguien') || ' · partido del ' || fecha_corta(p.fecha_hora), '/partidos/' || p.id);
  elsif old.estado = 'pendiente' and new.estado = 'aceptada' then
    -- En los próximos 7 días ya le llega «Te han apuntado al partido»
    if p.fecha_hora > now() + interval '7 days' then
      perform notificar(array[new.perfil_id], p.liga_id, 'solicitud', '¡Tienes plaza! ✅',
                        'Partido del ' || fecha_corta(p.fecha_hora), '/partidos/' || p.id);
    end if;
  elsif old.estado = 'pendiente' and new.estado = 'rechazada' then
    perform notificar(array[new.perfil_id], null, 'solicitud', 'Esta vez no ha podido ser',
                      'No hay plaza para el partido del ' || fecha_corta(p.fecha_hora), '/partidos');
  end if;
  return null;
end $$;
drop trigger if exists t_notif_solicitud_plaza on solicitudes_plaza;
create trigger t_notif_solicitud_plaza after insert or update of estado on solicitudes_plaza
  for each row execute function notif_solicitud_plaza();

revoke execute on function _ciudad_base(text), _misma_ciudad(text, text), _pegado(text), liga_publica_con_ciudad(),
  notif_solicitud_liga(), notif_solicitud_plaza() from public, anon, authenticated;

insert into avisos_traducciones (orden, patron, idioma, plantilla) values
  (-1120, '^Nueva solicitud para entrar$', 'ca', 'Nova sol·licitud per entrar'),
  (-1120, '^Nueva solicitud para entrar$', 'gl', 'Nova solicitude para entrar'),
  (-1120, '^Nueva solicitud para entrar$', 'eu', 'Sartzeko eskaera berria'),
  (-1120, '^Nueva solicitud para entrar$', 'en', 'New request to join'),
  (-1120, '^Nueva solicitud para entrar$', 'de', 'Neue Beitrittsanfrage'),
  (-1120, '^Nueva solicitud para entrar$', 'it', 'Nuova richiesta di ingresso'),
  (-1120, '^Nueva solicitud para entrar$', 'nl', 'Nieuw verzoek om mee te doen'),
  (-1120, '^Nueva solicitud para entrar$', 'fr', 'Nouvelle demande d''entrée'),
  (-1119, '^(.+) quiere entrar en (.+)$', 'ca', '\1 vol entrar a \2'),
  (-1119, '^(.+) quiere entrar en (.+)$', 'gl', '\1 quere entrar en \2'),
  (-1119, '^(.+) quiere entrar en (.+)$', 'eu', '\1(e)k \2 ligan sartu nahi du'),
  (-1119, '^(.+) quiere entrar en (.+)$', 'en', '\1 wants to join \2'),
  (-1119, '^(.+) quiere entrar en (.+)$', 'de', '\1 möchte \2 beitreten'),
  (-1119, '^(.+) quiere entrar en (.+)$', 'it', '\1 vuole entrare in \2'),
  (-1119, '^(.+) quiere entrar en (.+)$', 'nl', '\1 wil meedoen met \2'),
  (-1119, '^(.+) quiere entrar en (.+)$', 'fr', '\1 veut entrer dans \2'),
  (-1118, '^¡Ya estás en (.+)!$', 'ca', 'Ja ets a \1!'),
  (-1118, '^¡Ya estás en (.+)!$', 'gl', 'Xa estás en \1!'),
  (-1118, '^¡Ya estás en (.+)!$', 'eu', '\1 ligan zaude!'),
  (-1118, '^¡Ya estás en (.+)!$', 'en', 'You''re in \1!'),
  (-1118, '^¡Ya estás en (.+)!$', 'de', 'Du bist in \1!'),
  (-1118, '^¡Ya estás en (.+)!$', 'it', 'Sei in \1!'),
  (-1118, '^¡Ya estás en (.+)!$', 'nl', 'Je zit in \1!'),
  (-1118, '^¡Ya estás en (.+)!$', 'fr', 'Tu es dans \1 !'),
  (-1117, '^El administrador ha aceptado tu solicitud$', 'ca', 'L''administrador ha acceptat la teva sol·licitud'),
  (-1117, '^El administrador ha aceptado tu solicitud$', 'gl', 'O administrador aceptou a túa solicitude'),
  (-1117, '^El administrador ha aceptado tu solicitud$', 'eu', 'Administratzaileak zure eskaera onartu du'),
  (-1117, '^El administrador ha aceptado tu solicitud$', 'en', 'The admin has accepted your request'),
  (-1117, '^El administrador ha aceptado tu solicitud$', 'de', 'Der Admin hat deine Anfrage angenommen'),
  (-1117, '^El administrador ha aceptado tu solicitud$', 'it', 'L''amministratore ha accettato la tua richiesta'),
  (-1117, '^El administrador ha aceptado tu solicitud$', 'nl', 'De beheerder heeft je verzoek geaccepteerd'),
  (-1117, '^El administrador ha aceptado tu solicitud$', 'fr', 'L''administrateur a accepté ta demande'),
  (-1116, '^Esta vez no ha podido ser$', 'ca', 'Aquesta vegada no ha pogut ser'),
  (-1116, '^Esta vez no ha podido ser$', 'gl', 'Esta vez non puido ser'),
  (-1116, '^Esta vez no ha podido ser$', 'eu', 'Oraingoan ezin izan da'),
  (-1116, '^Esta vez no ha podido ser$', 'en', 'Not this time'),
  (-1116, '^Esta vez no ha podido ser$', 'de', 'Diesmal hat es nicht geklappt'),
  (-1116, '^Esta vez no ha podido ser$', 'it', 'Questa volta non è andata'),
  (-1116, '^Esta vez no ha podido ser$', 'nl', 'Deze keer is het niet gelukt'),
  (-1116, '^Esta vez no ha podido ser$', 'fr', 'Ce n''est pas pour cette fois'),
  (-1115, '^(.+) no ha aceptado tu solicitud$', 'ca', '\1 no ha acceptat la teva sol·licitud'),
  (-1115, '^(.+) no ha aceptado tu solicitud$', 'gl', '\1 non aceptou a túa solicitude'),
  (-1115, '^(.+) no ha aceptado tu solicitud$', 'eu', '\1 ligak ez du zure eskaera onartu'),
  (-1115, '^(.+) no ha aceptado tu solicitud$', 'en', '\1 hasn''t accepted your request'),
  (-1115, '^(.+) no ha aceptado tu solicitud$', 'de', '\1 hat deine Anfrage nicht angenommen'),
  (-1115, '^(.+) no ha aceptado tu solicitud$', 'it', '\1 non ha accettato la tua richiesta'),
  (-1115, '^(.+) no ha aceptado tu solicitud$', 'nl', '\1 heeft je verzoek niet geaccepteerd'),
  (-1115, '^(.+) no ha aceptado tu solicitud$', 'fr', '\1 n''a pas accepté ta demande'),
  (-1114, '^Piden plaza en tu partido$', 'ca', 'Demanen plaça al teu partit'),
  (-1114, '^Piden plaza en tu partido$', 'gl', 'Piden praza no teu partido'),
  (-1114, '^Piden plaza en tu partido$', 'eu', 'Zure partidan plaza eskatu dute'),
  (-1114, '^Piden plaza en tu partido$', 'en', 'Someone wants a spot in your match'),
  (-1114, '^Piden plaza en tu partido$', 'de', 'Jemand möchte bei deinem Spiel mitmachen'),
  (-1114, '^Piden plaza en tu partido$', 'it', 'Chiedono un posto nella tua partita'),
  (-1114, '^Piden plaza en tu partido$', 'nl', 'Iemand vraagt een plek in je wedstrijd'),
  (-1114, '^Piden plaza en tu partido$', 'fr', 'On demande une place dans ton match'),
  (-1113, '^Alguien ha cogido plaza en tu partido$', 'ca', 'Algú ha agafat plaça al teu partit'),
  (-1113, '^Alguien ha cogido plaza en tu partido$', 'gl', 'Alguén colleu praza no teu partido'),
  (-1113, '^Alguien ha cogido plaza en tu partido$', 'eu', 'Norbaitek plaza hartu du zure partidan'),
  (-1113, '^Alguien ha cogido plaza en tu partido$', 'en', 'Someone took a spot in your match'),
  (-1113, '^Alguien ha cogido plaza en tu partido$', 'de', 'Jemand hat einen Platz in deinem Spiel'),
  (-1113, '^Alguien ha cogido plaza en tu partido$', 'it', 'Qualcuno ha preso un posto nella tua partita'),
  (-1113, '^Alguien ha cogido plaza en tu partido$', 'nl', 'Iemand heeft een plek in je wedstrijd'),
  (-1113, '^Alguien ha cogido plaza en tu partido$', 'fr', 'Quelqu''un a pris une place dans ton match'),
  (-1112, '^(.+) · partido del (.+)$', 'ca', '\1 · partit del \2'),
  (-1112, '^(.+) · partido del (.+)$', 'gl', '\1 · partido do \2'),
  (-1112, '^(.+) · partido del (.+)$', 'eu', '\1 · \2ko partida'),
  (-1112, '^(.+) · partido del (.+)$', 'en', '\1 · match on \2'),
  (-1112, '^(.+) · partido del (.+)$', 'de', '\1 · Spiel am \2'),
  (-1112, '^(.+) · partido del (.+)$', 'it', '\1 · partita del \2'),
  (-1112, '^(.+) · partido del (.+)$', 'nl', '\1 · wedstrijd van \2'),
  (-1112, '^(.+) · partido del (.+)$', 'fr', '\1 · match du \2'),
  (-1111, '^¡Tienes plaza! ✅$', 'ca', 'Tens plaça! ✅'),
  (-1111, '^¡Tienes plaza! ✅$', 'gl', 'Tes praza! ✅'),
  (-1111, '^¡Tienes plaza! ✅$', 'eu', 'Plaza duzu! ✅'),
  (-1111, '^¡Tienes plaza! ✅$', 'en', 'You''ve got a spot! ✅'),
  (-1111, '^¡Tienes plaza! ✅$', 'de', 'Du bist dabei! ✅'),
  (-1111, '^¡Tienes plaza! ✅$', 'it', 'Hai il posto! ✅'),
  (-1111, '^¡Tienes plaza! ✅$', 'nl', 'Je hebt een plek! ✅'),
  (-1111, '^¡Tienes plaza! ✅$', 'fr', 'Tu as une place ! ✅'),
  (-1110, '^No hay plaza para el partido del (.+)$', 'ca', 'No hi ha plaça per al partit del \1'),
  (-1110, '^No hay plaza para el partido del (.+)$', 'gl', 'Non hai praza para o partido do \1'),
  (-1110, '^No hay plaza para el partido del (.+)$', 'eu', 'Ez dago plazarik \1ko partidarako'),
  (-1110, '^No hay plaza para el partido del (.+)$', 'en', 'No spot for the match on \1'),
  (-1110, '^No hay plaza para el partido del (.+)$', 'de', 'Kein Platz für das Spiel am \1'),
  (-1110, '^No hay plaza para el partido del (.+)$', 'it', 'Non c''è posto per la partita del \1'),
  (-1110, '^No hay plaza para el partido del (.+)$', 'nl', 'Geen plek voor de wedstrijd van \1'),
  (-1110, '^No hay plaza para el partido del (.+)$', 'fr', 'Pas de place pour le match du \1');
