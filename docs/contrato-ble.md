# Contrato BLE v0.1: pulsera ↔ app móvil

Wearable FBTCS · Semillero Makita Lab (UNMSM)
Versión: v0.1 (propuesta, falta cerrarla con firmware) · Responsable: Ariana · Revisa: Elizabeth
Propuesta del equipo de app (Ariana) para cerrar con firmware · 29/11/2026
Actualizado el 01/01/2027 con la revisión de Joseph en #31 (cifrado, cola y confirmación de pendientes).

Marcas: ✅ igual que v0 · 🆕 cambio o agregado de v0.1 · 🤝 firmware debe confirmar

Este documento reemplaza la sección 4 de `contexto_equipo_APP_FINAL.md`. Si firmware
cambia algo, se sube la versión (v0.2, …) y se avisa al equipo de app.

---

## 0. Resumen de cambios respecto a v0

| # | Cambio | Por qué |
|---|--------|---------|
| 1 | 🆕 **MTU mínimo 32**. Sin él no se envían EVENTO ni CRUDA (quedan pendientes). | EVENTO mide 29 B y el MTU por defecto (23) solo deja 20 B útiles. |
| 2 | 🆕 **Búfer RAM pre-crisis de 3 min** + **captura automática** hasta 15 min después del fin. | La pantalla en vivo y la señal de cada crisis (−2/+15 min) no deben depender de la microSD. |
| 3 | 🆕 CRUDA: `origen = 2` (búfer RAM). | Distinguir búfer, vivo y SD. |
| 4 | 🆕 FIN_VENTANA lleva `origen` (1 byte más). | Cerrar tanto descargas de la SD como del búfer. |
| 5 | 🆕 Mensaje FIN_PENDIENTES (0x06). | La app necesita saber cuándo terminó la descarga de pendientes para confirmar. |
| 6 | 🆕 ESTADO lleva `bufer` y `motivo` (2 bytes más). | `motivo = 1` marca la respuesta a SYNC_HORA (base de la tabla `sync_hora`). |
| 7 | 🆕 Comandos 0x15 PEDIR_BUFER y 0x16 CONFIRMAR_BUFER. | Recuperar el búfer si la app no estaba conectada y liberarlo cuando ya se guardó. |
| 8 | 🆕 UUIDs GATT definidos (sección 2). | En v0 decía "generarlo una vez". |
| 9 | 🆕 Reglas de tiempo explícitas: `boot_id` en NVS, desborde de `t_ms`, `version_proto`. | Que la hora real nunca se invente. |
| 10 | 🆕 Orden de bytes del UUID del evento: el de la cadena de texto, no little-endian. | Es la fuente más común de errores al decodificar. |
| 11 | 🆕 Todas las características exigen enlace cifrado con emparejamiento. | Son datos de salud: no basta con proteger CONTROL. |
| 12 | 🆕 Regla para el desborde de la cola de muestras en vivo. | Que una pérdida se note y nunca frene la detección. |
| 13 | 🆕 CONFIRMAR_RECIBIDO lleva `cantidad` y se envía solo por tandas completas. | Que la pulsera no borre un dato que la app no guardó. |

---

## 1. Reglas generales

- Números en **little-endian** ✅. **Excepción** 🆕: `uuid[16]` va en el orden de la cadena
  de texto (`e5772d85-3b9c-…` → byte 0 = `0xE5`, byte 1 = `0x77`, …).
- Todo mensaje empieza con 1 byte `tipo`. La app decodifica por ese byte y verifica que
  llegó por la característica correcta.
- El largo de cada mensaje es **fijo** (salvo CRUDA, que depende de `n`). Si un paquete
  no mide lo esperado, la app lo descarta y cuenta el error. Firmware no debe agregar
  bytes al final sin subir la versión.
- Tiempo de la pulsera: `t` en ms desde el encendido (u32) + `boot_id` (u16) ✅.
- Periodo de muestreo fijo: **20 ms (50 Hz)**. La muestra k de un paquete CRUDA ocurre en
  `t0 + 20·k` ms. 🤝 Si firmware cambia la frecuencia, sube la versión del contrato.
- `version_proto` (en ESTADO): nibble alto = mayor, nibble bajo = menor. **v0.1 = `0x01`**.
  La app rechaza versiones mayores que la suya y muestra "actualiza la app".
- Seguridad 🆕 🤝: **todas** las características exigen un enlace cifrado con emparejamiento
  (LE Secure Connections con bonding). Sin enlace cifrado, la pulsera no envía notificaciones,
  no responde lecturas y no acepta escrituras en CONTROL.
  - La pulsera solo acepta emparejarse durante **60 s después de una pulsación larga del botón**.
    Fuera de esa ventana, solo se conecta con celulares ya emparejados (lista de permitidos).
  - Firmware define cómo se borra el emparejamiento para cambiar de celular.

---

## 2. Servicio GATT y características 🆕

Servicio: **`e5770000-3b9c-4384-b157-1474b0b8227c`**

| Característica | UUID | Propiedad | Mensajes |
|---|---|---|---|
| EVENTO  | `e5770001-3b9c-4384-b157-1474b0b8227c` | INDICATE (con acuse) | 0x02 |
| RESUMEN | `e5770002-3b9c-4384-b157-1474b0b8227c` | NOTIFY | 0x03 |
| CRUDA   | `e5770003-3b9c-4384-b157-1474b0b8227c` | NOTIFY | 0x01 |
| ESTADO  | `e5770004-3b9c-4384-b157-1474b0b8227c` | NOTIFY + READ | 0x04 |
| CIERRE  | `e5770005-3b9c-4384-b157-1474b0b8227c` | NOTIFY | 0x05 FIN_VENTANA, 0x06 FIN_PENDIENTES |
| CONTROL | `e5770006-3b9c-4384-b157-1474b0b8227c` | WRITE con respuesta (solo emparejado) | 0x10 – 0x16 |

(La característica que en v0 se llamaba FIN_VENTANA ahora se llama CIERRE porque también
lleva FIN_PENDIENTES.)

Todas las características requieren enlace cifrado (sección 1). 🆕 🤝

---

## 3. MTU 🆕 🤝

- **Requisito: MTU ≥ 32.** Un mensaje cabe en una notificación si mide ≤ MTU − 3.
  EVENTO mide 29 B → necesita MTU ≥ 32. Con el MTU por defecto (23) solo caben 20 B.
- La app pide `requestMtu(247)` apenas conecta y lee el MTU resultante.
- Firmware configura un MTU preferido de 247 (NimBLE: `NimBLEDevice::setMTU(247)`;
  ESP-IDF: `CONFIG_BT_NIMBLE_ATT_PREFERRED_MTU=247`) y recalcula `n` cuando cambia el MTU:

  `n = ⌊(MTU − 3 − 11) / 14⌋` → MTU 247: n = 16 (235 B) · MTU 32: n = 1 (25 B) ·
  MTU 517: n = 35 (501 B)

- **Si el MTU negociado es < 32:** firmware NO envía EVENTO ni CRUDA. Los guarda como
  pendientes y la pulsera sigue sonando sola. La app muestra "MTU insuficiente" y
  reconecta.
- Tamaños de los demás mensajes: RESUMEN 14 B, ESTADO 18 B, FIN_VENTANA 17 B,
  FIN_PENDIENTES 6 B, comandos ≤ 17 B (CONFIRMAR_RECIBIDO mide 9 B). Todos caben con MTU 23.

---

## 4. Mensajes pulsera → app

Columnas: byte de inicio · campo · tipo.

### 4.1 EVENTO (0x02) · 29 B · INDICATE ✅

| Byte | Campo | Tipo | Nota |
|---|---|---|---|
| 0 | tipo | u8 | `0x02` |
| 1 | uuid | 16 B | orden de cadena 🆕. 🤝 Versión 4: byte 6 = `(x & 0x0F) \| 0x40`, byte 8 = `(x & 0x3F) \| 0x80` |
| 17 | boot_id | u16 | |
| 19 | t_ini | u32 | inicio estimado de la crisis (ms) |
| 23 | t_fin | u32 | 0 mientras está en curso |
| 27 | confianza | u8 | 0–100 |
| 28 | estado | u8 | 0 en curso · 1 finalizada · 2 cancelada por botón |

El mismo `uuid` se reenvía al cambiar de estado. La app actualiza por `uuid`.

### 4.2 RESUMEN (0x03) · 14 B · NOTIFY ✅

| Byte | Campo | Tipo | Nota |
|---|---|---|---|
| 0 | tipo | u8 | `0x03` |
| 1 | boot_id | u16 | |
| 3 | t | u32 | 🆕 🤝 inicio del minuto resumido |
| 7 | fc_lpm | u8 | 🆕 0 = sin dato |
| 8 | eda_media_mV | u16 | 🆕 0 = sin dato |
| 10 | actividad | u16 | 🤝 unidades por definir |
| 12 | bateria_pct | u8 | 0–100 |
| 13 | calidad | u8 | bit 0 PPG ok · bit 1 EDA con contacto · bit 2 ACC ok |

### 4.3 CRUDA (0x01) · 11 + 14·n B · NOTIFY

| Byte | Campo | Tipo | Nota |
|---|---|---|---|
| 0 | tipo | u8 | `0x01` |
| 1 | origen | u8 | 0 vivo · 1 SD · **2 búfer RAM** 🆕 |
| 2 | seq | u16 | 🆕 contador **por origen**, da la vuelta módulo 65 536. Para 1 y 2 empieza en 0 en cada descarga; para 0 corre continuo (se reinicia al encender) y cuenta los paquetes **armados para enviar**, aunque la notificación falle: así, cada hueco es un paquete perdido |
| 4 | boot_id | u16 | |
| 6 | t0 | u32 | ms de la primera muestra |
| 10 | n | u8 | muestras en el paquete |
| 11 | muestras | n × 14 B | ver abajo |

Muestra (14 B): `ax` i16 (0) · `ay` i16 (2) · `az` i16 (4) · `red` u24 (6) · `ir` u24 (9) ·
`eda_mV` u16 (12).

### 4.4 ESTADO (0x04) · 18 B · NOTIFY + READ

| Byte | Campo | Tipo | Nota |
|---|---|---|---|
| 0 | tipo | u8 | `0x04` |
| 1 | boot_id | u16 | |
| 3 | t_ms | u32 | instante en que se arma el mensaje; en la respuesta a SYNC_HORA, el de la llegada del comando (sección 6) |
| 7 | bateria_mV | u16 | |
| 9 | sd_libre_MB | u16 | 🆕 `0xFFFF` = no hay microSD |
| 11 | errores | u16 | |
| 13 | version_fw | u16 | |
| 15 | version_proto | u8 | `0x01` = v0.1 |
| 16 | bufer | u8 | 🆕 0 grabando · 1 congelado (hay búfer de crisis sin confirmar) · 2 sin búfer |
| 17 | motivo | u8 | 🆕 0 periódico · 1 respuesta a SYNC_HORA · 2 lectura (READ) |

### 4.5 FIN_VENTANA (0x05) · 17 B · CIERRE 🆕

| Byte | Campo | Tipo | Nota |
|---|---|---|---|
| 0 | tipo | u8 | `0x05` |
| 1 | origen | u8 | 🆕 1 SD · 2 búfer RAM |
| 2 | boot_id | u16 | |
| 4 | t_desde | u32 | |
| 8 | t_hasta | u32 | |
| 12 | paquetes | u32 | paquetes CRUDA enviados (= último seq + 1) |
| 16 | ok | u8 | 1 completa · 0 faltan datos |

### 4.6 FIN_PENDIENTES (0x06) · 6 B · CIERRE 🆕

| Byte | Campo | Tipo | Nota |
|---|---|---|---|
| 0 | tipo | u8 | `0x06` |
| 1 | eventos | u16 | EVENTO enviados en esta tanda |
| 3 | resumenes | u16 | RESUMEN enviados en esta tanda |
| 5 | quedan | u8 | 1 = hay más; la app vuelve a pedir |

---

## 5. Comandos app → pulsera (CONTROL)

| Código | Nombre | Datos (después del código) | Respuesta |
|---|---|---|---|
| 0x10 | SYNC_HORA | epoch_utc_s u32 | ESTADO con `motivo = 1` |
| 0x11 | PEDIR_VENTANA | boot_id u16 · t_desde u32 · t_hasta u32 | CRUDA(origen 1)… + FIN_VENTANA(origen 1). Solo con SD |
| 0x12 | VIVO | 1 = transmitir · 0 = parar | CRUDA(origen 0). No detiene la captura de crisis |
| 0x13 | PEDIR_PENDIENTES | — | EVENTO… + RESUMEN… + FIN_PENDIENTES |
| 0x14 | CONFIRMAR_RECIBIDO | boot_id u16 · t_hasta u32 · cantidad u16 🆕 | Borra los pendientes de ese `boot_id` con `t ≤ t_hasta` **solo si** son exactamente `cantidad` (EVENTO + RESUMEN). Si no coincide, no borra nada y suma 1 a `errores` 🆕 |
| 0x15 | PEDIR_BUFER 🆕 | uuid[16] | CRUDA(origen 2)… + FIN_VENTANA(origen 2). `ok = 0` si ese búfer ya no existe |
| 0x16 | CONFIRMAR_BUFER 🆕 | uuid[16] | Libera el búfer y vuelve a grabar |

La app envía CONFIRMAR_* **solo después** de guardar en SQLite. Si el código es desconocido,
firmware lo ignora y suma 1 a `errores`.

---

## 6. Tiempo y tabla `sync_hora` 🆕 🤝

**Lo que firmware garantiza:**
1. `boot_id` se guarda en NVS y sube en 1 en cada encendido.
2. `t_ms` sale de `esp_timer` (cristal), es monótono y nunca se ajusta.
3. Si `t_ms` va a desbordar (49,7 días sin reiniciar), firmware sube `boot_id` como si
   fuera un encendido nuevo.
4. Al recibir SYNC_HORA, firmware responde con ESTADO(`motivo = 1`) cuyo `t_ms` se toma
   **en el momento en que llega la escritura**, antes de procesar otra cosa.
5. 💡 Mientras está conectada, envía ESTADO(`motivo = 0`) cada 10 min. Sirve como latido y
   para medir la deriva del reloj.
6. 💡 Guarda en NVS el último par (`boot_id`, `epoch`, `t_ms`), para nombrar archivos de la
   SD si se aprueba.

**Lo que hace la app (tabla local `sync_hora`):**

```sql
CREATE TABLE sync_hora (
  id              INTEGER PRIMARY KEY AUTOINCREMENT,
  dispositivo_id  TEXT    NOT NULL,
  boot_id         INTEGER NOT NULL,
  t_ms_sync       INTEGER NOT NULL,  -- t_ms del ESTADO(motivo = 1)
  epoch_ms_sync   INTEGER NOT NULL,  -- hora UTC del celular en el punto medio envío–respuesta
  rtt_ms          INTEGER NOT NULL,  -- ida y vuelta; si > 2000 ms se descarta y se reintenta
  creada_en       INTEGER NOT NULL
);
CREATE INDEX ix_sync ON sync_hora (dispositivo_id, boot_id, t_ms_sync);
```

- Cada conexión agrega una fila. Nunca se borra ni se edita.
- Hora real de un dato (`boot_id = b`, `t`): se toma la fila de ese dispositivo y boot con
  el `t_ms_sync` más cercano y se calcula `epoch_ms_sync + (t − t_ms_sync)`.
- Si no hay fila para ese `boot_id`, la hora queda **desconocida** (NULL). Se guarda el par
  crudo (`boot_id`, `t`), así que la hora se puede calcular después si llega una
  sincronización de ese mismo encendido. Los datos con hora desconocida no se suben.
- Error esperado: ≤ rtt/2 (decenas de ms) más la deriva del cristal (±20 ppm ≈ 1,7 s/día).

---

## 7. Captura automática de crisis 🆕 🤝

**Objetivo de la app:** guardar y dibujar la señal de cada crisis desde **2 min antes** del
inicio hasta **15 min después** del fin, aunque no haya microSD.

1. Firmware mantiene un **búfer circular en RAM con los últimos 3 min** de CRUDA.
2. Al detectar la crisis:
   - envía EVENTO(en curso) y lo guarda como pendiente;
   - **congela el búfer** (deja de sobrescribirlo);
   - si hay conexión, lo envía completo: CRUDA(origen 2, seq desde 0) y al final
     FIN_VENTANA(origen 2);
   - luego transmite en vivo CRUDA(origen 0) **hasta `t_fin` + 15 min**. Si la crisis se
     cancela con el botón, transmite hasta 2 min después de la cancelación 🤝.
3. Mientras envía el búfer, firmware encola las muestras en vivo, unos 10 s de cola
   (≈ 7 KB), y las manda después. No se mezclan.
   - **Si la cola se llena** 🆕 🤝 (por ejemplo, si el búfer tarda más de 10 s en bajar), firmware
     descarta los paquetes en vivo **más antiguos** de la cola. `seq` sigue contando, así que el
     descarte deja un hueco visible, y cada paquete descartado suma 1 a `errores`.
   - La detección, la alarma y la captura nunca se detienen por la cola.
4. Si se corta la conexión, firmware deja de transmitir y retoma al reconectar si todavía
   está dentro de la ventana. La app detecta los huecos por `seq`.
5. El búfer se libera (vuelve a grabar) con CONFIRMAR_BUFER o **60 min después del fin de
   la captura** 🤝, lo que ocurra primero. Mientras está congelado no hay búfer para otra
   crisis: es una limitación aceptada sin microSD.
6. Si la app no estaba conectada, al reconectar ve `ESTADO.bufer = 1`, recibe el EVENTO por
   PEDIR_PENDIENTES y pide el búfer con PEDIR_BUFER(uuid).

¿Por qué 3 min de búfer si la pantalla muestra −2 min? La pulsera detecta unos segundos
después del inicio clínico. Con 3 min hay margen hasta para 60 s de retraso en la
detección.

**Tamaño en RAM** 🤝: 3 min × 50 Hz × 14 B = **126 000 B (≈ 123 KiB)**. El ESP32-C3 tiene
400 KB de SRAM, pero NimBLE y el resto del firmware ocupan parte. Necesitamos que firmware
mida `heap_caps_get_largest_free_block(MALLOC_CAP_8BIT)` con BLE ya iniciado. Si no
alcanza, opciones en orden de preferencia de la app:

| Opción | RAM | Costo |
|---|---|---|
| A. 3 min completos | 126 000 B | ninguno |
| B. 3 min sin el canal rojo del PPG (11 B/muestra) | 99 000 B | sin SpO₂ en el búfer (no se usa para FBTCS) |
| C. 2 min completos | 84 000 B | el −2 min solo se cumple si la detección es casi inmediata |

Si se elige B, cambia el formato de CRUDA(origen 2) y hay que subir a v0.2.

**Transmisión:** con MTU 247 son unas 3 notificaciones/s (≈ 735 B/s). El búfer son
~563 paquetes y debería bajar en segundos 🤝 (medirlo).

---

## 8. Pendientes en memoria interna 🆕 🤝

Propuesta para cumplir "sin perder datos":

- Firmware guarda **todo** EVENTO y RESUMEN en flash (LittleFS o NVS) hasta recibir
  CONFIRMAR_RECIBIDO, **aunque ya lo haya notificado en vivo**. Las notificaciones no tienen
  acuse: si Android cerró la app en ese instante, el dato se perdería.
- La app confirma **solo tandas completas de PEDIR_PENDIENTES** 🆕: cuando termina una tanda
  (FIN_PENDIENTES), guarda todo en SQLite y compara lo guardado con `eventos` y `resumenes`.
  Si coincide, envía un CONFIRMAR_RECIBIDO por cada `boot_id` de la tanda, con `t_hasta` = el
  `t` del último registro de ese `boot_id` y `cantidad` = cuántos guardó. Si no coincide, no
  confirma y vuelve a pedir.
- Las notificaciones en vivo nunca se confirman por sí solas: cada 10 min la app pide los
  pendientes y confirma esa tanda. Los duplicados los resuelve la app (único por
  dispositivo + `boot_id` + `t`, y por `uuid` en eventos).
- Espacio: 14 B × 1440 resúmenes/día ≈ 20 KB/día.

---

## 9. Decisión de la microSD 🤝 (fecha límite: fin del Sprint 3)

| | Sin microSD | Con microSD |
|---|---|---|
| Señal de cada crisis | desde 3 min antes de la detección hasta 15 min después del fin, si el celular estaba conectado; si no, solo el búfer (si se pide antes de 60 min) | ±60 min siempre (PEDIR_VENTANA) |
| Celular lejos durante la crisis | se pierde la señal posterior | se recupera después |
| Vista peri-ictal del epileptólogo | −2/+15 min | ±60 min (pre, ictal, post completos) |
| Espacio | — | 700 B/s ≈ 60 MB/día; con 1 GB sobra |
| Costo para firmware | — | 4 pines SPI, consumo al escribir (medir), espacio en la PCB de 50×75 mm |

La app funciona en ambos casos: si `ESTADO.sd_libre_MB = 0xFFFF`, oculta la descarga
extendida. El Sprint 5 de la app ("descarga de la ventana extendida") depende de esta
decisión.

---

## 10. Para cerrar en la reunión con firmware

| # | Tema | Propuesta de app | Respuesta de firmware |
|---|---|---|---|
| 1 | MTU ≥ 32 y n según MTU | Sección 3 | |
| 2 | Tamaño del búfer en RAM | Opción A (126 000 B); medir heap libre | |
| 3 | Captura −3/+15 min y fin tras cancelación (+2 min) | Sección 7 | |
| 4 | Liberación del búfer (CONFIRMAR_BUFER o 60 min) | Sección 7 | |
| 5 | Garantías de tiempo (boot_id, desborde, ESTADO motivo 1) | Sección 6 | |
| 6 | Pendientes en flash hasta confirmar | Sección 8 | |
| 7 | microSD sí/no | Decidir antes del fin del Sprint 3 | |
| 8 | UUIDs GATT | Sección 2 | |
| 9 | Unidades de `actividad`, rango del ADXL345, R4/R13 | Pendiente desde v0 | |
| 10 | RESUMEN: `t` = inicio del minuto | Sección 4.2 | |
| 11 | Enlace cifrado en todas las características y emparejamiento solo tras pulsación larga (60 s) | Sección 1 | |
| 12 | Cola en vivo: descartar lo más antiguo, `seq` continuo y `errores` | Sección 7 | |
| 13 | CONFIRMAR_RECIBIDO con `cantidad` y borrado solo si coincide | Secciones 5 y 8 | |
| 14 | Cómo se borra el emparejamiento para cambiar de celular | Pendiente | |

Cuando todas las filas tengan respuesta, este documento pasa a **v0.1 acordado** y la
app fija `version_proto = 0x01`.
