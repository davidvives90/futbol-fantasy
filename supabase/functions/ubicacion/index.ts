// Edge Function «ubicacion»: convierte un enlace de mapas (Google Maps, también los cortos maps.app.goo.gl,
// Apple Maps u OpenStreetMap) o un nombre de lugar en {lat, lon, ciudad, nombre}.
// Solo para usuarios con sesión (verify_jwt). No guarda nada: la app guarda el resultado en la liga.

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const UA = "PachangaFantasy/1.0 (https://www.pachangafantasy.com)";

function decodificar(x: string): string {
  try {
    return decodeURIComponent(x);
  } catch (_) {
    return x;
  }
}

function coordsDe(texto: string): [number, number] | null {
  const t = decodificar(texto);
  const patrones = [
    /@(-?\d{1,2}\.\d+),(-?\d{1,3}\.\d+)/, // …/@41.38,2.17,17z
    /!3d(-?\d{1,2}\.\d+)!4d(-?\d{1,3}\.\d+)/, // …!3d41.38!4d2.17
    /[?&](?:q|ll|query|destination|daddr|center)=(-?\d{1,2}\.\d+),\s*(-?\d{1,3}\.\d+)/,
    /[?&]mlat=(-?\d{1,2}\.\d+)&mlon=(-?\d{1,3}\.\d+)/, // OpenStreetMap
    /#map=\d+\/(-?\d{1,2}\.\d+)\/(-?\d{1,3}\.\d+)/,
  ];
  for (const p of patrones) {
    const m = t.match(p);
    if (m) {
      const lat = parseFloat(m[1]), lon = parseFloat(m[2]);
      if (Math.abs(lat) <= 90 && Math.abs(lon) <= 180) return [lat, lon];
    }
  }
  return null;
}

function nombreDe(url: string): string | null {
  const m = decodificar(url).match(/\/place\/([^/@]+)/);
  return m ? m[1].replace(/\+/g, " ").trim() : null;
}

async function ciudadDe(lat: number, lon: number): Promise<string | null> {
  try {
    const r = await fetch(
      `https://nominatim.openstreetmap.org/reverse?format=jsonv2&zoom=12&accept-language=es&lat=${lat}&lon=${lon}`,
      { headers: { "User-Agent": UA } },
    );
    const j = await r.json();
    const a = j?.address ?? {};
    return a.city ?? a.town ?? a.village ?? a.municipality ?? a.county ?? null;
  } catch (_) {
    return null;
  }
}

async function buscar(q: string) {
  const r = await fetch(
    `https://nominatim.openstreetmap.org/search?format=jsonv2&limit=1&accept-language=es&addressdetails=1&q=${encodeURIComponent(q)}`,
    { headers: { "User-Agent": UA } },
  );
  const j = await r.json();
  if (!Array.isArray(j) || j.length === 0) return null;
  const a = j[0].address ?? {};
  return {
    lat: parseFloat(j[0].lat),
    lon: parseFloat(j[0].lon),
    ciudad: a.city ?? a.town ?? a.village ?? a.municipality ?? null,
    nombre: (j[0].name as string) || q,
  };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = (o: unknown, status = 200) => Response.json(o, { status, headers: cors });
  try {
    const body = await req.json().catch(() => ({}));
    const texto = String(body?.texto ?? "").trim().slice(0, 2000);
    if (!texto) return json({ error: "vacio" }, 400);

    if (/^https?:\/\//i.test(texto)) {
      let url = texto;
      let c = coordsDe(url);
      if (!c) {
        // Enlace corto: seguir las redirecciones hasta la URL completa (y, si hace falta, mirar la página)
        const r = await fetch(url, { redirect: "follow", headers: { "User-Agent": UA } });
        url = r.url;
        c = coordsDe(url);
        if (!c) {
          const html = (await r.text()).slice(0, 400000);
          c = coordsDe(html);
        }
      }
      if (c) {
        return json({ lat: c[0], lon: c[1], ciudad: await ciudadDe(c[0], c[1]), nombre: nombreDe(url), url });
      }
      // Sin coordenadas: probar con el nombre del lugar que venga en el enlace
      const n = nombreDe(url);
      if (n) {
        const b = await buscar(n);
        if (b) return json({ ...b, url });
      }
      return json({ error: "sin_coordenadas" }, 422);
    }

    // Por nombre: varias formas de preguntar (p. ej. «La Salle, Palma» → colegio/polideportivo La Salle en Palma)
    const partes = texto.split(",").map((x) => x.trim()).filter(Boolean);
    const intentos = [
      texto,
      ...(partes.length > 1 ? [`Colegio ${partes[0]}, ${partes.slice(1).join(", ")}`, `Polideportivo ${partes[0]}, ${partes.slice(1).join(", ")}`] : []),
      `${texto}, España`,
      partes.slice(1).join(", "), // al menos la ciudad, para el tiempo
    ].filter((x) => x && x.length >= 2);
    for (const q of [...new Set(intentos)]) {
      const b = await buscar(q);
      if (b) return json({ ...b, aproximada: q === partes.slice(1).join(", ") });
    }
    return json({ error: "no_encontrado" }, 404);
  } catch (_) {
    return json({ error: "error" }, 500);
  }
});
