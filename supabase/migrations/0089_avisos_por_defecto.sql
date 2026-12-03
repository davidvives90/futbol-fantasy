-- 0089 · Logros sin avisos por defecto (ni en la campana ni en el móvil). Cada uno puede activarlos en Avisos.
-- Los nuevos usuarios eligen sus avisos al registrarse (convocatoria y pagos activados; el resto, no).
create or replace function antes_aviso_prefs() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_cat text := categoria_aviso(new.tipo); v_pref text;
begin
  if new.tipo in ('resumen_diario', 'prueba', 'aviso_admin') then return new; end if;
  select avisos_prefs ->> v_cat into v_pref from perfiles where id = new.perfil_id;
  v_pref := coalesce(v_pref, case when v_cat = 'logros' then 'no' else 'push' end);
  -- Logros desactivados: ni aviso en el móvil ni en la campana
  if v_cat = 'logros' and v_pref = 'no' then return null; end if;
  if v_pref = 'resumen' then new.push_estado := 'resumen';
  elsif v_pref = 'no' then new.push_estado := 'silenciada';
  end if;
  return new;
end $$;
