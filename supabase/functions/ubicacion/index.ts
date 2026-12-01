// Edge Function «ubicacion»: convierte un enlace de mapas (Google Maps, también los cortos maps.app.goo.gl,
// Apple Maps u OpenStreetMap) o un nombre de lugar en {lat, lon, ciudad, nombre}.
// Solo para usuarios con sesión (verify_jwt). No guarda nada: la app guarda el resultado en la liga.
// v3: los enlaces cortos se siguen salto a salto (sin pasar por la página de cookies de Google) y cada
// servicio externo va protegido: si uno falla se prueba el siguiente en vez de devolver un error 500.

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const UA = "PachangaFantasy/1.0 (https://www.pachangafantasy.com)";
const NAVEGADOR =
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36";

function decodificar(x: string): string {
  // Las páginas grandes traen secuencias % sueltas que hacen fallar decodeURIComponent: lo básico se cambia a mano
  if (x.length > 5000) {
    return x.replace(/%2C/gi, ",").replace(/%40/g, "@").replace(/%21/g, "!").replace(/\\u0026/g, "&").replace(/&amp;/g, "&");
  }
  let t = x;
  for (let i = 0; i < 3; i++) {
    try {
      const d = decodeURIComponent(t);
      if (d === t) break;
      t = d;
    } catch (_) {
      break;
    }
  }
  return t;
}

function valida(lat: number, lon: number): boolean {
  return isFinite(lat) && isFinite(lon) && Math.abs(lat) <= 90 && Math.abs(lon) <= 180 && !(lat === 0 && lon === 0);
}

function coordsDe(texto: string): [number, number] | null {
  const t = decodificar(texto);
  const patrones: [RegExp, boolean][] = [
    [/!3d(-?\d{1,2}\.\d+)!4d(-?\d{1,3}\.\d+)/, false], // el sitio exacto (mejor que el centro del mapa)
    [/@(-?\d{1,2}\.\d+),(-?\d{1,3}\.\d+)/, false], // …/@41.38,2.17,17z
    [/[?&](?:q|ll|sll|query|destination|daddr|center|coordinate)=(-?\d{1,2}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)/, false],
    [/[?&]mlat=(-?\d{1,2}\.\d+)&mlon=(-?\d{1,3}\.\d+)/, false], // OpenStreetMap
    [/#map=\d+\/(-?\d{1,2}\.\d+)\/(-?\d{1,3}\.\d+)/, false],
    [/\/search\/(-?\d{1,2}\.\d+),\s*\+?(-?\d{1,3}\.\d+)/, false],
    [/staticmap\?center=(-?\d{1,2}\.\d+),(-?\d{1,3}\.\d+)/, false], // página de Maps: imagen de vista previa
    // Ojo: el «[[[zoom,lon,lat]» de la página es la vista según la IP del servidor (Dublín), no el sitio: no se usa
  ];
  // En una página entera solo vale la vista previa del sitio: el resto de números puede ser cualquier cosa
  const orden = t.length > 5000 ? patrones.slice(6) : patrones.slice(0, 6);
  for (const [p, alReves] of orden) {
    const m = t.match(p);
    if (m) {
      const a = parseFloat(m[1]), b = parseFloat(m[2]);
      const [lat, lon] = alReves ? [b, a] : [a, b];
      if (valida(lat, lon)) return [lat, lon];
    }
  }
  return null;
}

function nombreDe(url: string): string | null {
  const t = decodificar(url);
  const m = t.match(/\/place\/([^/@?]+)/) ?? t.match(/[?&]q=([^&]+)/);
  if (!m) return null;
  const n = m[1].replace(/\+/g, " ").trim();
  return n && !/^-?\d/.test(n) ? n : null;
}

async function json(url: string, ua = UA): Promise<any> {
  try {
    const r = await fetch(url, { headers: { "User-Agent": ua, "Accept": "application/json" }, signal: AbortSignal.timeout(6000) });
    if (!r.ok) {
      console.warn("http", r.status, url.slice(0, 80));
      return null;
    }
    return await r.json();
  } catch (e) {
    console.warn("fallo", url.slice(0, 80), String(e));
    return null;
  }
}

// Nominatim bloquea (403) las peticiones desde los servidores de Supabase: se usa Photon (también OpenStreetMap)
// y Nominatim queda como segunda opción.
async function ciudadDe(lat: number, lon: number): Promise<string | null> {
  const p = await json(`https://photon.komoot.io/reverse?limit=1&lat=${lat}&lon=${lon}`);
  const pr = p?.features?.[0]?.properties;
  const c1 = pr?.city ?? pr?.town ?? pr?.village ?? pr?.county ?? null;
  if (c1) return c1;
  const j = await json(
    `https://nominatim.openstreetmap.org/reverse?format=jsonv2&zoom=12&accept-language=es&lat=${lat}&lon=${lon}`,
  );
  const a = j?.address ?? {};
  return a.city ?? a.town ?? a.village ?? a.municipality ?? a.county ?? null;
}

async function photon(q: string): Promise<Lugar | null> {
  const j = await json(`https://photon.komoot.io/api/?limit=1&q=${encodeURIComponent(q)}`);
  const f = j?.features?.[0];
  const co = f?.geometry?.coordinates;
  if (!Array.isArray(co)) return null;
  const lon = Number(co[0]), lat = Number(co[1]);
  if (!valida(lat, lon)) return null;
  const pr = f.properties ?? {};
  return { lat, lon, ciudad: pr.city ?? pr.town ?? pr.village ?? pr.county ?? null, nombre: pr.name ?? q.split(",")[0] };
}

type Lugar = { lat: number; lon: number; ciudad: string | null; nombre: string };

async function buscar(q: string): Promise<Lugar | null> {
  const ph = await photon(q);
  if (ph) return ph;
  const j = await json(
    `https://nominatim.openstreetmap.org/search?format=jsonv2&limit=1&accept-language=es&addressdetails=1&q=${encodeURIComponent(q)}`,
  );
  if (Array.isArray(j) && j.length > 0) {
    const a = j[0].address ?? {};
    const lat = parseFloat(j[0].lat), lon = parseFloat(j[0].lon);
    if (valida(lat, lon)) {
      return { lat, lon, ciudad: a.city ?? a.town ?? a.village ?? a.municipality ?? null, nombre: (j[0].name as string) || q };
    }
  }
  return null;
}

// Plan B para ciudades (Open-Meteo, el mismo servicio que da el tiempo): solo sabe de poblaciones, no de campos
async function buscarCiudad(q: string): Promise<Lugar | null> {
  const nombre = q.split(",")[0].trim();
  if (nombre.length < 2) return null;
  const j = await json(`https://geocoding-api.open-meteo.com/v1/search?count=1&language=es&name=${encodeURIComponent(nombre)}`);
  const r = j?.results?.[0];
  if (!r || !valida(r.latitude, r.longitude)) return null;
  return { lat: r.latitude, lon: r.longitude, ciudad: r.name ?? null, nombre: r.name ?? nombre };
}

/** Sigue un enlace (corto o no) salto a salto y devuelve todas las URL vistas y, si hace falta, el HTML final. */
async function seguir(url: string): Promise<{ urls: string[]; html: string }> {
  const urls = [url];
  let actual = url;
  for (let i = 0; i < 6; i++) {
    let r: Response;
    try {
      r = await fetch(actual, {
        redirect: "manual",
        headers: { "User-Agent": NAVEGADOR, "Accept-Language": "es-ES,es;q=0.9", "Cookie": "CONSENT=YES+cb; SOCS=CAI" },
        signal: AbortSignal.timeout(7000),
      });
    } catch (e) {
      console.warn("seguir", String(e));
      return { urls, html: "" };
    }
    const loc = r.headers.get("location");
    if (r.status >= 300 && r.status < 400 && loc) {
      actual = new URL(loc, actual).toString();
      urls.push(actual);
      // La página de cookies de Google lleva el destino en «continue=»
      const cont = new URL(actual).searchParams.get("continue");
      if (cont) urls.push(cont);
      if (urls.some((u) => coordsDe(u))) return { urls, html: "" };
      continue;
    }
    const html = r.ok ? (await r.text()).slice(0, 3000000) : "";
    if (!coordsDe(html)) {
      console.warn("pagina sin coordenadas", r.status, html.length, html.includes("staticmap"), html.includes("APP_INITIALIZATION_STATE"),
        (html.match(/.{60}-?\d{1,2}\.\d{5,},-?\d{1,3}\.\d{5,}.{20}/) ?? [""])[0]);
    }
    return { urls, html };
  }
  return { urls, html: "" };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const resp = (o: unknown, status = 200) => Response.json(o, { status, headers: cors });
  try {
    const body = await req.json().catch(() => ({}));
    let texto = String(body?.texto ?? "").trim().slice(0, 2000);
    if (!texto) return resp({ error: "vacio" }, 400);
    // Enlaces pegados sin «https://» (p. ej. «maps.app.goo.gl/…») o dentro de un texto
    const enlace = texto.match(/(?:https?:\/\/)?(?:[\w-]+\.)+[a-z]{2,}\/\S+/i)?.[0];
    if (enlace && /goo\.gl|google\.|maps\.apple|openstreetmap|osm\.org/i.test(enlace)) {
      texto = /^https?:\/\//i.test(enlace) ? enlace : `https://${enlace}`;
    }

    if (/^https?:\/\//i.test(texto)) {
      let c = coordsDe(texto);
      let urls = [texto];
      if (!c) {
        const s = await seguir(texto);
        urls = s.urls;
        for (const u of urls) {
          c = coordsDe(u);
          if (c) break;
        }
        if (!c && s.html) c = coordsDe(s.html);
      }
      const nombre = urls.map(nombreDe).find((x) => x) ?? null;
      const final = urls[urls.length - 1];
      if (c) {
        return resp({ lat: c[0], lon: c[1], ciudad: await ciudadDe(c[0], c[1]), nombre, url: final });
      }
      // Sin coordenadas (Google ya casi nunca las pone en el enlace): se devuelve el nombre y la dirección del sitio
      // para que la app los busque desde el móvil (los buscadores de OpenStreetMap bloquean a los servidores)
      if (nombre) {
        const b = await buscar(nombre);
        if (b) return resp({ ...b, nombre: nombre.split(",")[0].trim(), url: final });
        return resp({ error: "sin_coordenadas", nombre, url: final }, 422);
      }
      console.warn("sin coordenadas", urls.join(" → ").slice(0, 400));
      return resp({ error: "sin_coordenadas" }, 422);
    }

    // Por nombre: varias formas de preguntar (p. ej. «La Salle, Palma» → colegio/polideportivo La Salle en Palma)
    const partes = texto.split(",").map((x) => x.trim()).filter(Boolean);
    const ciudad = partes.slice(1).join(", ");
    const intentos = [
      texto,
      ...(partes.length > 1 ? [`Colegio ${partes[0]}, ${ciudad}`, `Polideportivo ${partes[0]}, ${ciudad}`] : []),
      `${texto}, España`,
    ].filter((x) => x && x.length >= 2);
    for (const q of [...new Set(intentos)]) {
      const b = await buscar(q);
      if (b) return resp(b);
    }
    // Al menos la ciudad, para que salga el tiempo
    const aprox = (ciudad ? (await buscar(ciudad)) ?? (await buscarCiudad(ciudad)) : null) ?? (await buscarCiudad(texto));
    if (aprox) return resp({ ...aprox, aproximada: true });
    return resp({ error: "no_encontrado" }, 404);
  } catch (e) {
    console.error("ubicacion", String(e));
    return resp({ error: "error", detalle: String(e).slice(0, 200) }, 500);
  }
});
