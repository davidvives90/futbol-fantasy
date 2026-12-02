-- 0081: el dinero de las pujas queda retenido.
-- Lo que tienes pujado en subastas abiertas no se puede volver a pujar en otra: no se puede pujar por encima del
-- dinero que de verdad tienes. En la subasta ciega cuenta toda tu puja; en la abierta, solo si vas ganando
-- (si te superan, ese dinero vuelve a estar libre). Retirar la puja (en la ciega) libera el dinero.

create or replace function saldo_retenido(p_liga uuid, p_manager uuid, p_excepto uuid default null)
returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(p.importe), 0)
    from pujas p join subastas s on s.id = p.subasta_id
   where s.liga_id = p_liga and s.estado = 'abierta' and p.manager_id = p_manager
     and (p_excepto is null or s.id <> p_excepto)
     and (s.tipo = 'ciega'
          or p.manager_id = (select x.manager_id from pujas x where x.subasta_id = s.id order by x.importe desc, x.creada_en limit 1))
$$;
revoke all on function saldo_retenido(uuid, uuid, uuid) from public, anon, authenticated;

/** Mi dinero en el Fantasy: total, lo comprometido en pujas y lo que queda libre. */
create or replace function mi_saldo_fantasy(p_liga uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_m uuid; v_saldo numeric; v_ret numeric;
begin
  v_m := mi_miembro(p_liga);
  if v_m is null then raise exception 'No perteneces a esta liga'; end if;
  select saldo into v_saldo from fantasy_managers where liga_id = p_liga and miembro_id = v_m;
  v_ret := saldo_retenido(p_liga, v_m);
  return jsonb_build_object('saldo', coalesce(v_saldo, 0), 'retenido', v_ret, 'disponible', coalesce(v_saldo, 0) - v_ret);
end $$;
grant execute on function mi_saldo_fantasy(uuid) to authenticated;

create or replace function pujar(p_subasta uuid, p_importe numeric)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s subastas; l ligas; v_m uuid; v_saldo numeric; v_mejor numeric; v_lider uuid; v_min numeric; v_imp numeric;
        v_ret numeric;
begin
  select * into s from subastas where id = p_subasta for update;
  if not found then raise exception 'Subasta no encontrada'; end if;
  if s.estado <> 'abierta' or now() >= s.cierra_en then raise exception 'La subasta ya está cerrada'; end if;
  select * into l from ligas where id = s.liga_id;
  v_m := mi_miembro(s.liga_id);
  if v_m is null then raise exception 'No perteneces a esta liga'; end if;
  if v_m = s.vendedor_id then raise exception 'No puedes pujar por tu propio jugador'; end if;
  perform asegurar_manager(s.liga_id, v_m);
  perform validar_hueco(s.liga_id, v_m, s.jugador_id);
  v_imp := round(p_importe, 2);
  if v_imp < s.precio_salida then raise exception 'La puja mínima es % M', s.precio_salida; end if;
  select saldo into v_saldo from fantasy_managers where liga_id = s.liga_id and miembro_id = v_m for update;
  if v_imp > v_saldo then raise exception 'No tienes saldo suficiente: tienes % M', v_saldo; end if;
  -- 0081: lo ya pujado en otras subastas abiertas está retenido
  v_ret := saldo_retenido(s.liga_id, v_m, p_subasta);
  if v_imp > v_saldo - v_ret then
    raise exception 'No tienes tanto dinero libre: tienes % M y % M están retenidos en otras pujas (puedes pujar hasta % M)',
      v_saldo, v_ret, greatest(v_saldo - v_ret, 0);
  end if;

  if s.tipo = 'abierta' then
    select importe, manager_id into v_mejor, v_lider from pujas where subasta_id = p_subasta
     order by importe desc, creada_en limit 1;
    if v_lider = v_m then raise exception 'Ya vas ganando esta subasta'; end if;
    v_min := coalesce(v_mejor + greatest(0.5, round(v_mejor * 0.02, 2)), s.precio_salida);
    if v_imp < v_min then raise exception 'Tienes que pujar al menos % M', v_min; end if;
    if s.cierra_en - now() < interval '2 minutes' then
      update subastas set cierra_en = now() + interval '2 minutes' where id = p_subasta;
    end if;
    if v_lider is not null and coalesce(current_setting('ff.sin_avisos', true), '') <> '1' then
      perform notificar(array[(select perfil_id from miembros where id = v_lider)], s.liga_id, 'subasta',
                        '🔨 Te han superado', 'Han pujado ' || v_imp || ' M por ' || nombre_miembro(s.jugador_id), '/fantasy');
    end if;
  end if;

  insert into pujas (subasta_id, manager_id, importe) values (p_subasta, v_m, v_imp)
  on conflict (subasta_id, manager_id) do update set importe = excluded.importe, creada_en = now();
  return jsonb_build_object('importe', v_imp, 'cierra_en', (select cierra_en from subastas where id = p_subasta),
                            'disponible', v_saldo - v_ret - v_imp);
end $$;

-- Retirar la puja: en la ciega siempre (hasta el cierre); en la abierta, solo si ya no vas ganando
create or replace function retirar_puja(p_subasta uuid)
returns void language plpgsql security definer set search_path = public as $$
declare s subastas; v_m uuid;
begin
  select * into s from subastas where id = p_subasta;
  if not found or s.estado <> 'abierta' or now() >= s.cierra_en then raise exception 'La subasta ya está cerrada'; end if;
  v_m := mi_miembro(s.liga_id);
  if s.tipo = 'abierta' and v_m = (select manager_id from pujas where subasta_id = p_subasta order by importe desc, creada_en limit 1) then
    raise exception 'Vas ganando: en la subasta abierta la puja ganadora no se puede retirar';
  end if;
  delete from pujas where subasta_id = p_subasta and manager_id = v_m;
end $$;
