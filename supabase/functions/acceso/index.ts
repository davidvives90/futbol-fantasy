// Edge Function «acceso»: entrar con un enlace, sin contraseña (0084).
//   POST {codigo}                    → enlace personal (pachangafantasy.com/i/<código>): entra como ese jugador.
//   POST {voto}                      → enlace para votar un partido: devuelve la lista de jugadores para elegir.
//   POST {voto, miembro_id}          → entra como el jugador elegido (debe haber jugado ese partido).
//   POST {reloj}                     → 0095: código de 8 cifras que enseña el móvil; el reloj entra con esa cuenta.
// Respuesta para entrar: {email, token} → la app hace verifyOTP(email, token, type: email), como con el código del correo.
// Si la ficha es de alguien con cuenta de verdad (correo o Google), no se entra: {cuenta_real: true}.
// verify_jwt = false: lo abre gente sin sesión. Lo protege el código y un límite de intentos por conexión.
import { createClient } from "jsr:@supabase/supabase-js@2";

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { autoRefreshToken: false, persistSession: false },
});
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const DOMINIO = "jugador.pachangafantasy.com";

function aleatorio(n: number): string {
  const a = "abcdefghijkmnpqrstuvwxyz23456789";
  const b = crypto.getRandomValues(new Uint8Array(n));
  return Array.from(b, (x) => a[x % a.length]).join("");
}

/** Devuelve el email de la cuenta de enlace de la ficha (creándola si no tiene) o null si es una cuenta de verdad. */
async function cuentaDe(j: { miembro_id: string; nombre: string; perfil_id: string | null; cuenta_real: boolean }) {
  if (j.cuenta_real) return null;
  if (j.perfil_id) {
    const { data } = await sb.auth.admin.getUserById(j.perfil_id);
    return data.user?.email ?? null;
  }
  const email = `${aleatorio(12)}@${DOMINIO}`;
  const { data, error } = await sb.auth.admin.createUser({
    email,
    email_confirm: true,
    user_metadata: { nombre: j.nombre, cuenta_enlace: true },
  });
  if (error || !data.user) throw new Error(`crear cuenta: ${error?.message}`);
  const uid = data.user.id;
  const { error: e2 } = await sb.from("perfiles").insert({ id: uid, nombre: j.nombre });
  if (e2) throw new Error(`perfil: ${e2.message}`);
  const { error: e3 } = await sb.rpc("acceso_vincular", { p_miembro: j.miembro_id, p_perfil: uid });
  if (e3) {
    await sb.auth.admin.deleteUser(uid);
    throw new Error(`vincular: ${e3.message}`);
  }
  return email;
}

async function entrar(email: string) {
  const { data, error } = await sb.auth.admin.generateLink({ type: "magiclink", email });
  if (error || !data?.properties?.email_otp) throw new Error(`enlace: ${error?.message}`);
  return { email, token: data.properties.email_otp };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = (o: unknown, status = 200) => Response.json(o, { status, headers: cors });
  try {
    const ip = (req.headers.get("x-forwarded-for") ?? "").split(",")[0].trim();
    const { data: ok } = await sb.rpc("acceso_permitido", { p_ip: ip });
    if (ok === false) return json({ error: "demasiados_intentos" }, 429);

    const body = await req.json().catch(() => ({}));
    const codigo = String(body?.codigo ?? "").trim();
    const voto = String(body?.voto ?? "").trim();
    const miembro = String(body?.miembro_id ?? "").trim();

    const reloj = String(body?.reloj ?? "").replace(/\D/g, "");
    if (reloj) {
      const { data: uid } = await sb.rpc("reloj_canjear", { p_codigo: reloj });
      if (!uid) return json({ error: "codigo_no_valido" }, 404);
      const { data: u } = await sb.auth.admin.getUserById(uid as string);
      const email = u.user?.email;
      if (!email) return json({ error: "sin_correo" }, 400);
      return json(await entrar(email));
    }

    if (codigo) {
      const { data: j } = await sb.rpc("acceso_jugador", { p_codigo: codigo });
      if (!j) return json({ error: "codigo_no_valido" }, 404);
      const email = await cuentaDe(j);
      if (!email) return json({ cuenta_real: true, nombre: j.nombre, liga: j.liga });
      return json({ ...(await entrar(email)), nombre: j.nombre, liga: j.liga, liga_id: j.liga_id });
    }

    if (voto) {
      const { data: v } = await sb.rpc("acceso_votacion", { p_codigo: voto });
      if (!v) return json({ error: "codigo_no_valido" }, 404);
      if (!miembro) {
        return json({
          partido_id: v.partido_id, liga: v.liga, liga_id: v.liga_id, fecha: v.fecha, estado: v.estado,
          jugadores: (v.jugadores as { miembro_id: string; nombre: string; cuenta_real: boolean }[])
            .map((x) => ({ miembro_id: x.miembro_id, nombre: x.nombre, cuenta_real: x.cuenta_real })),
        });
      }
      const j = (v.jugadores as { miembro_id: string; nombre: string; cuenta_real: boolean }[])
        .find((x) => x.miembro_id === miembro);
      if (!j) return json({ error: "no_jugo" }, 403);
      const { data: info } = await sb.from("miembros").select("perfil_id").eq("id", miembro).single();
      const email = await cuentaDe({ ...j, perfil_id: info?.perfil_id ?? null });
      if (!email) return json({ cuenta_real: true, nombre: j.nombre, liga: v.liga });
      return json({ ...(await entrar(email)), nombre: j.nombre, liga: v.liga, liga_id: v.liga_id, partido_id: v.partido_id });
    }
    return json({ error: "vacio" }, 400);
  } catch (e) {
    console.error("acceso", String(e));
    return json({ error: "error" }, 500);
  }
});
