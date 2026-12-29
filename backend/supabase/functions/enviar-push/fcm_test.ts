// Prueba de los reintentos de enviarMensaje con fetch simulado (sin red ni claves reales).
// Uso (desde backend/supabase/functions/enviar-push): deno test --allow-env fcm_test.ts
import { assertEquals } from "jsr:@std/assert@1";
import { _fijarDormir, enviarMensaje } from "./fcm.ts";

// Cuenta de servicio falsa con una clave RSA creada al vuelo
const par = await crypto.subtle.generateKey(
  { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
  true,
  ["sign", "verify"],
);
const pkcs8 = new Uint8Array(await crypto.subtle.exportKey("pkcs8", par.privateKey));
const b64 = btoa(String.fromCharCode(...pkcs8)).match(/.{1,64}/g)!.join("\n");
Deno.env.set("FIREBASE_SERVICE_ACCOUNT", JSON.stringify({
  project_id: "proyecto-prueba",
  client_email: "prueba@proyecto-prueba.iam.gserviceaccount.com",
  private_key: `-----BEGIN PRIVATE KEY-----\n${b64}\n-----END PRIVATE KEY-----\n`,
}));

const esperas: number[] = [];
_fijarDormir((ms) => {
  esperas.push(ms);
  return Promise.resolve();
});

// Cada prueba da la lista de respuestas de FCM en orden; "red" simula un error de conexion
function simularFcm(respuestas: (number | "red")[]) {
  let envios = 0;
  globalThis.fetch = (entrada: string | URL | Request) => {
    const url = String(entrada instanceof Request ? entrada.url : entrada);
    if (url.startsWith("https://oauth2.googleapis.com/token")) {
      return Promise.resolve(Response.json({ access_token: "acceso-falso", expires_in: 3600 }));
    }
    const r = respuestas[envios++];
    if (r === "red") return Promise.reject(new TypeError("conexion cortada"));
    if (r === 200) return Promise.resolve(Response.json({ name: "projects/p/messages/1" }));
    return Promise.resolve(Response.json({ error: { code: r, status: r === 429 ? "RESOURCE_EXHAUSTED" : "UNAVAILABLE" } }, { status: r }));
  };
  return () => envios;
}

const mensaje = { message: { token: "token-de-prueba-123456" } };

Deno.test("503 y luego 200: reintenta y envia", async () => {
  esperas.length = 0;
  const envios = simularFcm([503, 200]);
  const r = await enviarMensaje(mensaje);
  assertEquals([r.ok, envios(), esperas], [true, 2, [500]]);
});

Deno.test("error de red y luego 200: reintenta y envia", async () => {
  esperas.length = 0;
  const envios = simularFcm(["red", 200]);
  const r = await enviarMensaje(mensaje);
  assertEquals([r.ok, envios()], [true, 2]);
});

Deno.test("tres 503: se rinde tras 2 reintentos, sin borrar el token", async () => {
  esperas.length = 0;
  const envios = simularFcm([503, 503, 503]);
  const r = await enviarMensaje(mensaje);
  assertEquals([r.ok, r.borrar, r.estado, envios(), esperas], [false, false, 503, 3, [500, 1500]]);
});

Deno.test("400 no es transitorio: no reintenta", async () => {
  esperas.length = 0;
  const envios = simularFcm([400]);
  const r = await enviarMensaje(mensaje);
  assertEquals([r.ok, envios(), esperas.length], [false, 1, 0]);
});
