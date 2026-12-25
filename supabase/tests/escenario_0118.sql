-- 0118 · «Votación» y «premio» en los avisos, en los 9 idiomas
\set ON_ERROR_STOP 1
reset role;
select t_check(traducir_aviso('Votación abierta ⚽', 'en') = 'Voting is open ⚽', 'votación abierta, en inglés');
select t_check(traducir_aviso('Último aviso: vota ya', 'ca') = 'Últim avís: vota ja', 'último aviso, en catalán');
select t_check(traducir_aviso('💰 Nadie acertó: el premio se acumula', 'fr') like '%le gain s''accumule', 'premio acumulado, en francés');
select t_check(traducir_aviso('1 plenos y 2 aciertos del 1X2 con el 3-1. Siguiente premio: 4 M', 'de') like '%Nächster Gewinn: 4 M', 'siguiente premio, en alemán');
select t_check(not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
  and pg_get_functiondef(p.oid) ~ 'Post-partido abierto|aviso: post-partido|ote repartido|ote desierto'), 'ningún aviso con las palabras antiguas');
select t_check(not exists (select 1 from frases_humor where texto ~* 'post-?part|nachbereitung|nabespreking|post-match|après-match|partida ostekoa'), 'ni en los avisos con humor');
select t_check((select count(*) from avisos_traducciones where patron in ('^Votación abierta ⚽$', '^Último aviso: vota ya$', '^💰 ¡Premio repartido!$', '^💰 Nadie acertó: el premio se acumula$')) = 32, 'los 4 avisos en 8 idiomas');
