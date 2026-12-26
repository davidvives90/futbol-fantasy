-- 0123 · Con la porra apagada en toda la app, sus logros no se enseñan (los conseguidos se conservan)
do $mig$
declare d text; n text;
begin
  d := pg_get_functiondef('logros_perfil(uuid,text)'::regprocedure);
  n := replace(d, '(select count(*) from logros_catalogo)', '(select count(*) from logros_catalogo where categoria <> ''porra'' or porra_global())');
  n := regexp_replace(n, 'where l\.miembro_id = any\(v_ids\)\),(\s+)''ligas''', 'where l.miembro_id = any(v_ids) and (c.categoria <> ''porra'' or porra_global())),\1''ligas''');
  n := replace(n, 'nv.idioma = v_idi));', 'nv.idioma = v_idi where c.categoria <> ''porra'' or porra_global()));');
  if length(n) < length(d) + 120 then raise exception 'No encaja: logros_perfil'; end if;
  execute n;
end $mig$;
