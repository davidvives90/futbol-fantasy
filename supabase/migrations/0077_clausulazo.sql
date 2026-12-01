-- 0077: el clausulazo, a lo grande. A quien se lo hacen le llega «💥 ¡ZAS, CLAUSULAZO!» diciendo quién se lo ha
-- llevado, por cuánto y qué jugador. Tipo propio («clausulazo»), sin frases de humor que lo tapen.

create or replace function categoria_aviso(p_tipo text) returns text
language sql immutable set search_path = '' as $$
  select case
    when p_tipo in ('recordatorio_convocatoria', 'admin_convocatoria', 'entras', 'cancelado', 'evento', 'equipos') then 'convocatoria'
    when p_tipo in ('post_partido', 'recordatorio_votar', 'puntos', 'disputas', 'votacion') then 'partido'
    when p_tipo in ('capitan', 'clausula', 'clausulazo', 'oferta', 'oferta_respuesta', 'subasta', 'recordatorio_alineacion',
                    'mercado', 'cesion', 'fantasy') then 'fantasy'
    when p_tipo = 'porra' then 'porra'
    when p_tipo in ('aviso_pago', 'pago', 'deudas') then 'pagos'
    when p_tipo = 'logro' then 'logros'
    else 'otros'
  end;
$$;

create or replace function notif_transaccion() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_quien uuid; v_frases text[] := array[
  '💥 ¡ZAS, CLAUSULAZO!', '💥 CLAUSULAZO, EN TU CARA', '💥 ¡Clausulazo! Te lo han robado'];
begin
  if new.tipo = 'clausula_cobrada' then
    -- Quién la ha pagado: el movimiento «clausula_pagada» del mismo jugador, justo antes
    select t.manager_id into v_quien from transacciones_fantasy t
     where t.liga_id = new.liga_id and t.tipo = 'clausula_pagada' and t.jugador_id = new.jugador_id
       and t.creado_en between new.creado_en - interval '10 seconds' and new.creado_en + interval '1 second'
     order by t.creado_en desc limit 1;
    perform set_config('ff.sin_humor', '1', true);
    perform notificar(perfiles_de_miembros(array[new.manager_id]), new.liga_id, 'clausulazo',
                      v_frases[1 + floor(random() * array_length(v_frases, 1))::int],
                      coalesce(nombre_miembro(v_quien), 'Otro mánager') || ' te ha quitado a ' ||
                      coalesce(nombre_miembro(new.jugador_id), 'tu jugador') || ' pagando su cláusula: ' ||
                      trim(to_char(abs(new.importe), 'FM999990.##')) || ' M para ti',
                      '/fantasy');
    perform set_config('ff.sin_humor', '', true);
  end if;
  return null;
end $$;
