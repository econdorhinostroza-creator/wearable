// Edge Function "enviar-push": manda el aviso de una alerta por FCM (API HTTP v1) al celular del destinatario.
// La llama solo la base (pg_net, disparador notificar_push) con la cabecera x-push-secreto = PUSH_SECRETO.
// Contrato del mensaje: docs/contrato-push.md. Si algo falla aqui, la crisis y la alerta ya estan guardadas.
//
// POST /functions/v1/enviar-push
// x-push-secreto: <PUSH_SECRETO>
// Cuerpo: {"alerta_id": "<uuid>", "evento": "nueva" | "falsa_alarma"}
// Respuestas: 200 {enviados, fallidos, tokens_borrados} | 400 cuerpo invalido | 401 secreto incorrecto
//             404 la alerta no existe | 405 no es POST | 500 error de base o de configuracion

import { createClient } from "npm:@supabase/supabase-js@2";
import { armarMensaje, type TipoPush } from "./mensaje.ts";
import { enviarMensaje, ultimos6 } from "./fcm.ts";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const cabeceras = {
  "Content-Type": "application/json",
};

function responder(estado: number, cuerpo: unknown): Response {
  return new Response(JSON.stringify(cuerpo), { status: estado, headers: cabeceras });
}

// Comparacion en tiempo constante: se comparan los hash SHA-256 (misma longitud) byte a byte sin cortar
async function secretoValido(recibido: string | null, esperado: string): Promise<boolean> {
  const hash = async (s: string) => new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)));
  const [a, b] = await Promise.all([hash(recibido ?? ""), hash(esperado)]);
  let dif = recibido === null ? 1 : 0;
  for (let i = 0; i < a.length; i++) dif |= a[i] ^ b[i];
  return dif === 0;
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return responder(405, { error: "usa POST" });

  const esperado = Deno.env.get("PUSH_SECRETO");
  if (!esperado) {
    console.error("enviar-push: falta la variable PUSH_SECRETO");
    return responder(500, { error: "servidor sin configurar" });
  }
  if (!(await secretoValido(req.headers.get("x-push-secreto"), esperado))) {
    return responder(401, { error: "secreto incorrecto" });
  }

  let cuerpo: Record<string, unknown>;
  try {
    cuerpo = await req.json();
  } catch {
    return responder(400, { error: "el cuerpo no es JSON" });
  }
  const alertaId = cuerpo?.alerta_id;
  const evento = cuerpo?.evento;
  if (typeof alertaId !== "string" || !UUID.test(alertaId)) {
    return responder(400, { error: "alerta_id invalido" });
  }
  if (evento !== "nueva" && evento !== "falsa_alarma") {
    return responder(400, { error: "evento debe ser nueva o falsa_alarma" });
  }

  // Clave de servicio: la funcion lee alertas, crisis y tokens de varios usuarios
  const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });
  const sinEnvio = { enviados: 0, fallidos: 0, tokens_borrados: 0 };

  try {
    const { data: alerta, error: eAlerta } = await supabase
      .from("alertas")
      .select("id, crisis_id, destinatario_id, falsa_alarma_en")
      .eq("id", alertaId)
      .eq("canal", "push")
      .maybeSingle();
    if (eAlerta) throw eAlerta;
    if (!alerta) return responder(404, { error: "alerta no encontrada" });

    // Una alerta nueva que ya fue cancelada no avisa (el aviso de falsa alarma lo cubre)
    if (evento === "nueva" && alerta.falsa_alarma_en) return responder(200, sinEnvio);
    // Evento de falsa alarma sin que la base la tenga marcada: no se envia nada
    if (evento === "falsa_alarma" && !alerta.falsa_alarma_en) return responder(200, sinEnvio);
    if (!alerta.destinatario_id) return responder(200, sinEnvio);

    const { data: crisis, error: eCrisis } = await supabase
      .from("crisis")
      .select("inicio, creado_en, paciente_id")
      .eq("id", alerta.crisis_id)
      .single();
    if (eCrisis) throw eCrisis;

    const [paciente, funciones, tokens] = await Promise.all([
      supabase.from("pacientes").select("codigo").eq("id", crisis.paciente_id).single(),
      supabase.from("asignaciones").select("funcion")
        .eq("paciente_id", crisis.paciente_id).eq("usuario_id", alerta.destinatario_id),
      supabase.from("tokens_push").select("token")
        .eq("usuario_id", alerta.destinatario_id).eq("plataforma", "android"),
    ]);
    for (const r of [paciente, funciones, tokens]) if (r.error) throw r.error;

    const roles = new Set((funciones.data ?? []).map((f: { funcion: string }) => f.funcion));
    const tipo: TipoPush = evento === "falsa_alarma"
      ? "falsa_alarma"
      : roles.has("segundo_contacto") && !roles.has("enfermero")
      ? "escalada"
      : "crisis";

    const lista = (tokens.data ?? []) as { token: string }[];
    if (lista.length === 0) return responder(200, sinEnvio);

    const enviadoEn = new Date().toISOString();
    const resultados = await Promise.allSettled(lista.map(({ token }) =>
      enviarMensaje(armarMensaje({
        tipo,
        alerta_id: alerta.id,
        crisis_id: alerta.crisis_id,
        paciente: paciente.data!.codigo,
        inicio: crisis.inicio,
        creada_en: crisis.creado_en,
        enviado_en: enviadoEn,
        token,
      }))
    ));

    let enviados = 0, fallidos = 0;
    const muertos: string[] = [];
    resultados.forEach((r, i) => {
      if (r.status === "fulfilled" && r.value.ok) {
        enviados++;
        return;
      }
      fallidos++;
      if (r.status === "fulfilled") {
        if (r.value.borrar) muertos.push(lista[i].token);
        console.warn(`enviar-push: FCM rechazo ${ultimos6(lista[i].token)}: ${r.value.estado} ${r.value.codigo ?? ""}`);
      } else {
        console.error(`enviar-push: fallo al enviar a ${ultimos6(lista[i].token)}: ${(r.reason as Error).message}`);
      }
    });

    let borrados = 0;
    if (muertos.length > 0) {
      const { count, error: eBorrar } = await supabase
        .from("tokens_push").delete({ count: "exact" }).in("token", muertos);
      if (eBorrar) console.error(`enviar-push: no se pudieron borrar tokens: ${eBorrar.message}`);
      borrados = count ?? 0;
    }

    console.log(`enviar-push: alerta ${alertaId} ${tipo} enviados=${enviados} fallidos=${fallidos} borrados=${borrados}`);
    return responder(200, { enviados, fallidos, tokens_borrados: borrados });
  } catch (e) {
    console.error(`enviar-push: error en alerta ${alertaId}: ${(e as Error).message ?? e}`);
    return responder(500, { error: "error interno" });
  }
});
