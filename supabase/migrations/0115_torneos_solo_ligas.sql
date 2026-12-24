-- 0115: en un torneo solo entran ligas de la app. Se acabaron los equipos sueltos (solo un nombre, sin plantilla).
-- Un equipo cuya liga se borra después conserva su nombre en los resultados, pero no pasa a la temporada siguiente.
do $mig$
declare d text; n text;
begin
  d := pg_get_functiondef('inscribir_equipo(text,text,uuid)'::regprocedure);
  n := replace(d, '  if p_liga is not null then
    perform exigir_admin(p_liga);', '  if p_liga is null then raise exception ''En los torneos solo pueden entrar ligas de la app''; end if;
  if p_liga is not null then
    perform exigir_admin(p_liga);');
  if n = d then raise exception 'No encaja: inscribir_equipo'; end if;
  execute n;

  d := pg_get_functiondef((select oid from pg_proc where proname = 'torneo_nueva_temporada' and pronamespace = 'public'::regnamespace));
  n := replace(d, '    select * into e from torneo_equipos where id = k::uuid;
', '    select * into e from torneo_equipos where id = k::uuid;
    if e.liga_id is null then continue; end if;
');
  if n = d then raise exception 'No encaja: torneo_nueva_temporada'; end if;
  execute n;
end $mig$;
