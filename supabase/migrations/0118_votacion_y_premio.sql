-- 0118 · Una palabra para cada cosa en los avisos:
--  · «votación» (antes también «post-partido»)
--  · «premio» para lo que se reparte en la porra; «bote» es solo el dinero del equipo
do $mig$
declare v_def text; v_nuevo text; r record;
begin
  for r in select * from (values
      ('notif_partido', 'Post-partido abierto ⚽', 'Votación abierta ⚽'),
      ('enviar_recordatorios', 'Último aviso: post-partido', 'Último aviso: vota ya'),
      ('cerrar_post_partido', 'El partido no está en periodo post-partido', 'La votación de este partido no está abierta'),
      ('jugar_quiniela', 'El bote solo existe con la porra en dinero del Fantasy', 'Este premio solo existe con la porra en dinero del Fantasy'),
      ('jugar_quiniela', 'Entra en el Fantasy para jugar el bote', 'Entra en el Fantasy para jugar'),
      ('validar_modulo_bote', 'El bote no está activado en esta liga', 'El resultado exacto no está activado en esta liga'),
      ('liquidar_bote', '💰 ¡Bote repartido!', '💰 ¡Premio repartido!'),
      ('liquidar_bote', '💰 Bote desierto: se acumula', '💰 Nadie acertó: el premio se acumula'),
      ('liquidar_bote', '. Siguiente bote: ', '. Siguiente premio: ')) x(fn, antes, despues)
  loop
    select pg_get_functiondef(p.oid) into v_def from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.proname = r.fn and p.prokind = 'f';
    v_nuevo := replace(v_def, r.antes, r.despues);
    if v_def is null or v_nuevo = v_def then raise exception 'No encaja: % (%)', r.fn, r.antes; end if;
    execute v_nuevo;
  end loop;
end $mig$;

update avisos_traducciones a set patron = x.patron, plantilla = x.plantilla
  from (values
    (1, '^Post-partido abierto ⚽$', '^Votación abierta ⚽$', 'ca', 'Votació oberta ⚽'),
    (1, '^Post-partido abierto ⚽$', '^Votación abierta ⚽$', 'gl', 'Votación aberta ⚽'),
    (1, '^Post-partido abierto ⚽$', '^Votación abierta ⚽$', 'eu', 'Bozketa irekita ⚽'),
    (1, '^Post-partido abierto ⚽$', '^Votación abierta ⚽$', 'en', 'Voting is open ⚽'),
    (1, '^Post-partido abierto ⚽$', '^Votación abierta ⚽$', 'de', 'Abstimmung offen ⚽'),
    (1, '^Post-partido abierto ⚽$', '^Votación abierta ⚽$', 'it', 'Votazione aperta ⚽'),
    (1, '^Post-partido abierto ⚽$', '^Votación abierta ⚽$', 'nl', 'Stemming open ⚽'),
    (1, '^Post-partido abierto ⚽$', '^Votación abierta ⚽$', 'fr', 'Vote ouvert ⚽'),
    (33, '^Último aviso: post-partido$', '^Último aviso: vota ya$', 'ca', 'Últim avís: vota ja'),
    (33, '^Último aviso: post-partido$', '^Último aviso: vota ya$', 'gl', 'Último aviso: vota xa'),
    (33, '^Último aviso: post-partido$', '^Último aviso: vota ya$', 'eu', 'Azken abisua: bozkatu orain'),
    (33, '^Último aviso: post-partido$', '^Último aviso: vota ya$', 'en', 'Last call: vote now'),
    (33, '^Último aviso: post-partido$', '^Último aviso: vota ya$', 'de', 'Letzte Erinnerung: jetzt abstimmen'),
    (33, '^Último aviso: post-partido$', '^Último aviso: vota ya$', 'it', 'Ultimo avviso: vota ora'),
    (33, '^Último aviso: post-partido$', '^Último aviso: vota ya$', 'nl', 'Laatste herinnering: stem nu'),
    (33, '^Último aviso: post-partido$', '^Último aviso: vota ya$', 'fr', 'Dernier rappel : vote maintenant'),
    (-958, '^💰 ¡Bote repartido!$', '^💰 ¡Premio repartido!$', 'ca', '💰 Premi repartit!'),
    (-958, '^💰 ¡Bote repartido!$', '^💰 ¡Premio repartido!$', 'gl', '💰 Premio repartido!'),
    (-958, '^💰 ¡Bote repartido!$', '^💰 ¡Premio repartido!$', 'eu', '💰 Saria banatuta!'),
    (-958, '^💰 ¡Bote repartido!$', '^💰 ¡Premio repartido!$', 'en', '💰 Prize shared out!'),
    (-958, '^💰 ¡Bote repartido!$', '^💰 ¡Premio repartido!$', 'de', '💰 Gewinn verteilt!'),
    (-958, '^💰 ¡Bote repartido!$', '^💰 ¡Premio repartido!$', 'it', '💰 Premio distribuito!'),
    (-958, '^💰 ¡Bote repartido!$', '^💰 ¡Premio repartido!$', 'nl', '💰 Prijs verdeeld!'),
    (-958, '^💰 ¡Bote repartido!$', '^💰 ¡Premio repartido!$', 'fr', '💰 Gain partagé !'),
    (-956, '^💰 Bote desierto: se acumula$', '^💰 Nadie acertó: el premio se acumula$', 'ca', '💰 Ningú ho va encertar: el premi s''acumula'),
    (-956, '^💰 Bote desierto: se acumula$', '^💰 Nadie acertó: el premio se acumula$', 'gl', '💰 Ninguén acertou: o premio acumúlase'),
    (-956, '^💰 Bote desierto: se acumula$', '^💰 Nadie acertó: el premio se acumula$', 'eu', '💰 Inork ez du asmatu: saria metatzen da'),
    (-956, '^💰 Bote desierto: se acumula$', '^💰 Nadie acertó: el premio se acumula$', 'en', '💰 No winner: the prize rolls over'),
    (-956, '^💰 Bote desierto: se acumula$', '^💰 Nadie acertó: el premio se acumula$', 'de', '💰 Kein Treffer: der Gewinn wächst'),
    (-956, '^💰 Bote desierto: se acumula$', '^💰 Nadie acertó: el premio se acumula$', 'it', '💰 Nessun vincitore: il premio si accumula'),
    (-956, '^💰 Bote desierto: se acumula$', '^💰 Nadie acertó: el premio se acumula$', 'nl', '💰 Geen winnaar: de prijs groeit'),
    (-956, '^💰 Bote desierto: se acumula$', '^💰 Nadie acertó: el premio se acumula$', 'fr', '💰 Pas de gagnant : le gain s''accumule')
  ) x(orden, antes, patron, idioma, plantilla)
 where a.orden = x.orden and a.patron = x.antes and a.idioma = x.idioma;

update avisos_traducciones a set
  patron = replace(patron, 'Siguiente bote', 'Siguiente premio'),
  plantilla = replace(replace(replace(replace(replace(replace(replace(replace(plantilla,
    'Proper pot', 'Proper premi'), 'Seguinte bote', 'Seguinte premio'), 'Hurrengo potea', 'Hurrengo saria'),
    'Next jackpot', 'Next prize'), 'Nächster Jackpot', 'Nächster Gewinn'), 'Prossimo montepremi', 'Prossimo premio'),
    'Volgende pot', 'Volgende prijs'), 'Prochaine cagnotte', 'Prochain gain')
 where orden = -954;

update frases_humor f set texto = x.texto
  from (values
    ('post_partido', 'es', '📝 La votación te espera. Sé justo… o no'),
    ('post_partido', 'ca', '📝 La votació t''espera. Sigues just… o no'),
    ('post_partido', 'gl', '📝 A votación agárdate. Sé xusto… ou non'),
    ('post_partido', 'eu', '📝 Bozketa zure zain. Izan zuzena… edo ez'),
    ('post_partido', 'en', '📝 The vote awaits. Be fair… or not'),
    ('post_partido', 'de', '📝 Die Abstimmung wartet. Sei fair… oder nicht'),
    ('post_partido', 'it', '📝 La votazione ti aspetta. Sii giusto… o no'),
    ('post_partido', 'nl', '📝 De stemming wacht. Wees eerlijk… of niet'),
    ('post_partido', 'fr', '📝 Le vote t''attend. Sois juste… ou pas'),
    ('recordatorio_votar', 'es', '⏳ Se cierra la votación. No dejes que voten por ti'),
    ('recordatorio_votar', 'ca', '⏳ Es tanca la votació. No deixis que votin per tu'),
    ('recordatorio_votar', 'gl', '⏳ Péchase a votación. Non deixes que voten por ti'),
    ('recordatorio_votar', 'eu', '⏳ Bozketa ixten ari da. Ez utzi zure ordez bozkatzen'),
    ('recordatorio_votar', 'en', '⏳ Voting is closing. Don''t let others vote for you'),
    ('recordatorio_votar', 'de', '⏳ Die Abstimmung schließt. Lass nicht andere für dich abstimmen'),
    ('recordatorio_votar', 'it', '⏳ La votazione sta chiudendo. Non lasciar votare gli altri per te'),
    ('recordatorio_votar', 'nl', '⏳ De stemming sluit. Laat anderen niet voor je stemmen'),
    ('recordatorio_votar', 'fr', '⏳ Le vote ferme. Ne laisse pas les autres voter pour toi')
  ) x(tipo, idioma, texto)
 where f.tipo = x.tipo and f.idioma = x.idioma and f.n = 2;
