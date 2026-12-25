-- 0117: la cuota del torneo también se puede pagar con el bote de la liga: un gasto del bote y nadie paga nada.
alter table torneo_reparto drop constraint if exists torneo_reparto_metodo_check;
alter table torneo_reparto add constraint torneo_reparto_metodo_check check (metodo in ('iguales', 'fijos', 'partidos', 'mano', 'bote'));
alter table bote_movimientos add column if not exists torneo_equipo uuid references torneo_equipos(id) on delete set null;
create index if not exists bote_movimientos_torneo_equipo_ix on bote_movimientos (torneo_equipo) where torneo_equipo is not null;

do $mig$
declare d text; n text;
begin
  d := pg_get_functiondef('_torneo_reparto(uuid,text,uuid[],jsonb)'::regprocedure);
  n := replace(d, '  if p_metodo = ''mano'' then', '  if p_metodo = ''bote'' then
    v_rep := ''{}'';
  elsif p_metodo = ''mano'' then');
  if n = d then raise exception 'No encaja: _torneo_reparto'; end if;
  execute n;

  -- El saldo del bote se da sin contar lo que ya pagó por esta misma cuota
  d := pg_get_functiondef('torneo_cuentas_equipo(uuid,text,uuid[],jsonb)'::regprocedure);
  n := replace(d, '(''iguales'', ''fijos'', ''partidos'', ''mano'')', '(''iguales'', ''fijos'', ''partidos'', ''mano'', ''bote'')');
  n := replace(n, '''jugadores'', v_jug);', '''jugadores'', v_jug,
    ''bote_ya'', coalesce((select -sum(b.importe) from bote_movimientos b where b.torneo_equipo = p_equipo), 0),
    ''bote_saldo'', coalesce((select sum(b.importe) from bote_movimientos b where b.liga_id = e.liga_id and b.torneo_equipo is distinct from p_equipo), 0));');
  if n !~ 'bote_saldo' or n !~ '''mano'', ''bote''' then raise exception 'No encaja: torneo_cuentas_equipo'; end if;
  execute n;

  d := pg_get_functiondef('torneo_reparto_quitar(uuid)'::regprocedure);
  n := replace(d, '  delete from torneo_reparto', '  delete from bote_movimientos where torneo_equipo = p_equipo;
  delete from torneo_reparto');
  if n = d then raise exception 'No encaja: torneo_reparto_quitar'; end if;
  execute n;

  -- Un parámetro más (p_permitir_negativo): la función de antes se sustituye
  d := pg_get_functiondef('torneo_reparto_aplicar(uuid,text,uuid[],jsonb)'::regprocedure);
  n := replace(d, 'p_manual jsonb DEFAULT NULL::jsonb)', 'p_manual jsonb DEFAULT NULL::jsonb, p_permitir_negativo boolean DEFAULT false)');
  n := replace(n, '(''iguales'', ''fijos'', ''partidos'', ''mano'')', '(''iguales'', ''fijos'', ''partidos'', ''mano'', ''bote'')');
  n := replace(n, '  if v_suma = 0 then', '  if v_suma = 0 and p_metodo <> ''bote'' then');
  n := replace(n, '  delete from movimientos where torneo_equipo = p_equipo;
', '  delete from movimientos where torneo_equipo = p_equipo;
  delete from bote_movimientos where torneo_equipo = p_equipo;
  if p_metodo = ''bote'' then
    insert into bote_movimientos (liga_id, importe, origen, concepto, registrado_por, torneo_equipo)
    values (e.liga_id, -t.cuota_equipo, ''gasto'', left(''Inscripción '' || t.nombre, 80), mi_miembro(e.liga_id), p_equipo);
    perform _bote_no_negativo(e.liga_id, p_permitir_negativo);
  end if;
');
  if n !~ 'p_permitir_negativo boolean' or n !~ 'and p_metodo <> ''bote''' or n !~ 'insert into bote_movimientos' or n !~ '''mano'', ''bote''' then
    raise exception 'No encaja: torneo_reparto_aplicar';
  end if;
  drop function torneo_reparto_aplicar(uuid, text, uuid[], jsonb);
  execute n;
end $mig$;
revoke execute on function torneo_reparto_aplicar(uuid, text, uuid[], jsonb, boolean) from public, anon;
grant execute on function torneo_reparto_aplicar(uuid, text, uuid[], jsonb, boolean) to authenticated;
