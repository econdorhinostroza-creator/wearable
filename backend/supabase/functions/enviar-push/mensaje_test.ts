// Prueba del contrato push: armarMensaje(entrada) debe ser igual a `mensaje` en docs/push/ejemplos.json.
// Uso (desde backend/supabase/functions/enviar-push): deno test --allow-read mensaje_test.ts
import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import { armarMensaje, horaLima, normalizarFecha } from "./mensaje.ts";

const ruta = new URL("../../../../docs/push/ejemplos.json", import.meta.url);
const ejemplos = JSON.parse(Deno.readTextFileSync(ruta));

for (const caso of ejemplos.casos) {
  Deno.test(`contrato: ${caso.nombre}`, () => {
    assertEquals(armarMensaje(caso.entrada), caso.mensaje);
  });
}

Deno.test("horaLima: los segundos se truncan y no hay hora 24", () => {
  assertEquals(horaLima("2026-12-17T13:05:59+00:00"), "08:05");
  assertEquals(horaLima("2026-12-17T05:00:00Z"), "00:00");
  assertEquals(horaLima("2026-12-17T04:59:59Z"), "23:59");
  assertEquals(horaLima("2026-12-17T01:01:00.999+00:00"), "20:01");
});

Deno.test("normalizarFecha: formatos de PostgREST", () => {
  assertEquals(normalizarFecha("2026-12-17T01:01:00.123+00:00"), "2026-12-17T01:01:00Z");
  assertEquals(normalizarFecha("2026-12-17T01:01:20.456789+00:00"), "2026-12-17T01:01:20Z");
  assertEquals(normalizarFecha("2026-12-17 01:01:20+00"), "2026-12-17T01:01:20Z");
  assertEquals(normalizarFecha("2026-12-16T20:01:20-05:00"), "2026-12-17T01:01:20Z");
  assertEquals(normalizarFecha("2026-12-17T01:01:22.900Z"), "2026-12-17T01:01:22Z");
});

Deno.test("fechas invalidas lanzan error", () => {
  assertThrows(() => normalizarFecha("ayer"));
  assertThrows(() => horaLima(""));
});
