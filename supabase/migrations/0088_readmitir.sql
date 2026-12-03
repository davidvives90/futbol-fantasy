-- 0088 · Los expulsados no salen en la lista de jugadores; desde Ajustes se pueden readmitir con su ficha de siempre.
create or replace function readmitir(p_miembro uuid)
returns void language plpgsql security definer set search_path = public as $$
declare m miembros;
begin
  select * into m from miembros where id = p_miembro;
  if not found then raise exception 'Miembro no encontrado'; end if;
  perform exigir_admin(m.liga_id);
  if m.estado not in ('expulsado', 'abandonado') then raise exception 'Ya está en la liga'; end if;
  update miembros set estado = case when perfil_id is null then 'pendiente_registro' else 'activo' end,
                      unido_en = now()
   where id = p_miembro;
end $$;
revoke all on function readmitir(uuid) from public, anon;
grant execute on function readmitir(uuid) to authenticated;
