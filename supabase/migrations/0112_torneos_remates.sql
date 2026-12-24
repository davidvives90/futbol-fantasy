-- 0112 · Torneos: remates
--  · Fantasy del torneo: un fichaje solo puntúa si es anterior a la HORA del partido (antes valía ficharlo después de
--    jugar y antes de apuntarse el resultado). Lo que vale cada tanto depende del deporte.
--  · Deportes de puntos: hasta 300 por jugador, y sin empates donde el deporte no los tiene.
--  · Avisos del torneo traducidos a los 8 idiomas.
--  · Los partidos de torneo salen en el calendario suscribible de la liga; los exentos, en el enlace público.

alter table torneo_goles drop constraint if exists torneo_goles_goles_check;
alter table torneo_goles add constraint torneo_goles_goles_check check (goles between 0 and 300);

-- Fantasy por gol / punto / carrera y por asistencia (la app los enseña: PalabrasTorneo en palabras_torneo.dart)
create or replace function _torneo_valor(p_deporte text, p_que text) returns numeric
language sql immutable set search_path = '' as $$
  select case when p_que = 'asistencia' then case when p_deporte in ('baloncesto', 'balonmano') then 1 else 2 end
         else case p_deporte when 'futbol' then 3 when 'hockey' then 3 when 'waterpolo' then 2 when 'beisbol' then 2
                             when 'ultimate' then 2 when 'balonmano' then 1 when 'otro' then 1 else 0.5 end end
$$;

create or replace function _torneo_pts(g torneo_goles, p torneo_partidos) returns int
language sql stable security definer set search_path = public as $$
  select round(1 + _torneo_valor(t.deporte, 'tanto') * g.goles + _torneo_valor(t.deporte, 'asistencia') * g.asistencias
         + case when g.mvp then 5 else 0 end - g.amarillas - case when g.roja then 3 else 0 end
         + case when g.portero and (case when p.local = g.equipo_id then p.goles_visitante else p.goles_local end) = 0
                then 3 else 0 end)::int
    from torneos t where t.id = p.torneo_id
$$;

create or replace function _torneo_pts_ficha(f torneo_fantasy_fichas) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(_torneo_pts(g, p)), 0)::int * case when f.capitan then 2 else 1 end
    from torneo_goles g join torneo_partidos p on p.id = g.partido_id
   where p.torneo_id = f.torneo_id and g.equipo_id = f.equipo_id and _torneo_clave_jugador(g.miembro_id, g.nombre) = f.clave
     and p.goles_local is not null
     and least(p.fecha_hora, p.jugado_en) >= f.desde and (f.hasta is null or least(p.fecha_hora, p.jugado_en) < f.hasta)
$$;

create or replace function torneo_resultado(p_partido uuid, p_local smallint default null, p_visitante smallint default null,
                                            p_tarjetas_local smallint default 0, p_tarjetas_visitante smallint default 0,
                                            p_penaltis_local smallint default null, p_penaltis_visitante smallint default null)
returns void language plpgsql security definer set search_path = public as $$
declare p torneo_partidos;
begin
  select * into p from torneo_partidos where id = p_partido;
  if not found then raise exception 'Partido no encontrado'; end if;
  if not _torneo_es_juez(p_partido) then raise exception 'Solo el árbitro, un juez o la organización'; end if;
  if p_local is not null and p_local = p_visitante and exists (
       select 1 from torneos t join deportes d on d.id = t.deporte
        where t.id = p.torneo_id and d.ficha ->> 'empate' = 'false') then
    raise exception 'En este deporte no puede haber empate';
  end if;
  if p.fase = 'playoff' and p.ronda > 0 then
    if exists (select 1 from torneo_partidos where torneo_id = p.torneo_id and fase = 'playoff'
                and (ronda between 2 and p.ronda - 1 or (ronda = 0 and p.ronda = 4)) and goles_local is not null) then
      raise exception 'La ronda siguiente ya se ha jugado: no se puede cambiar este resultado';
    end if;
    delete from torneo_partidos where torneo_id = p.torneo_id and fase = 'playoff'
       and (ronda between 2 and p.ronda - 1 or (ronda = 0 and p.ronda >= 4));
    delete from torneo_exentos where torneo_id = p.torneo_id and ronda between 2 and p.ronda - 1;
    update torneos set estado = 'en_curso' where id = p.torneo_id and estado = 'terminado';
  end if;
  update torneo_partidos set goles_local = p_local, goles_visitante = p_visitante,
         tarjetas_local = coalesce(p_tarjetas_local, 0), tarjetas_visitante = coalesce(p_tarjetas_visitante, 0),
         penaltis_local = case when p_local is not null and p.fase in ('playoff', 'promocion') then p_penaltis_local end,
         penaltis_visitante = case when p_local is not null and p.fase in ('playoff', 'promocion') then p_penaltis_visitante end
   where id = p_partido;
  if p.fase = 'playoff' then perform _torneo_avanzar(p.torneo_id); end if;
end $$;

create or replace function torneo_publico(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t torneos;
begin
  select * into t from torneos where token_publico = lower(trim(p_token)) and publico;
  if not found then raise exception 'Este torneo no es público'; end if;
  perform set_config('ff.torneo_ver', t.id::text, true);
  return jsonb_build_object(
    'torneo', jsonb_build_object('id', t.id, 'nombre', t.nombre, 'deporte', t.deporte, 'estado', t.estado,
                                 'formato', t.formato, 'codigo', case when t.espectadores then t.codigo end),
    'divisiones', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'nombre', d.nombre, 'orden', d.orden,
                     'clasificacion', torneo_clasificacion(d.id)) order by d.orden)
                     from torneo_divisiones d where d.torneo_id = t.id), '[]'),
    'equipos', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'nombre', e.nombre, 'division_id', e.division_id))
                          from torneo_equipos e where e.torneo_id = t.id and e.estado = 'inscrito'), '[]'),
    'partidos', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'jornada', p.jornada, 'fase', p.fase, 'ronda', p.ronda,
                     'llave', p.llave, 'vuelta', p.vuelta, 'division_id', p.division_id,
                     'local', p.local, 'visitante', p.visitante, 'fecha_hora', p.fecha_hora, 'campo', p.campo,
                     'goles_local', p.goles_local, 'goles_visitante', p.goles_visitante,
                     'penaltis_local', p.penaltis_local, 'penaltis_visitante', p.penaltis_visitante)
                     order by p.jornada, p.fecha_hora nulls last)
                     from torneo_partidos p where p.torneo_id = t.id), '[]'),
    'exentos', torneo_exentos_de(t.id),
    'jugadores', torneo_jugadores(t.id));
end $$;

create or replace function calendario_ics(p_token text) returns text
language plpgsql stable security definer set search_path = public as $$
declare m miembros; l ligas; b text; r record;
begin
  if p_token is null or length(p_token) < 32 then return null; end if;
  select * into m from miembros where token_calendario = p_token and estado in ('activo', 'pendiente_registro');
  if not found then return null; end if;
  select * into l from ligas where id = m.liga_id;
  b := 'BEGIN:VCALENDAR' || E'\r\n' || 'VERSION:2.0' || E'\r\n' || 'PRODID:-//Futbol Fantasy//ES' || E'\r\n'
    || 'CALSCALE:GREGORIAN' || E'\r\n' || 'METHOD:PUBLISH' || E'\r\n'
    || 'X-WR-CALNAME:' || _ics_texto('⚽ ' || l.nombre) || E'\r\n'
    || 'X-WR-TIMEZONE:Europe/Madrid' || E'\r\n' || 'REFRESH-INTERVAL;VALUE=DURATION:PT6H' || E'\r\n'
    || 'X-PUBLISHED-TTL:PT6H' || E'\r\n';
  for r in select p.* from partidos p where p.liga_id = l.id and p.fecha_hora > now() - interval '60 days'
            order by p.fecha_hora loop
    b := b || 'BEGIN:VEVENT' || E'\r\n'
      || 'UID:' || r.id || '@futbolfantasy' || E'\r\n'
      || 'DTSTAMP:' || _ics_fecha(now()) || E'\r\n'
      || 'DTSTART:' || _ics_fecha(r.fecha_hora) || E'\r\n'
      || 'DTEND:' || _ics_fecha(r.fecha_hora + make_interval(mins => l.duracion_partido_min)) || E'\r\n'
      || 'SUMMARY:' || _ics_texto(case when r.estado = 'cancelado' then '❌ CANCELADO · ' else '⚽ ' end || l.nombre) || E'\r\n'
      || 'DESCRIPTION:' || _ics_texto(case when r.hora_confirmada then '' else 'Hora pendiente de confirmar. ' end
                                      || coalesce('Mapa: ' || coalesce(r.campo_maps_url, l.campo_maps_url), '')) || E'\r\n'
      || coalesce('LOCATION:' || _ics_texto(l.campo_nombre) || E'\r\n', '')
      || 'STATUS:' || case when r.estado = 'cancelado' then 'CANCELLED' else 'CONFIRMED' end || E'\r\n'
      || 'BEGIN:VALARM' || E'\r\n' || 'TRIGGER:-PT2H' || E'\r\n' || 'ACTION:DISPLAY' || E'\r\n'
      || 'DESCRIPTION:' || _ics_texto(l.nombre) || E'\r\n' || 'END:VALARM' || E'\r\n'
      || 'END:VEVENT' || E'\r\n';
  end loop;
  for r in select p.*, t.nombre as torneo, t.deporte, el.nombre as l, ev.nombre as v
             from torneo_equipos e join torneos t on t.id = e.torneo_id
             join torneo_partidos p on p.torneo_id = t.id and e.id in (p.local, p.visitante)
             join torneo_equipos el on el.id = p.local join torneo_equipos ev on ev.id = p.visitante
            where e.liga_id = l.id and e.estado = 'inscrito' and p.fecha_hora > now() - interval '60 days'
            order by p.fecha_hora loop
    b := b || 'BEGIN:VEVENT' || E'\r\n'
      || 'UID:' || r.id || '@futbolfantasy' || E'\r\n'
      || 'DTSTAMP:' || _ics_fecha(now()) || E'\r\n'
      || 'DTSTART:' || _ics_fecha(r.fecha_hora) || E'\r\n'
      || 'DTEND:' || _ics_fecha(r.fecha_hora + make_interval(mins => l.duracion_partido_min)) || E'\r\n'
      || 'SUMMARY:' || _ics_texto('🏆 ' || r.l || ' – ' || r.v) || E'\r\n'
      || 'DESCRIPTION:' || _ics_texto(r.torneo) || E'\r\n'
      || coalesce('LOCATION:' || _ics_texto(r.campo) || E'\r\n', '')
      || 'STATUS:CONFIRMED' || E'\r\n'
      || 'BEGIN:VALARM' || E'\r\n' || 'TRIGGER:-PT2H' || E'\r\n' || 'ACTION:DISPLAY' || E'\r\n'
      || 'DESCRIPTION:' || _ics_texto(r.torneo) || E'\r\n' || 'END:VALARM' || E'\r\n'
      || 'END:VEVENT' || E'\r\n';
  end loop;
  return b || 'END:VCALENDAR' || E'\r\n';
end $$;

create or replace function _torneo_nombre_ronda(r int) returns text
language sql immutable set search_path = '' as $$
  select case r when 2 then 'final' when 0 then 'partido por el 3.er puesto' when 4 then 'semifinales' when 8 then 'cuartos'
                when 16 then 'octavos' else 'dieciseisavos' end
$$;

delete from avisos_traducciones where orden between -1100 and -1050;
insert into avisos_traducciones (orden, patron, idioma, plantilla)
select v.o, v.p, l.idioma, v.t[l.n]
  from (values
(-1100, '^(.+) quiere jugar (.+)$', array['\1 vol jugar \2', '\1 quere xogar \2', '\1(e)k \2 jokatu nahi du', '\1 wants to play in \2', '\1 möchte bei \2 mitspielen', '\1 vuole giocare \2', '\1 wil meedoen aan \2', '\1 veut jouer \2']),
(-1099, '^Acéptalo en Equipos$', array['Accepta''l a Equips', 'Acéptao en Equipos', 'Onartu Taldeak atalean', 'Accept it in Teams', 'Nimm es unter Teams an', 'Accettala in Squadre', 'Accepteer het bij Teams', 'Accepte-la dans Équipes']),
(-1098, '^Tu equipo ya está inscrito$', array['El teu equip ja està inscrit', 'O teu equipo xa está inscrito', 'Zure taldea inskribatuta dago', 'Your team is registered', 'Dein Team ist angemeldet', 'La tua squadra è iscritta', 'Je team is ingeschreven', 'Ton équipe est inscrite']),
(-1097, '^Nuevo árbitro en (.+)$', array['Nou àrbitre a \1', 'Novo árbitro en \1', 'Epaile berria: \1', 'New referee in \1', 'Neuer Schiedsrichter bei \1', 'Nuovo arbitro in \1', 'Nieuwe scheidsrechter bij \1', 'Nouvel arbitre dans \1']),
(-1096, '^(.+) ha entrado como árbitro$', array['\1 ha entrat com a àrbitre', '\1 entrou como árbitro', '\1 epaile gisa sartu da', '\1 has joined as a referee', '\1 ist als Schiedsrichter beigetreten', '\1 è entrato come arbitro', '\1 doet mee als scheidsrechter', '\1 a rejoint comme arbitre']),
(-1095, '^Ahora organizas (.+)$', array['Ara organitzes \1', 'Agora organizas \1', 'Orain \1 antolatzen duzu', 'You now co-organise \1', 'Du organisierst jetzt \1', 'Ora organizzi \1', 'Je organiseert nu \1', 'Tu organises maintenant \1']),
(-1094, '^Ahora eres juez de (.+)$', array['Ara ets jutge de \1', 'Agora es xuíz de \1', 'Orain \1 txapelketako epaile nagusia zara', 'You are now a judge in \1', 'Du bist jetzt Juror bei \1', 'Ora sei giudice di \1', 'Je bent nu jurylid bij \1', 'Tu es maintenant juge de \1']),
(-1093, '^Ahora eres árbitro de (.+)$', array['Ara ets àrbitre de \1', 'Agora es árbitro de \1', 'Orain \1 txapelketako epailea zara', 'You are now a referee in \1', 'Du bist jetzt Schiedsrichter bei \1', 'Ora sei arbitro di \1', 'Je bent nu scheidsrechter bij \1', 'Tu es maintenant arbitre de \1']),
(-1092, '^Te toca arbitrar$', array['Et toca arbitrar', 'Tócache arbitrar', 'Zuri dagokizu arbitratzea', 'You''re refereeing a match', 'Du pfeifst ein Spiel', 'Tocca a te arbitrare', 'Jij fluit een wedstrijd', 'C''est à toi d''arbitrer']),
(-1091, '^Ya está el calendario de (.+)$', array['Ja hi ha el calendari de \1', 'Xa está o calendario de \1', '\1: egutegia prest dago', 'The fixtures for \1 are ready', 'Der Spielplan von \1 steht', 'È pronto il calendario di \1', 'Het speelschema van \1 is klaar', 'Le calendrier de \1 est prêt']),
(-1090, '^Mira cuándo juega tu equipo$', array['Mira quan juga el teu equip', 'Mira cando xoga o teu equipo', 'Begiratu noiz jokatzen duen zure taldeak', 'See when your team plays', 'Schau, wann dein Team spielt', 'Guarda quando gioca la tua squadra', 'Kijk wanneer je team speelt', 'Regarde quand joue ton équipe']),
(-1089, '^Ya hay promoción en (.+)$', array['Ja hi ha promoció a \1', 'Xa hai promoción en \1', '\1: igoera-kanporaketa prest dago', 'The promotion play-offs in \1 are set', 'Die Relegation bei \1 steht', 'Ci sono gli spareggi di \1', 'De promotiewedstrijden van \1 staan vast', 'Les barrages de \1 sont prêts']),
(-1088, '^Mira quién se juega subir$', array['Mira qui es juga pujar', 'Mira quen se xoga subir', 'Begiratu nork jokatzen duen igoera', 'See who''s playing for promotion', 'Schau, wer um den Aufstieg spielt', 'Guarda chi si gioca la promozione', 'Kijk wie er om promotie speelt', 'Regarde qui joue la montée']),
(-1087, '^Mira el cuadro$', array['Mira el quadre', 'Mira o cadro', 'Begiratu koadroa', 'See the bracket', 'Schau dir den Turnierbaum an', 'Guarda il tabellone', 'Bekijk het schema', 'Regarde le tableau']),
(-1086, '^Partido cambiado$', array['Partit canviat', 'Partido cambiado', 'Partida aldatuta', 'Match changed', 'Spiel geändert', 'Partita cambiata', 'Wedstrijd gewijzigd', 'Match modifié']),
(-1085, '^Resultado: (.+ – .+)$', array['Resultat: \1', 'Resultado: \1', 'Emaitza: \1', 'Result: \1', 'Ergebnis: \1', 'Risultato: \1', 'Uitslag: \1', 'Résultat : \1']),
(-1084, '^Hoy juegas en (.+)$', array['Avui jugues a \1', 'Hoxe xogas en \1', 'Gaur jokatzen duzu: \1', 'You play today in \1', 'Heute spielst du bei \1', 'Oggi giochi in \1', 'Vandaag speel je in \1', 'Tu joues aujourd''hui dans \1']),
(-1083, '^Mañana juegas en (.+)$', array['Demà jugues a \1', 'Mañá xogas en \1', 'Bihar jokatzen duzu: \1', 'You play tomorrow in \1', 'Morgen spielst du bei \1', 'Domani giochi in \1', 'Morgen speel je in \1', 'Tu joues demain dans \1']),
(-1082, '^(.+) ha terminado$', array['\1 s''ha acabat', '\1 rematou', '\1 amaitu da', '\1 has finished', '\1 ist beendet', '\1 è finito', '\1 is afgelopen', '\1 est terminé']),
(-1081, '^Campeón: (.+)$', array['Campió: \1', 'Campión: \1', 'Txapelduna: \1', 'Champion: \1', 'Sieger: \1', 'Campione: \1', 'Kampioen: \1', 'Champion : \1']),
(-1080, '^Ya hay final en (.+)$', array['Ja hi ha la final a \1', 'Xa hai a final en \1', '\1: finala prest', '\1: the final – fixtures are set', '\1: das Finale – die Paarungen stehen', '\1: la finale – ecco gli accoppiamenti', '\1: de finale – de duels staan vast', '\1 : la finale – les affiches sont connues']),
(-1079, '^Ya hay partido por el 3\.er puesto en (.+)$', array['Ja hi ha el 3r lloc a \1', 'Xa hai o 3.º posto en \1', '\1: 3. postua prest', '\1: the 3rd-place match – fixtures are set', '\1: das Spiel um Platz 3 – die Paarungen stehen', '\1: la finale per il 3° posto – ecco gli accoppiamenti', '\1: de troostfinale – de duels staan vast', '\1 : la petite finale – les affiches sont connues']),
(-1078, '^Ya hay semifinales en (.+)$', array['Ja hi ha semifinals a \1', 'Xa hai semifinais en \1', '\1: finalerdiak prest', '\1: the semi-finals – fixtures are set', '\1: die Halbfinals – die Paarungen stehen', '\1: le semifinali – ecco gli accoppiamenti', '\1: de halve finales – de duels staan vast', '\1 : les demi-finales – les affiches sont connues']),
(-1077, '^Ya hay cuartos en (.+)$', array['Ja hi ha quarts a \1', 'Xa hai cuartos en \1', '\1: final-laurdenak prest', '\1: the quarter-finals – fixtures are set', '\1: die Viertelfinals – die Paarungen stehen', '\1: i quarti – ecco gli accoppiamenti', '\1: de kwartfinales – de duels staan vast', '\1 : les quarts – les affiches sont connues']),
(-1076, '^Ya hay octavos en (.+)$', array['Ja hi ha vuitens a \1', 'Xa hai oitavos en \1', '\1: final-zortzirenak prest', '\1: the round of 16 – fixtures are set', '\1: die Achtelfinals – die Paarungen stehen', '\1: gli ottavi – ecco gli accoppiamenti', '\1: de achtste finales – de duels staan vast', '\1 : les huitièmes – les affiches sont connues']),
(-1075, '^Ya hay dieciseisavos en (.+)$', array['Ja hi ha setzens a \1', 'Xa hai dezaseisavos en \1', '\1: final-hamaseirenak prest', '\1: the round of 32 – fixtures are set', '\1: die Sechzehntelfinals – die Paarungen stehen', '\1: i sedicesimi – ecco gli accoppiamenti', '\1: de zestiende finales – de duels staan vast', '\1 : les seizièmes – les affiches sont connues'])
) v(o, p, t)
  cross join unnest(array['ca','gl','eu','en','de','it','nl','fr']) with ordinality l(idioma, n);

revoke execute on function _torneo_valor(text, text) from public, anon, authenticated;
