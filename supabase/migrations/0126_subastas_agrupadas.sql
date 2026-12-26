-- 0126 · Subastas: un solo aviso al día por persona, con todas sus ligas (empiezan, ganadas, vendidas, retiradas…).
-- Que te superen en una puja sigue avisando al momento, porque hay que reaccionar.

create or replace function _avisar_subasta(p_perfil uuid, p_liga uuid, p_titulo text, p_cuerpo text, p_ruta text) returns void
language plpgsql security definer set search_path = public as $$
declare v_idi text; v_humor boolean; v_linea text; v_frase text; a notificaciones;
begin
  if p_perfil is null then return; end if;
  select coalesce(idioma, 'es'), coalesce(avisos_humor, true) into v_idi, v_humor from perfiles where id = p_perfil;
  v_idi := coalesce(v_idi, 'es');
  -- «Partit de dilluns: 5 jugadores salen a subasta» (sin la coletilla de «¡Puja antes de que cierren!»)
  v_linea := coalesce((select nombre || ': ' from ligas where id = p_liga), '')
             || regexp_replace(traducir_aviso(coalesce(p_cuerpo, ''), v_idi), '\. .*$', '');
  select * into a from notificaciones
   where perfil_id = p_perfil and tipo = 'subasta'
     and (creado_en at time zone 'Europe/Madrid')::date = (now() at time zone 'Europe/Madrid')::date
   order by creado_en desc limit 1 for update;
  if found then
    if v_linea = any (string_to_array(a.cuerpo, E'\n')) then return; end if;
    update notificaciones set titulo = '🔨 ' || traducir_aviso('Subastas de hoy', v_idi), cuerpo = a.cuerpo || E'\n' || v_linea,
           creado_en = now(), leida = false
     where id = a.id;
    return;
  end if;
  if p_titulo = '🔨 Nueva subasta' and v_humor and coalesce((select avisos_humor from ligas where id = p_liga), true) then
    select texto into v_frase from frases_humor where tipo = 'subasta' and idioma = v_idi order by random() limit 1;
  end if;
  insert into notificaciones (perfil_id, liga_id, tipo, titulo, cuerpo, ruta)
  values (p_perfil, p_liga, 'subasta', coalesce(v_frase, traducir_aviso(p_titulo, v_idi)), v_linea, p_ruta);
end $$;
revoke execute on function _avisar_subasta(uuid, uuid, text, text, text) from public, anon, authenticated;

do $mig$
declare d text; n text;
begin
  d := pg_get_functiondef('notificar(uuid[],uuid,text,text,text,text)'::regprocedure);
  n := regexp_replace(d, '\nbegin\n', E'\nbegin
  -- 0126: las subastas van juntas en un aviso al día; solo «Te han superado» sale aparte y al momento
  if p_tipo = ''subasta'' then
    if p_titulo = ''🔨 Te han superado'' then
      p_tipo := ''subasta_superada'';
    else
      select count(_avisar_subasta(d.u, p_liga, p_titulo, p_cuerpo, p_ruta)) into k
        from (select distinct u from unnest(p_perfiles) u where u is not null) d;
      return k;
    end if;
  end if;\n');
  if n = d then raise exception 'No encaja: notificar'; end if;
  execute n;
  d := pg_get_functiondef('categoria_aviso(text)'::regprocedure);
  n := replace(d, '''subasta'',', '''subasta'', ''subasta_superada'',');
  if n = d then raise exception 'No encaja: categoria_aviso'; end if;
  execute n;
end $mig$;

insert into avisos_traducciones (idioma, orden, patron, plantilla)
select i, -1323, '^Subastas de hoy$', t from unnest(array['ca', 'gl', 'eu', 'en', 'de', 'it', 'nl', 'fr'],
  array['Subhastes d''avui', 'Poxas de hoxe', 'Gaurko enkanteak', 'Today''s auctions', 'Auktionen von heute', 'Aste di oggi', 'Veilingen van vandaag', 'Enchères du jour']) as x(i, t);
