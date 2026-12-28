// Funciones puras (sin red) que arman el mensaje push segun docs/contrato-push.md v0.1.
// Las usa index.ts y las prueba mensaje_test.ts con docs/push/ejemplos.json.

export type TipoPush = "crisis" | "escalada" | "falsa_alarma";

export interface EntradaMensaje {
  tipo: TipoPush;
  alerta_id: string;
  crisis_id: string;
  paciente: string; // pacientes.codigo, nunca el nombre ni el DNI
  inicio: string; // tal como sale de PostgREST
  creada_en: string;
  enviado_en: string;
  token: string;
}

export const VERSION_CONTRATO = "1";
export const CANAL_ANDROID = "alertas_crisis";
export const TTL_ANDROID = "3600s";

// Fecha de PostgREST o ISO 8601 con zona, a milisegundos UTC.
// Acepta "2026-12-17T01:01:00.123+00:00", "2026-12-17 01:01:00+00" y "...Z". Se truncan los decimales.
const FECHA = /^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2}:\d{2})(?:\.\d+)?(Z|[+-]\d{2}(?::?\d{2})?)$/i;

function aMs(iso: string): number {
  const m = FECHA.exec(String(iso).trim());
  if (!m) throw new Error("fecha invalida");
  let zona = m[3].toUpperCase();
  if (zona !== "Z") {
    const d = zona.replace(":", "");
    zona = d.length === 3 ? `${d}:00` : `${d.slice(0, 3)}:${d.slice(3)}`;
  }
  const ms = Date.parse(`${m[1]}T${m[2]}${zona}`);
  if (Number.isNaN(ms)) throw new Error("fecha invalida");
  return ms;
}

// "2026-12-17T01:01:00.123+00:00" -> "2026-12-17T01:01:00Z" (UTC, sin milisegundos)
export function normalizarFecha(iso: string): string {
  return new Date(aMs(iso)).toISOString().replace(/\.\d{3}Z$/, "Z");
}

// Hora de Lima como "HH:mm" de 24 h. Peru es UTC-5 todo el ano (sin horario de verano desde 1994),
// asi que se usa el desfase fijo: no depende de los datos de zonas horarias del Edge Runtime.
// Los segundos se descartan: 13:05:59 UTC es 08:05, no 08:06.
const DESFASE_LIMA_MS = -5 * 3600 * 1000;
export function horaLima(iso: string): string {
  const d = new Date(Math.floor((aMs(iso) + DESFASE_LIMA_MS) / 60000) * 60000);
  const hh = String(d.getUTCHours()).padStart(2, "0");
  const mm = String(d.getUTCMinutes()).padStart(2, "0");
  return `${hh}:${mm}`;
}

function textos(tipo: TipoPush, paciente: string, hora: string): { title: string; body: string } {
  switch (tipo) {
    case "crisis":
      return {
        title: `Posible crisis: ${paciente}`,
        body: `Detectada a las ${hora}. Toca para verla y marcar Visto.`,
      };
    case "escalada":
      return {
        title: `Crisis sin atender: ${paciente}`,
        body: `Nadie la marcó como vista. Detectada a las ${hora}. Toca para verla.`,
      };
    case "falsa_alarma":
      return {
        title: `Falsa alarma: ${paciente}`,
        body: `El paciente canceló la alerta de las ${hora}.`,
      };
    default:
      throw new Error(`tipo desconocido: ${tipo}`);
  }
}

// Mensaje de la API HTTP v1 de FCM (seccion 2 del contrato). Un mensaje por token.
export function armarMensaje(e: EntradaMensaje) {
  const { title, body } = textos(e.tipo, e.paciente, horaLima(e.inicio));
  return {
    message: {
      token: e.token,
      notification: { title, body },
      data: {
        v: VERSION_CONTRATO,
        tipo: e.tipo,
        alerta_id: e.alerta_id,
        crisis_id: e.crisis_id,
        paciente: e.paciente,
        inicio: normalizarFecha(e.inicio),
        creada_en: normalizarFecha(e.creada_en),
        enviado_en: normalizarFecha(e.enviado_en),
      },
      android: {
        priority: "HIGH",
        ttl: TTL_ANDROID,
        notification: { channel_id: CANAL_ANDROID, tag: e.crisis_id },
      },
    },
  };
}
