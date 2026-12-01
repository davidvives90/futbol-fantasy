-- 0079: revisión de logros.
--  · Corregidos: «Matrícula de honor» (la nota media del partido sale de las valoraciones; antes no se podía conseguir),
--    «Madrugador» (solo cuenta apuntarse antes que nadie; los fijos ya están en la lista y no compiten) y el nombre de
--    «Fijo en la convocatoria» → «Habitual» (para no confundirlo con el rango «fijo»). El clausulazo pasa a ⚡.
--  · Nuevos (6 familias × 5 niveles = 30 logros): Asistente de lujo, Brazalete, Veterano, Martillo de oro, Clavado y
--    Saqueado (humor, oculto hasta conseguirlo).

create temp table _fam (o int, familia text, categoria text, emoji text, umbrales numeric[], nombres text[], descs text[]);
insert into _fam values
(31, 'asistnoche', 'ataque', '🪄', array[2, 3, 4, 5, 6],
  array['Asistente de lujo', 'Assistent de luxe', 'Asistente de luxo', 'Luxuzko pasatzailea', 'Assist master', 'Vorlagenkönig', 'Assistman di lusso', 'Assistkoning', 'Passeur de luxe'],
  array['Asistencias en un solo partido', 'Assistències en un sol partit', 'Asistencias nun só partido', 'Gol-paseak partida bakarrean', 'Assists in a single match', 'Vorlagen in einem Spiel', 'Assist in una sola partita', 'Assists in één wedstrijd', 'Passes décisives en un seul match']),
(32, 'capitan', 'constancia', '©️', array[1, 5, 10, 25, 50],
  array['Brazalete', 'Braçalet', 'Brazalete', 'Besokoa', 'Armband', 'Kapitänsbinde', 'Fascia', 'Aanvoerdersband', 'Brassard'],
  array['Veces capitán', 'Vegades capità', 'Veces capitán', 'Kapitain aldiz', 'Times captain', 'Mal Kapitän', 'Volte capitano', 'Keer aanvoerder', 'Fois capitaine']),
(33, 'veterano', 'constancia', '🎖️', array[30, 90, 180, 365, 730],
  array['Veterano', 'Veterà', 'Veterano', 'Beteranoa', 'Veteran', 'Veteran', 'Veterano', 'Veteraan', 'Vétéran'],
  array['Días en la liga', 'Dies a la lliga', 'Días na liga', 'Egunak ligan', 'Days in the league', 'Tage in der Liga', 'Giorni nella lega', 'Dagen in de competitie', 'Jours dans la ligue']),
(34, 'subastas', 'fantasy', '🔨', array[1, 3, 10, 25, 50],
  array['Martillo de oro', 'Martell d''or', 'Martelo de ouro', 'Urrezko mailua', 'Golden gavel', 'Goldener Hammer', 'Martelletto d''oro', 'Gouden hamer', 'Marteau d''or'],
  array['Subastas ganadas', 'Subhastes guanyades', 'Poxas gañadas', 'Irabazitako enkanteak', 'Auctions won', 'Gewonnene Auktionen', 'Aste vinte', 'Gewonnen veilingen', 'Enchères gagnées']),
(35, 'plenos', 'porra', '🎯', array[1, 3, 5, 10, 20],
  array['Clavado', 'Clavat', 'Cravado', 'Josita', 'Spot on', 'Volltreffer', 'Centrato', 'Raak', 'Dans le mille'],
  array['Resultados exactos en la porra', 'Resultats exactes a la porra', 'Resultados exactos na porra', 'Porrako emaitza zehatzak', 'Exact scores predicted', 'Exakt getippte Ergebnisse', 'Risultati esatti nel pronostico', 'Exacte uitslagen voorspeld', 'Scores exacts pronostiqués']),
(36, 'saqueado', 'humor', '🏴‍☠️', array[1, 3, 5, 10, 20],
  array['Saqueado', 'Saquejat', 'Saqueado', 'Arpilatua', 'Plundered', 'Ausgeraubt', 'Saccheggiato', 'Geplunderd', 'Pillé'],
  array['Clausulazos sufridos', 'Clausulassos patits', 'Clausulazos sufridos', 'Jasandako klausula-kolpeak', 'Clause raids suffered', 'Erlittene Klausel-Coups', 'Clausoloni subiti', 'Clausulestunts ondergaan', 'Coups de clause subis']);

create temp table _idi as
  select * from unnest(array['es', 'ca', 'gl', 'eu', 'en', 'de', 'it', 'nl', 'fr']) with ordinality i(idioma, n);

insert into logros_catalogo (codigo, familia, categoria, emoji, nivel, umbral, orden, oculto)
select f.familia || '_' || u.umbral, f.familia, f.categoria, f.emoji, u.n, u.umbral, (f.o - 1) * 5 + u.n, f.categoria = 'humor'
  from _fam f cross join unnest(f.umbrales) with ordinality u(umbral, n)
on conflict (codigo) do update set familia = excluded.familia, categoria = excluded.categoria, emoji = excluded.emoji,
  nivel = excluded.nivel, umbral = excluded.umbral, orden = excluded.orden, oculto = excluded.oculto;
insert into logros_familias_txt (familia, idioma, nombre, descripcion)
select f.familia, i.idioma, f.nombres[i.n], f.descs[i.n] from _fam f cross join _idi i
on conflict (familia, idioma) do update set nombre = excluded.nombre, descripcion = excluded.descripcion;
insert into logros_traducciones (es, idioma, texto)
select f.nombres[1] || ' · ' || n.nombre_es, i.idioma, f.nombres[i.n] || ' · ' || n2.nombre
  from _fam f cross join _idi i
  cross join (select nivel, nombre nombre_es from logros_niveles_txt where idioma = 'es') n
  join logros_niveles_txt n2 on n2.nivel = n.nivel and n2.idioma = i.idioma
 where i.idioma <> 'es'
on conflict (es, idioma) do update set texto = excluded.texto;

-- «Fijo en la convocatoria» → «Habitual»
update logros_familias_txt set nombre = v.nombre
  from (values ('es', 'Habitual'), ('ca', 'Habitual'), ('gl', 'Habitual'), ('eu', 'Ohikoa'), ('en', 'Regular'),
               ('de', 'Stammgast'), ('it', 'Habitué'), ('nl', 'Vaste klant'), ('fr', 'Habitué')) v(idioma, nombre)
 where logros_familias_txt.familia = 'partidos' and logros_familias_txt.idioma = v.idioma;
insert into logros_traducciones (es, idioma, texto)
select 'Habitual · ' || n.nombre_es, i.idioma, f.nombre || ' · ' || n2.nombre
  from _idi i join logros_familias_txt f on f.familia = 'partidos' and f.idioma = i.idioma
  cross join (select nivel, nombre nombre_es from logros_niveles_txt where idioma = 'es') n
  join logros_niveles_txt n2 on n2.nivel = n.nivel and n2.idioma = i.idioma
 where i.idioma <> 'es'
on conflict (es, idioma) do update set texto = excluded.texto;
update logros_catalogo set emoji = '⚡' where familia = 'clausulazo';

-- Métricas: correcciones y las nuevas
create or replace function metricas_logros(p_miembro uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_liga uuid; r record; a record; s record; v_racha int; v_juez int; v_vit int; v_mister int;
        t record; ap record; v_madr int; v_nota int; v_cap int; v_vet int; v_plenos int;
begin
  select liga_id into v_liga from miembros where id = p_miembro;
  select greatest(0, extract(day from now() - unido_en))::int into v_vet from miembros where id = p_miembro;
  select coalesce(sum(partidos), 0) partidos, coalesce(sum(goles), 0) goles, coalesce(sum(asistencias), 0) asist,
         coalesce(sum(mvps), 0) mvp, coalesce(sum(victorias), 0) victorias, coalesce(sum(derrotas), 0) derrotas
    into r from v_rendimiento where miembro_id = p_miembro;
  select coalesce(sum(aj.porterias_cero), 0) muro, coalesce(sum(aj.paradas_clave), 0) paradas,
         coalesce(sum(aj.penaltis_parados), 0) penparados, coalesce(sum(aj.autogoles), 0) autogol,
         coalesce(sum(aj.penaltis_fallados), 0) penfallo, coalesce(max(aj.goles), 0) noche,
         coalesce(max(aj.asistencias), 0) asistnoche
    into a from acta_jugador aj join partidos pa on pa.id = aj.partido_id
   where aj.miembro_id = p_miembro and pa.estado = 'cerrado';
  select coalesce(max(pf.total), 0) partidazo,
         count(*) filter (where pf.puesto between 1 and 3) podio,
         _max_racha(array_agg(pf.derrotas = 0 order by pa.fecha_hora)) invicto,
         _max_racha(array_agg(pf.victorias > pf.derrotas order by pa.fecha_hora)) imparable,
         _max_racha(array_agg(pf.derrotas > pf.victorias order by pa.fecha_hora)) gafe,
         _max_racha(array_agg(coalesce(aj.goles, 0) > 0 order by pa.fecha_hora)) olfato,
         _max_racha(array_agg(coalesce(aj.goles, 0) = 0 order by pa.fecha_hora)) sequia
    into s
    from puntos_fantasy pf join partidos pa on pa.id = pf.partido_id
    left join acta_jugador aj on aj.partido_id = pf.partido_id and aj.miembro_id = pf.miembro_id
   where pf.miembro_id = p_miembro and pa.estado = 'cerrado';
  -- Matrícula de honor: partidos cerrados con nota media (valoración general de los compañeros) de 8 o más
  select count(*) into v_nota from (
    select v.partido_id from valoraciones v join partidos pa on pa.id = v.partido_id
     where v.votado_id = p_miembro and v.aspecto = 'general' and pa.estado = 'cerrado'
     group by v.partido_id having avg(v.nota) >= 8) x;
  select _max_racha(array_agg(exists (select 1 from puntos_fantasy x where x.partido_id = pa.id and x.miembro_id = p_miembro)
                              order by pa.fecha_hora))
    into v_racha from partidos pa where pa.liga_id = v_liga and pa.estado = 'cerrado';
  select count(*) into v_juez from (
    select partido_id from votos_mvp where votante_id = p_miembro
    union select partido_id from valoraciones where votante_id = p_miembro
    union select partido_id from votos_podio where votante_id = p_miembro) x;
  select count(*) into v_vit from premios where miembro_id = p_miembro;
  select count(*) into v_mister from puntos_manager pm
   where pm.manager_id = p_miembro and pm.puntos > 0
     and pm.puntos = (select max(x.puntos) from puntos_manager x where x.partido_id = pm.partido_id);
  select count(*) filter (where tipo in ('compra', 'subasta', 'draft', 'clausula_pagada', 'oferta_pagada')) fichajes,
         count(*) filter (where tipo = 'clausula_pagada') clausulazo,
         count(*) filter (where tipo = 'clausula_cobrada') saqueado,
         count(*) filter (where tipo = 'subasta') subastas,
         count(*) filter (where tipo in ('venta', 'oferta_cobrada')) ventas
    into t from transacciones_fantasy where manager_id = p_miembro;
  select count(*) filter (where estado = 'ganada') pitoniso,
         coalesce(max(cuota_total) filter (where estado = 'ganada'), 0) suerte
    into ap from apuestas where miembro_id = p_miembro;
  select count(*) into v_plenos from quinielas where miembro_id = p_miembro and acierto = 'pleno';
  -- Madrugador: el primero en apuntarse (los fijos ya están en la lista: ni cuentan ni compiten)
  select count(*) into v_madr from convocatorias c join partidos pa on pa.id = c.partido_id
    join miembros mc on mc.id = c.miembro_id
   where c.miembro_id = p_miembro and pa.estado = 'cerrado' and c.estado = 'confirmado'
     and coalesce(c.rango, mc.rango) <> 'fijo'
     and not exists (select 1 from convocatorias o join miembros mo on mo.id = o.miembro_id
                      where o.partido_id = c.partido_id and o.miembro_id <> c.miembro_id
                        and coalesce(o.rango, mo.rango) <> 'fijo' and o.inscrito_en <= c.inscrito_en);
  select count(*) into v_cap from convocatorias c join partidos pa on pa.id = c.partido_id
   where c.miembro_id = p_miembro and c.capitan and pa.estado = 'cerrado';

  return jsonb_build_object(
    'goles', r.goles, 'asist', r.asist, 'noche', a.noche, 'asistnoche', a.asistnoche, 'olfato', s.olfato,
    'partidazo', s.partidazo,
    'muro', a.muro, 'paradas', a.paradas, 'penparados', a.penparados,
    'partidos', r.partidos, 'racha', coalesce(v_racha, 0), 'madrugador', v_madr, 'capitan', v_cap, 'veterano', v_vet,
    'victorias', r.victorias, 'invicto', s.invicto, 'imparable', s.imparable,
    'mvp', r.mvp, 'podio', s.podio, 'nota', v_nota, 'juez', v_juez, 'vitrina', v_vit,
    'autogol', a.autogol, 'penfallo', a.penfallo, 'derrotas', r.derrotas, 'gafe', s.gafe, 'sequia', s.sequia,
    'saqueado', t.saqueado,
    'mister', v_mister, 'fichajes', t.fichajes, 'clausulazo', t.clausulazo, 'ventas', t.ventas, 'subastas', t.subastas,
    'pitoniso', ap.pitoniso, 'suerte', ap.suerte, 'plenos', v_plenos);
end $$;
revoke execute on function metricas_logros(uuid) from public, anon, authenticated;
