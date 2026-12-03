-- 0090 · Fantasy: la calidad solo se ve si la liga la activa; retirar un jugador de la subasta cuando quieras.
alter table ligas add column if not exists fantasy_ver_calidad boolean not null default false;

-- Retirar de la subasta aunque ya tenga pujas: se anulan y se avisa a quienes pujaron (el dinero vuelve a estar libre)
create or replace function cancelar_mi_subasta(p_subasta uuid) returns void
language plpgsql security definer set search_path = public as $$
declare s subastas; v_pujadores uuid[];
begin
  select * into s from subastas where id = p_subasta for update;
  if not found or s.vendedor_id is distinct from mi_miembro(s.liga_id) then raise exception 'Esa subasta no es tuya'; end if;
  if s.estado <> 'abierta' then raise exception 'La subasta ya está cerrada'; end if;
  select coalesce(array_agg(distinct m.perfil_id), '{}') into v_pujadores
    from pujas p join miembros m on m.id = p.manager_id
   where p.subasta_id = p_subasta and m.perfil_id is not null;
  update subastas set estado = 'cancelada', resuelta_en = now() where id = p_subasta;
  if cardinality(v_pujadores) > 0 then
    perform notificar(v_pujadores, s.liga_id, 'subasta', '🔨 Subasta retirada',
                      nombre_miembro(s.vendedor_id) || ' ha retirado a ' || nombre_miembro(s.jugador_id)
                        || ' de la subasta. Tu puja ya no cuenta y el dinero vuelve a estar libre.',
                      '/fantasy');
  end if;
end $$;
