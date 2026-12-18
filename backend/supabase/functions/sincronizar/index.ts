// Edge Function "sincronizar": recibe un lote de la app y lo guarda con sincronizar_lote().
// La app llama con el token del paciente; la base aplica los permisos (RLS y comprobacion del dueno).
// Reenviar el mismo lote es seguro: no duplica filas (clave natural dispositivo_id, boot_id, t_ms).
//
// POST /functions/v1/sincronizar
// Authorization: Bearer <token del paciente>
// Cuerpo: ver comentario de la migracion 20261129170000_sincronizar_lote.sql
// Respuestas: 200 {resumenes_nuevos, crisis_nuevas, senales_nuevas}
//             400 cuerpo invalido | 401 sin token | 403 no es su dispositivo | 404 dispositivo no existe

import { createClient } from "npm:@supabase/supabase-js@2";

const MAX_RESUMENES = 5000;
const MAX_CRISIS = 50;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const cabeceras = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
};

function responder(estado: number, cuerpo: unknown): Response {
  return new Response(JSON.stringify(cuerpo), { status: estado, headers: cabeceras });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cabeceras });
  if (req.method !== "POST") return responder(405, { error: "usa POST" });

  const autorizacion = req.headers.get("Authorization");
  if (!autorizacion) return responder(401, { error: "falta el token" });

  let cuerpo: Record<string, unknown>;
  try {
    cuerpo = await req.json();
  } catch {
    return responder(400, { error: "el cuerpo no es JSON" });
  }

  if (typeof cuerpo.dispositivo_id !== "string" || !UUID.test(cuerpo.dispositivo_id)) {
    return responder(400, { error: "dispositivo_id invalido" });
  }
  const resumenes = cuerpo.resumenes ?? [];
  const crisis = cuerpo.crisis ?? [];
  if (!Array.isArray(resumenes) || resumenes.length > MAX_RESUMENES) {
    return responder(400, { error: `resumenes debe ser una lista de hasta ${MAX_RESUMENES}` });
  }
  if (!Array.isArray(crisis) || crisis.length > MAX_CRISIS) {
    return responder(400, { error: `crisis debe ser una lista de hasta ${MAX_CRISIS}` });
  }

  // El cliente usa el token de quien llama: la base ve a ese usuario, no a un administrador
  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: autorizacion } } },
  );

  const { data, error } = await supabase.rpc("sincronizar_lote", { p: cuerpo });
  if (error) {
    const estado = error.code === "42501" ? 403
      : error.code === "P0002" ? 404
      : error.code === "22023" || error.code?.startsWith("22") ? 400
      : 500;
    return responder(estado, { error: error.message });
  }
  return responder(200, data);
});
