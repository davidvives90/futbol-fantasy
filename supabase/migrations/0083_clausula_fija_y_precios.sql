-- 0083
-- 1) La cláusula es fija: se fija al comprar (lo pagado × % de cláusula, nunca menos que su valor en ese momento) y no
--    se mueve con el mercado. Solo cambia si su dueño la sube, y entonces queda fija en el nuevo importe. Antes, la
--    cláusula «efectiva» era el mayor entre la guardada y el valor de mercado, así que subía y bajaba sola.
--    Para no bajar ninguna cláusula al cambiar la regla, cada ficha se queda con la que mostraba hasta ahora.
update fichas f set clausula = mj.precio
  from mercado_jugador mj
 where mj.liga_id = f.liga_id and mj.miembro_id = f.jugador_id
   and f.propietario_id is not null and f.clausula < mj.precio;

create or replace function clausula_efectiva(p_ficha uuid)
returns numeric language sql stable security definer set search_path = public as $$
  select f.clausula from fichas f where f.id = p_ficha and f.propietario_id is not null
$$;

-- Solo se puede subir. Cuesta el % de la subida que fije la liga.
create or replace function fijar_clausula(p_ficha uuid, p_importe numeric)
returns numeric language plpgsql security definer set search_path = public as $$
declare f fichas; l ligas; v_m uuid; v_nueva numeric; v_coste numeric;
begin
  select * into f from fichas where id = p_ficha for update;
  if not found then raise exception 'Ficha no encontrada'; end if;
  v_m := mi_miembro(f.liga_id);
  if v_m is null or f.propietario_id is distinct from v_m then raise exception 'Esa ficha no es tuya'; end if;
  perform exigir_mercado_abierto(f.liga_id);
  select * into l from ligas where id = f.liga_id;
  v_nueva := round(p_importe, 2);
  if v_nueva <= f.clausula then
    raise exception 'La cláusula solo se puede subir: ahora es de % M', f.clausula;
  end if;
  v_coste := round((v_nueva - f.clausula) * l.coste_subida_clausula, 2);
  if v_coste > 0 then
    perform mover_saldo(f.liga_id, v_m, -v_coste, 'subida_clausula', f.jugador_id);
  end if;
  update fichas set clausula = v_nueva where id = p_ficha;
  return v_nueva;
end $$;

-- Las vistas muestran la cláusula guardada, sin mezclarla con el valor de mercado
do $$
declare v text; d text;
begin
  foreach v in array array['v_fichas_jugador', 'v_mercado', 'v_mi_plantilla', 'v_mis_ofertas'] loop
    d := pg_get_viewdef(v::regclass, false);
    d := replace(replace(d, 'GREATEST(f.clausula, mj.precio)', 'f.clausula'), 'GREATEST(f.clausula, mk.precio)', 'f.clausula');
    if d ilike '%greatest(f.clausula%' then raise exception 'Vista % sin cambiar', v; end if;
    execute format('create or replace view %I as %s', v, d);
  end loop;
end $$;

-- 2) Precios: a quien gana el partido no le baja el precio, aunque haya puntuado menos que otros.
--    El valor se calcula comparando a cada jugador con el resto de la liga, así que un ganador con pocos puntos
--    podía bajar. Ahora, si ganó ese partido, como mínimo conserva su precio.
do $$
declare s text; viejo text := E'    v_nuevo := greatest(v_nuevo, l.precio_min);\n';
begin
  select prosrc into s from pg_proc where proname = 'recalcular_precios';
  if position(viejo in s) = 0 then raise exception 'recalcular_precios: no se encuentra el punto de cambio'; end if;
  if position('0083' in s) > 0 then return; end if;
  s := replace(s, viejo, viejo || E'    -- 0083: si ganó este partido, no baja\n'
    || E'    if p_partido is not null and exists (select 1 from puntos_fantasy pf where pf.partido_id = p_partido\n'
    || E'                 and pf.miembro_id = r.miembro_id and pf.victorias > 0) then\n'
    || E'      v_nuevo := greatest(v_nuevo, r.precio);\n'
    || E'    end if;\n');
  execute format('create or replace function recalcular_precios(p_liga uuid, p_partido uuid) returns integer '
                 'language plpgsql security definer set search_path = public as %L', s);
end $$;
