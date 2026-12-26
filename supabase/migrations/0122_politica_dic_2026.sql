-- 0122 · Política de privacidad del 26-12-2026 (la app vuelve a pedir que se acepte)
insert into politicas (version, url, cambios, publicada_en) values ('2026-12-26', 'https://www.pachangafantasy.com/privacidad', 'Sin publicidad; detalle de teléfono, ciudad, contactos, calendario, reloj, buscador y torneos', now()) on conflict do nothing;
