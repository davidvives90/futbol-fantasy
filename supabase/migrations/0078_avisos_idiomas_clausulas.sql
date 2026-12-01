-- 0078: avisos nuevos traducidos a todos los idiomas (clausulazo, subastas, draft, porra, recordatorios…)
-- y clausulazos bloqueados el día de partido hasta que acaba.

-- Traducciones de los avisos nuevos (orden negativo: van antes que los patrones generales).
delete from avisos_traducciones where orden < 0;
insert into avisos_traducciones (orden, patron, idioma, plantilla)
select v.o, v.p, l.idioma, v.t[l.n]
  from (values
(-1000, '^💥 ¡ZAS, CLAUSULAZO!$', array['💥 ZAS, CLAUSULÀS!', '💥 ZAS, CLAUSULAZO!', '💥 ZAPLA, KLAUSULA-KOLPEA!', '💥 BOOM, CLAUSE RAID!', '💥 ZACK, KLAUSEL-COUP!', '💥 ZAC, CLAUSOLONE!', '💥 BAM, CLAUSULESTUNT!', '💥 PAF, COUP DE LA CLAUSE !']),
(-999, '^💥 CLAUSULAZO, EN TU CARA$', array['💥 CLAUSULÀS, A LA TEVA CARA', '💥 CLAUSULAZO, NA TÚA CARA', '💥 KLAUSULA-KOLPEA, ZURE AURPEGIAN', '💥 CLAUSE RAID, IN YOUR FACE', '💥 KLAUSEL-COUP, VOLL INS GESICHT', '💥 CLAUSOLONE, IN FACCIA', '💥 CLAUSULESTUNT, IN JE GEZICHT', '💥 COUP DE LA CLAUSE, EN PLEINE FIGURE']),
(-998, '^💥 ¡Clausulazo! Te lo han robado$', array['💥 Clausulàs! Te l’han robat', '💥 Clausulazo! Roubáronchelo', '💥 Klausula-kolpea! Lapurtu egin dizute', '💥 Clause raid! They stole him from you', '💥 Klausel-Coup! Er wurde dir geklaut', '💥 Clausolone! Te l’hanno rubato', '💥 Clausulestunt! Hij is van je gestolen', '💥 Coup de la clause ! On te l’a volé']),
(-997, '^(.+) te ha quitado a (.+) pagando su cláusula: (.+) M para ti$', array['\1 t’ha pres \2 pagant la seva clàusula: \3 M per a tu', '\1 quitouche a \2 pagando a súa cláusula: \3 M para ti', '\1(e)k \2 kendu dizu bere klausula ordainduta: \3 M zuretzat', '\1 took \2 from you by paying the release clause: \3 M for you', '\1 hat dir \2 per Ausstiegsklausel weggeschnappt: \3 M für dich', '\1 ti ha portato via \2 pagando la clausola: \3 M per te', '\1 heeft \2 van je afgepakt door de clausule te betalen: \3 M voor jou', '\1 t’a pris \2 en payant sa clause : \3 M pour toi']),
(-996, '^¿Vienes al partido\? ⚽$', array['Véns al partit? ⚽', 'Vés ao partido? ⚽', 'Partidara zatoz? ⚽', 'Are you coming to the match? ⚽', 'Kommst du zum Spiel? ⚽', 'Vieni alla partita? ⚽', 'Kom je naar de wedstrijd? ⚽', 'Tu viens au match ? ⚽']),
(-995, '^Partido del (.+): responde con un toque$', array['Partit del \1: respon amb un toc', 'Partido do \1: responde cun toque', '\1ko partida: erantzun ukitu batekin', 'Match on \1: reply with one tap', 'Spiel am \1: antworte mit einem Tipp', 'Partita del \1: rispondi con un tocco', 'Wedstrijd van \1: antwoord met één tik', 'Match du \1 : réponds en un geste']),
(-994, '^¿Vienes\? Confirma tu plaza ⚽$', array['Véns? Confirma la teva plaça ⚽', 'Vés? Confirma a túa praza ⚽', 'Zatoz? Berretsi zure tokia ⚽', 'Coming? Confirm your spot ⚽', 'Kommst du? Bestätige deinen Platz ⚽', 'Vieni? Conferma il tuo posto ⚽', 'Kom je? Bevestig je plek ⚽', 'Tu viens ? Confirme ta place ⚽']),
(-993, '^Último aviso ⏰$', array['Últim avís ⏰', 'Último aviso ⏰', 'Azken abisua ⏰', 'Last call ⏰', 'Letzte Erinnerung ⏰', 'Ultimo avviso ⏰', 'Laatste oproep ⏰', 'Dernier rappel ⏰']),
(-992, '^El partido es a las (.+)\. ¿Vienes o no\?$', array['El partit és a les \1. Véns o no?', 'O partido é ás \1. Vés ou non?', 'Partida \1etan da. Zatoz ala ez?', 'The match is at \1. Coming or not?', 'Das Spiel ist um \1. Kommst du oder nicht?', 'La partita è alle \1. Vieni o no?', 'De wedstrijd is om \1. Kom je of niet?', 'Le match est à \1. Tu viens ou pas ?']),
(-991, '^¡Falta 1 para el partido!$', array['Falta 1 per al partit!', 'Falta 1 para o partido!', 'Bat falta da partidarako!', '1 player short for the match!', 'Es fehlt 1 fürs Spiel!', 'Manca 1 per la partita!', 'Er ontbreekt er 1 voor de wedstrijd!', 'Il en manque 1 pour le match !']),
(-990, '^¡Faltan ([0-9]+) para el partido!$', array['Falten \1 per al partit!', 'Faltan \1 para o partido!', '\1 falta dira partidarako!', '\1 players short for the match!', 'Es fehlen \1 fürs Spiel!', 'Ne mancano \1 per la partita!', 'Er ontbreken er \1 voor de wedstrijd!', 'Il en manque \1 pour le match !']),
(-989, '^Hoy a las (.+)\. ¿Te apuntas\?$', array['Avui a les \1. T’hi apuntes?', 'Hoxe ás \1. Apúntaste?', 'Gaur \1etan. Izena ematen duzu?', 'Today at \1. Are you in?', 'Heute um \1. Bist du dabei?', 'Oggi alle \1. Ci stai?', 'Vandaag om \1. Doe je mee?', 'Aujourd’hui à \1. Tu en es ?']),
(-988, '^¡Falta tu voto! 🗳️$', array['Falta el teu vot! 🗳️', 'Falta o teu voto! 🗳️', 'Zure botoa falta da! 🗳️', 'Your vote is missing! 🗳️', 'Deine Stimme fehlt! 🗳️', 'Manca il tuo voto! 🗳️', 'Jouw stem ontbreekt! 🗳️', 'Il manque ton vote ! 🗳️']),
(-987, '^Vota a tus compañeros del partido del (.+) antes de que cierre$', array['Vota els teus companys del partit del \1 abans que tanqui', 'Vota os teus compañeiros do partido do \1 antes de que peche', 'Bozkatu \1ko partidako zure lagunak itxi aurretik', 'Rate your teammates from the \1 match before it closes', 'Bewerte deine Mitspieler vom Spiel am \1, bevor es schließt', 'Vota i tuoi compagni della partita del \1 prima che chiuda', 'Beoordeel je medespelers van de wedstrijd van \1 voordat het sluit', 'Note tes coéquipiers du match du \1 avant la clôture']),
(-986, '^⚡ Jornada de puntos dobles$', array['⚡ Jornada de punts dobles', '⚡ Xornada de puntos dobres', '⚡ Puntu bikoitzeko jardunaldia', '⚡ Double points round', '⚡ Spieltag mit doppelten Punkten', '⚡ Giornata a punti doppi', '⚡ Speelronde met dubbele punten', '⚡ Journée à points doubles']),
(-985, '^⚽ Jornada de goles dobles$', array['⚽ Jornada de gols dobles', '⚽ Xornada de goles dobres', '⚽ Gol bikoitzeko jardunaldia', '⚽ Double goals round', '⚽ Spieltag mit doppelten Toren', '⚽ Giornata a gol doppi', '⚽ Speelronde met dubbele goals', '⚽ Journée à buts doubles']),
(-984, '^Los puntos de los mánagers valen el doble en el próximo partido$', array['Els punts dels mànagers valen el doble al proper partit', 'Os puntos dos mánagers valen o dobre no próximo partido', 'Mánagerren puntuek bikoitza balio dute hurrengo partidan', 'Managers’ points count double in the next match', 'Die Manager-Punkte zählen im nächsten Spiel doppelt', 'I punti dei manager valgono doppio nella prossima partita', 'Managerpunten tellen dubbel in de volgende wedstrijd', 'Les points des managers comptent double au prochain match']),
(-983, '^Cada gol vale el doble$', array['Cada gol val el doble', 'Cada gol vale o dobre', 'Gol bakoitzak bikoitza balio du', 'Every goal counts double', 'Jedes Tor zählt doppelt', 'Ogni gol vale doppio', 'Elk doelpunt telt dubbel', 'Chaque but compte double']),
(-982, '^⏱️ Te toca en el draft$', array['⏱️ Et toca al draft', '⏱️ Tócache no draft', '⏱️ Zure txanda draftean', '⏱️ Your turn in the draft', '⏱️ Du bist dran im Draft', '⏱️ Tocca a te nel draft', '⏱️ Jij bent aan de beurt in de draft', '⏱️ À toi de jouer dans la draft']),
(-981, '^Elige tu jugador$', array['Tria el teu jugador', 'Escolle o teu xogador', 'Aukeratu zure jokalaria', 'Pick your player', 'Wähle deinen Spieler', 'Scegli il tuo giocatore', 'Kies je speler', 'Choisis ton joueur']),
(-980, '^✅ Draft terminado$', array['✅ Draft acabat', '✅ Draft rematado', '✅ Drafta amaituta', '✅ Draft finished', '✅ Draft beendet', '✅ Draft terminato', '✅ Draft afgelopen', '✅ Draft terminée']),
(-979, '^Ya puedes fichar en el mercado y hacer tu alineación$', array['Ja pots fitxar al mercat i fer la teva alineació', 'Xa podes fichar no mercado e facer a túa aliñación', 'Orain merkatuan fitxatu eta zure hamaikakoa egin dezakezu', 'You can now sign players in the market and set your line-up', 'Du kannst jetzt auf dem Markt verpflichten und aufstellen', 'Ora puoi acquistare sul mercato e fare la formazione', 'Je kunt nu kopen op de markt en je opstelling maken', 'Tu peux maintenant recruter sur le marché et faire ta compo']),
(-978, '^🎲 ¡Empieza el draft!$', array['🎲 Comença el draft!', '🎲 Comeza o draft!', '🎲 Drafta hasten da!', '🎲 The draft begins!', '🎲 Der Draft beginnt!', '🎲 Inizia il draft!', '🎲 De draft begint!', '🎲 La draft commence !']),
(-977, '^Elige por turnos: ([0-9]+) rondas\. Primero: (.+)$', array['Trieu per torns: \1 rondes. Primer: \2', 'Escollede por quendas: \1 roldas. Primeiro: \2', 'Txandaka aukeratu: \1 txanda. Lehena: \2', 'Pick in turns: \1 rounds. First: \2', 'Wählt reihum: \1 Runden. Zuerst: \2', 'Scegliete a turno: \1 round. Primo: \2', 'Kies om de beurt: \1 rondes. Eerst: \2', 'Choisissez à tour de rôle : \1 tours. D’abord : \2']),
(-976, '^🔨 Nueva subasta$', array['🔨 Nova subhasta', '🔨 Nova poxa', '🔨 Enkante berria', '🔨 New auction', '🔨 Neue Auktion', '🔨 Nuova asta', '🔨 Nieuwe veiling', '🔨 Nouvelle enchère']),
(-975, '^Sale un jugador a subasta\. ¡Puja antes de que cierre!$', array['Surt un jugador a subhasta. Licita abans que tanqui!', 'Sae un xogador a poxa. Poxa antes de que peche!', 'Jokalari bat enkantean. Eskaini itxi aurretik!', 'A player is up for auction. Bid before it closes!', 'Ein Spieler wird versteigert. Biete, bevor es endet!', 'Un giocatore va all’asta. Offri prima che chiuda!', 'Er wordt een speler geveild. Bied voordat het sluit!', 'Un joueur est aux enchères. Enchéris avant la clôture !']),
(-974, '^([0-9]+) jugadores salen a subasta\. ¡Puja antes de que cierren!$', array['\1 jugadors surten a subhasta. Licita abans que tanquin!', '\1 xogadores saen a poxa. Poxa antes de que pechen!', '\1 jokalari enkantean. Eskaini itxi aurretik!', '\1 players are up for auction. Bid before they close!', '\1 Spieler werden versteigert. Biete, bevor es endet!', '\1 giocatori vanno all’asta. Offri prima che chiudano!', '\1 spelers worden geveild. Bied voordat het sluit!', '\1 joueurs sont aux enchères. Enchéris avant la clôture !']),
(-973, '^🔨 Te han superado$', array['🔨 T’han superat', '🔨 Superáronte', '🔨 Gainditu zaituzte', '🔨 You’ve been outbid', '🔨 Du wurdest überboten', '🔨 Ti hanno superato', '🔨 Je bent overboden', '🔨 Tu as été surenchéri']),
(-972, '^Han pujado (.+) M por (.+)$', array['Han licitat \1 M per \2', 'Poxaron \1 M por \2', '\1 M eskaini dituzte \2(r)en truke', 'Someone bid \1 M for \2', 'Jemand hat \1 M für \2 geboten', 'Hanno offerto \1 M per \2', 'Er is \1 M geboden voor \2', 'Quelqu’un a offert \1 M pour \2']),
(-971, '^🔨 ¡Subasta ganada!$', array['🔨 Subhasta guanyada!', '🔨 Poxa gañada!', '🔨 Enkantea irabazita!', '🔨 Auction won!', '🔨 Auktion gewonnen!', '🔨 Asta vinta!', '🔨 Veiling gewonnen!', '🔨 Enchère gagnée !']),
(-970, '^(.+) es tuyo por (.+) M$', array['\1 és teu per \2 M', '\1 é teu por \2 M', '\1 zurea da \2 M-tan', '\1 is yours for \2 M', '\1 gehört dir für \2 M', '\1 è tuo per \2 M', '\1 is van jou voor \2 M', '\1 est à toi pour \2 M']),
(-969, '^(.+) subasta a (.+) desde (.+) M$', array['\1 subhasta \2 des de \3 M', '\1 poxa a \2 desde \3 M', '\1(e)k \2 enkantean jarri du \3 M-tik', '\1 is auctioning \2 from \3 M', '\1 versteigert \2 ab \3 M', '\1 mette all’asta \2 da \3 M', '\1 veilt \2 vanaf \3 M', '\1 met \2 aux enchères à partir de \3 M']),
(-968, '^🔨 Subasta sin pujas$', array['🔨 Subhasta sense licitacions', '🔨 Poxa sen poxas', '🔨 Eskaintzarik gabeko enkantea', '🔨 Auction with no bids', '🔨 Auktion ohne Gebote', '🔨 Asta senza offerte', '🔨 Veiling zonder biedingen', '🔨 Enchère sans offres']),
(-967, '^(.+) sigue en tu equipo$', array['\1 continua al teu equip', '\1 segue no teu equipo', '\1 zure taldean jarraitzen du', '\1 stays in your team', '\1 bleibt in deinem Team', '\1 resta nella tua squadra', '\1 blijft in je team', '\1 reste dans ton équipe']),
(-966, '^🔨 Subasta vendida$', array['🔨 Subhasta venuda', '🔨 Poxa vendida', '🔨 Enkantea salduta', '🔨 Auction sold', '🔨 Auktion verkauft', '🔨 Asta venduta', '🔨 Veiling verkocht', '🔨 Enchère vendue']),
(-965, '^(.+) vendido por (.+) M$', array['\1 venut per \2 M', '\1 vendido por \2 M', '\1 \2 M-tan salduta', '\1 sold for \2 M', '\1 für \2 M verkauft', '\1 venduto per \2 M', '\1 verkocht voor \2 M', '\1 vendu pour \2 M']),
(-964, '^🎯 ¡Porra ganada!$', array['🎯 Porra guanyada!', '🎯 Porra gañada!', '🎯 Porra irabazita!', '🎯 Prediction won!', '🎯 Tipp gewonnen!', '🎯 Pronostico vinto!', '🎯 Voorspelling gewonnen!', '🎯 Pronostic gagné !']),
(-963, '^🛡️ Porra: recuperas algo$', array['🛡️ Porra: recuperes alguna cosa', '🛡️ Porra: recuperas algo', '🛡️ Porra: zerbait berreskuratzen duzu', '🛡️ Prediction: you get something back', '🛡️ Tipp: du bekommst etwas zurück', '🛡️ Pronostico: recuperi qualcosa', '🛡️ Voorspelling: je krijgt iets terug', '🛡️ Pronostic : tu récupères quelque chose']),
(-962, '^❌ Porra perdida$', array['❌ Porra perduda', '❌ Porra perdida', '❌ Porra galduta', '❌ Prediction lost', '❌ Tipp verloren', '❌ Pronostico perso', '❌ Voorspelling verloren', '❌ Pronostic perdu']),
(-961, '^Cobras (.+) M$', array['Cobres \1 M', 'Cobras \1 M', '\1 M kobratzen dituzu', 'You get \1 M', 'Du bekommst \1 M', 'Incassi \1 M', 'Je krijgt \1 M', 'Tu touches \1 M']),
(-960, '^Cobras (.+) pts$', array['Cobres \1 punts', 'Cobras \1 puntos', '\1 puntu kobratzen dituzu', 'You get \1 pts', 'Du bekommst \1 Pkt.', 'Incassi \1 punti', 'Je krijgt \1 ptn', 'Tu touches \1 pts']),
(-959, '^Esta vez no ha habido suerte$', array['Aquesta vegada no hi ha hagut sort', 'Esta vez non houbo sorte', 'Oraingoan ez da zorterik izan', 'No luck this time', 'Diesmal kein Glück', 'Stavolta niente fortuna', 'Deze keer geen geluk', 'Pas de chance cette fois']),
(-958, '^💰 ¡Bote repartido!$', array['💰 Pot repartit!', '💰 Bote repartido!', '💰 Potea banatuta!', '💰 Jackpot shared out!', '💰 Jackpot verteilt!', '💰 Montepremi distribuito!', '💰 Pot verdeeld!', '💰 Cagnotte partagée !']),
(-957, '^💰 Bote: premio por el 1X2$', array['💰 Pot: premi per l’1X2', '💰 Bote: premio polo 1X2', '💰 Potea: saria 1X2agatik', '💰 Jackpot: prize for the 1X2', '💰 Jackpot: Preis für das 1X2', '💰 Montepremi: premio per l’1X2', '💰 Pot: prijs voor de 1X2', '💰 Cagnotte : prix pour le 1N2']),
(-956, '^💰 Bote desierto: se acumula$', array['💰 Pot desert: s’acumula', '💰 Bote deserto: acumúlase', '💰 Potea hutsik: metatzen da', '💰 No winner: the jackpot rolls over', '💰 Kein Gewinner: der Jackpot wächst', '💰 Nessun vincitore: il montepremi si accumula', '💰 Geen winnaar: de pot groeit', '💰 Pas de gagnant : la cagnotte s’accumule']),
(-955, '^Nadie acertó el (.+)\. El próximo partido hay (.+) M en juego$', array['Ningú no va encertar el \1. Al proper partit hi ha \2 M en joc', 'Ninguén acertou o \1. No próximo partido hai \2 M en xogo', 'Inork ez du \1 asmatu. Hurrengo partidan \2 M daude jokoan', 'Nobody got the \1. Next match: \2 M up for grabs', 'Niemand hat das \1 getippt. Im nächsten Spiel geht es um \2 M', 'Nessuno ha indovinato il \1. Alla prossima partita ci sono \2 M in palio', 'Niemand had de \1. Volgende wedstrijd: \2 M in de pot', 'Personne n’a trouvé le \1. Au prochain match, \2 M en jeu']),
(-954, '^([0-9]+) plenos y ([0-9]+) aciertos del 1X2 con el (.+)\. Siguiente bote: (.+) M$', array['\1 plens i \2 encerts de l’1X2 amb el \3. Proper pot: \4 M', '\1 plenos e \2 acertos do 1X2 co \3. Seguinte bote: \4 M', '\1 asmatze oso eta \2 1X2 asmatze \3rekin. Hurrengo potea: \4 M', '\1 exact scores and \2 correct 1X2 with \3. Next jackpot: \4 M', '\1 Volltreffer und \2 richtige 1X2 mit \3. Nächster Jackpot: \4 M', '\1 risultati esatti e \2 1X2 indovinati con il \3. Prossimo montepremi: \4 M', '\1 exacte uitslagen en \2 goede 1X2 met \3. Volgende pot: \4 M', '\1 scores exacts et \2 bons 1N2 avec le \3. Prochaine cagnotte : \4 M']),
(-953, '^Cuota del mes$', array['Quota del mes', 'Cota do mes', 'Hileko kuota', 'Monthly fee', 'Monatsbeitrag', 'Quota del mese', 'Maandbijdrage', 'Cotisation du mois']),
(-952, '^Se ha apuntado la cuota de (.+): (.+) €$', array['S’ha apuntat la quota de \1: \2 €', 'Apuntouse a cota de \1: \2 €', '\1(e)ko kuota idatzi da: \2 €', 'The fee for \1 has been recorded: \2 €', 'Der Beitrag für \1 wurde eingetragen: \2 €', 'È stata registrata la quota di \1: \2 €', 'De bijdrage voor \1 is genoteerd: \2 €', 'La cotisation de \1 a été enregistrée : \2 €'])
) v(o, p, t)
  cross join unnest(array['ca','gl','eu','en','de','it','nl','fr']) with ordinality l(idioma, n);

-- ───────────── Día de partido: sin clausulazos hasta que acabe ─────────────
-- Devuelve hasta cuándo están bloqueadas las cláusulas en la liga (null = se pueden pagar).
create or replace function clausulas_bloqueadas_hasta(p_liga uuid) returns timestamptz
language sql stable security definer set search_path = public as $$
  select max(p.fecha_hora + make_interval(mins => coalesce(l.duracion_partido_min, 60)))
    from partidos p join ligas l on l.id = p.liga_id
   where p.liga_id = p_liga and p.estado not in ('cancelado')
     and (p.fecha_hora at time zone 'Europe/Madrid')::date = (now() at time zone 'Europe/Madrid')::date
     and now() < p.fecha_hora + make_interval(mins => coalesce(l.duracion_partido_min, 60))
$$;
grant execute on function clausulas_bloqueadas_hasta(uuid) to authenticated;

create or replace function pagar_clausula(p_ficha uuid) returns numeric
language plpgsql security definer set search_path = public as $$
declare f fichas; v_m uuid; v_imp numeric; v_saldo numeric; v_dueno uuid; v_hasta timestamptz;
begin
  perform caducar_protecciones();
  select * into f from fichas where id = p_ficha for update;
  if not found then raise exception 'Ficha no encontrada'; end if;
  v_m := mi_miembro(f.liga_id);
  if v_m is null then raise exception 'No perteneces a esta liga'; end if;
  if f.propietario_id is null then raise exception 'Esa ficha está libre: cómprala en el mercado'; end if;
  if f.propietario_id = v_m then raise exception 'Esa ficha ya es tuya'; end if;
  perform exigir_mercado_abierto(f.liga_id);
  v_hasta := clausulas_bloqueadas_hasta(f.liga_id);
  if v_hasta is not null then
    raise exception 'Hoy hay partido: los clausulazos se abren cuando acabe (a las %)',
      to_char(v_hasta at time zone 'Europe/Madrid', 'HH24:MI');
  end if;
  if f.protegida_hasta is not null and f.protegida_hasta > now() then
    raise exception 'Ficha protegida: se fichó hace poco y no se puede clausular hasta el %', fecha_corta(f.protegida_hasta);
  end if;
  if f.protegida_hasta is null and f.protegida_jornadas > 0 then
    raise exception 'Ficha protegida: se adquirió hace poco y no se puede clausular todavía';
  end if;
  if ficha_cedida(p_ficha) then raise exception 'Está cedida esta jornada: no se puede clausular'; end if;
  perform asegurar_manager(f.liga_id, v_m);
  perform validar_hueco(f.liga_id, v_m, f.jugador_id);
  v_dueno := f.propietario_id;
  v_imp := clausula_efectiva(p_ficha);
  v_saldo := mover_saldo(f.liga_id, v_m, -v_imp, 'clausula_pagada', f.jugador_id);
  perform mover_saldo(f.liga_id, v_dueno, v_imp, 'clausula_cobrada', f.jugador_id);
  perform transferir_ficha(p_ficha, v_m, v_imp);
  return v_saldo;
end $$;
