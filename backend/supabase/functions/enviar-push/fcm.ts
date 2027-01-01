// Cliente minimo de FCM (API HTTP v1) sin librerias externas.
// - OAuth con cuenta de servicio: JWT RS256 firmado con Web Crypto y canje en oauth2.googleapis.com.
// - El token de acceso se guarda en memoria hasta 60 s antes de vencer.
// Nunca se imprime la cuenta de servicio ni un token de celular completo.

const ALCANCE = "https://www.googleapis.com/auth/firebase.messaging";
const URL_TOKEN = "https://oauth2.googleapis.com/token";
const MARGEN_S = 60;

interface CuentaServicio {
  project_id: string;
  client_email: string;
  private_key: string;
}

export interface ResultadoEnvio {
  ok: boolean;
  borrar: boolean; // true = el token ya no sirve y hay que borrarlo de tokens_push
  estado: number; // HTTP de FCM
  codigo?: string; // errorCode de FCM (UNREGISTERED, INVALID_ARGUMENT, ...) o status de Google
}

// Para los logs: solo los ultimos 6 caracteres
export function ultimos6(token: string): string {
  return `...${token.slice(-6)}`;
}

// ---------- Cuenta de servicio ----------
let cuenta: CuentaServicio | null = null;

// FIREBASE_SERVICE_ACCOUNT: el JSON directo, o ese mismo JSON en base64 (util en Windows)
export function leerCuentaServicio(crudo: string | undefined): CuentaServicio {
  if (!crudo || !crudo.trim()) throw new Error("falta FIREBASE_SERVICE_ACCOUNT");
  let texto = crudo.trim();
  if (!texto.startsWith("{")) {
    try {
      texto = new TextDecoder().decode(Uint8Array.from(atob(texto), (c) => c.charCodeAt(0)));
    } catch {
      throw new Error("FIREBASE_SERVICE_ACCOUNT no es JSON ni base64");
    }
  }
  let datos: Record<string, unknown>;
  try {
    datos = JSON.parse(texto);
  } catch {
    throw new Error("FIREBASE_SERVICE_ACCOUNT no es un JSON valido");
  }
  for (const campo of ["project_id", "client_email", "private_key"]) {
    if (typeof datos[campo] !== "string" || !datos[campo]) {
      throw new Error(`a FIREBASE_SERVICE_ACCOUNT le falta ${campo}`);
    }
  }
  return datos as unknown as CuentaServicio;
}

function cuentaActual(): CuentaServicio {
  cuenta ??= leerCuentaServicio(Deno.env.get("FIREBASE_SERVICE_ACCOUNT"));
  return cuenta;
}

// ---------- JWT RS256 con Web Crypto ----------
function b64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

function pemABytes(pem: string) {
  const base64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, "")
    .replace(/-----END PRIVATE KEY-----/, "")
    .replace(/\\n/g, "") // por si el \n llego escapado
    .replace(/\s+/g, "");
  return Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
}

export async function firmarJwt(c: CuentaServicio, ahoraS: number): Promise<string> {
  const clave = await crypto.subtle.importKey(
    "pkcs8",
    pemABytes(c.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const texto = new TextEncoder();
  const cabecera = b64url(texto.encode(JSON.stringify({ alg: "RS256", typ: "JWT" })));
  const reclamos = b64url(texto.encode(JSON.stringify({
    iss: c.client_email,
    scope: ALCANCE,
    aud: URL_TOKEN,
    iat: ahoraS,
    exp: ahoraS + 3600, // maximo permitido: 1 hora
  })));
  const firma = new Uint8Array(
    await crypto.subtle.sign("RSASSA-PKCS1-v1_5", clave, texto.encode(`${cabecera}.${reclamos}`)),
  );
  return `${cabecera}.${reclamos}.${b64url(firma)}`;
}

// ---------- Token de acceso en memoria ----------
let acceso: { valor: string; venceMs: number } | null = null;
let enCurso: Promise<string> | null = null;

async function canjear(): Promise<string> {
  const c = cuentaActual();
  const ahoraMs = Date.now();
  const jwt = await firmarJwt(c, Math.floor(ahoraMs / 1000));
  const r = await fetch(URL_TOKEN, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!r.ok) {
    // Solo el codigo de error de Google; el cuerpo no lleva secretos pero no hace falta mas
    let motivo = "";
    try {
      motivo = String((await r.json()).error ?? "");
    } catch { /* sin cuerpo */ }
    throw new Error(`Google OAuth respondio ${r.status} ${motivo}`.trim());
  }
  const j = await r.json();
  if (typeof j.access_token !== "string") throw new Error("Google OAuth no devolvio access_token");
  const dura = Number(j.expires_in) || 3600;
  acceso = { valor: j.access_token, venceMs: ahoraMs + (dura - MARGEN_S) * 1000 };
  return acceso.valor;
}

export function tokenDeAcceso(): Promise<string> {
  if (acceso && Date.now() < acceso.venceMs) return Promise.resolve(acceso.valor);
  // Varios envios en paralelo comparten un solo canje
  enCurso ??= canjear().finally(() => {
    enCurso = null;
  });
  return enCurso;
}

// ---------- Clasificar el error de FCM ----------
// Docs: https://firebase.google.com/docs/cloud-messaging/error-codes
// El detalle "type.googleapis.com/google.firebase.fcm.v1.FcmError" trae errorCode.
export function clasificarError(estado: number, cuerpo: unknown): ResultadoEnvio {
  const e = (cuerpo as { error?: Record<string, unknown> } | null)?.error ?? {};
  const detalles = Array.isArray(e.details) ? e.details as Record<string, unknown>[] : [];
  const fcm = detalles.find((d) => String(d?.["@type"] ?? "").endsWith("google.firebase.fcm.v1.FcmError"));
  const codigo = String(fcm?.errorCode ?? e.status ?? "") || undefined;
  const mensaje = String(e.message ?? "");

  // Token que ya no existe
  if (codigo === "UNREGISTERED") return { ok: false, borrar: true, estado, codigo };
  // INVALID_ARGUMENT puede ser el token u otro campo (esos llegan como google.rpc.BadRequest):
  // solo se borra si FCM lo marca como error de FCM y el mensaje habla del token.
  if (codigo === "INVALID_ARGUMENT" && fcm && /token/i.test(mensaje)) {
    return { ok: false, borrar: true, estado, codigo };
  }
  return { ok: false, borrar: false, estado, codigo };
}

// ---------- Envio ----------
// Reintentos: FCM pide reintentar con espera creciente ante 429 y 5xx. Para no pasar la meta de
// 10 s se reintenta como maximo 2 veces, esperando 0,5 s y 1,5 s (o Retry-After si es menor a 3 s).
// Un 401 descarta el token de acceso guardado y reintenta una sola vez.
const ESPERAS_MS = [500, 1500];
const TRANSITORIO = new Set([429, 500, 502, 503, 504]);
let dormir = (ms: number) => new Promise<void>((ok) => setTimeout(ok, ms));
// Solo para pruebas: evita esperas reales
export function _fijarDormir(f: (ms: number) => Promise<void>) {
  dormir = f;
}

function esperaDe(r: Response | null, intento: number): number {
  const ra = Number(r?.headers.get("retry-after"));
  if (Number.isFinite(ra) && ra > 0 && ra <= 3) return ra * 1000;
  return ESPERAS_MS[intento];
}

export async function enviarMensaje(mensaje: { message: { token: string } }): Promise<ResultadoEnvio> {
  const url = `https://fcm.googleapis.com/v1/projects/${cuentaActual().project_id}/messages:send`;
  let renovoAcceso = false;
  let ultimo: ResultadoEnvio = { ok: false, borrar: false, estado: 0, codigo: "SIN_RESPUESTA" };
  for (let intento = 0; intento <= ESPERAS_MS.length; intento++) {
    let r: Response;
    try {
      r = await fetch(url, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${await tokenDeAcceso()}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(mensaje),
      });
    } catch (e) {
      // Error de red: se reintenta igual que un 503
      ultimo = { ok: false, borrar: false, estado: 0, codigo: `RED: ${(e as Error).message}` };
      if (intento < ESPERAS_MS.length) await dormir(esperaDe(null, intento));
      continue;
    }
    if (r.ok) {
      await r.body?.cancel();
      return { ok: true, borrar: false, estado: r.status };
    }
    let cuerpo: unknown = null;
    try {
      cuerpo = await r.json();
    } catch { /* sin cuerpo */ }
    if (r.status === 401 && !renovoAcceso) {
      renovoAcceso = true;
      acceso = null;
      intento--; // el reintento por 401 no gasta uno de los reintentos por error transitorio
      continue;
    }
    ultimo = clasificarError(r.status, cuerpo);
    if (!TRANSITORIO.has(r.status) || intento >= ESPERAS_MS.length) return ultimo;
    await dormir(esperaDe(r, intento));
  }
  return ultimo;
}
