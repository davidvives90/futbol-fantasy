-- 0127 · Ganar una subasta avisa al momento, como que te superen (y como el clausulazo, que nunca se ha agrupado)
do $mig$
declare d text; n text;
begin
  d := pg_get_functiondef('notificar(uuid[],uuid,text,text,text,text)'::regprocedure);
  n := replace(d, E'      p_tipo := ''subasta_superada'';\n', E'      p_tipo := ''subasta_superada'';\n    elsif p_titulo = ''🔨 ¡Subasta ganada!'' then\n      p_tipo := ''subasta_ganada'';\n');
  if n = d then raise exception 'No encaja: notificar'; end if;
  execute n;
  d := pg_get_functiondef('categoria_aviso(text)'::regprocedure);
  n := replace(d, '''subasta_superada'',', '''subasta_superada'', ''subasta_ganada'',');
  if n = d then raise exception 'No encaja: categoria_aviso'; end if;
  execute n;
end $mig$;
