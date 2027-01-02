# Señal en vivo (Realtime: broadcast y presence)

Responsable del backend: Elizabeth. Consumen: Ariana (la app publica) y Joseph (la web mira, J4.2).

La app del paciente publica lo que le llega de la pulsera y la web del enfermero o del epileptólogo lo
dibuja en vivo. Es efímero: Realtime no guarda los mensajes ni los reenvía si alguien se desconecta. La
señal completa de la ventana sigue yendo a Storage al terminar (docs/senales-storage.md).

## Canal y permisos

- Canal: **`senales:<código del paciente>`**, por ejemplo `senales:P-007`. Tiene que ser un canal
  **privado** (`private: true`): solo en canales privados se aplican las políticas de abajo.
- Dos tipos de mensaje en ese canal:

| Tipo | Qué es | Quién lo envía | Quién lo recibe |
|---|---|---|---|
| `broadcast` | los trozos de señal | solo el paciente, en su propio canal | paciente, enfermero, epileptólogo y admin |
| `presence` | «alguien está mirando» | enfermero, epileptólogo y admin del paciente | los mismos cuatro (el paciente ve la presencia, pero no la anuncia) |

- El **segundo contacto** no participa en ninguno de los dos (misma regla que la señal cruda en Storage).
- Cualquier otro canal (`avisos:...`) o tipo no tiene política y queda negado.
- Las políticas están en la migración `20261229190000_realtime_senales_en_vivo.sql` y se prueban con
  `backend/supabase/pruebas/prueba_realtime.sql` (31 casos). Estas políticas no cambian qué filas reciben los
  cambios de crisis y alertas (`postgres_changes`): eso lo siguen decidiendo las RLS de esas tablas.
- **Ajuste del proyecto (una vez, en el panel de Supabase):** Realtime → Settings → desactivar
  **«Allow public access»**. Si está activo, alguien con la clave publicable podría usar un canal público con
  el mismo nombre, sin pasar por las políticas.
  **Ojo:** con ese ajuste desactivado, Supabase rechaza (`PrivateOnly`) todo cliente que no cree su canal con
  `private: true`, también los de `postgres_changes` (el panel del enfermero con crisis y alertas). Antes de
  desactivarlo, todas las suscripciones de la web y de la app deben crearse con `private: true`. Las de
  `postgres_changes` pueden ser privadas según la documentación de Supabase; qué exige exactamente un canal
  privado de ese tipo en `realtime.messages` se comprueba en la prueba integrada, y si hiciera falta una política
  más se agrega antes de desactivar el ajuste.
- Los permisos se evalúan al conectarse. Si se quita una asignación, esa persona puede seguir recibiendo
  hasta que venza o se renueve su token (y se vuelva a evaluar la política).

## Cómo funciona: transmitir solo si alguien mira

La pulsera no debería gastar batería ni datos en modo en vivo si nadie lo está viendo. Por eso:

1. **La web** (enfermero, epileptólogo, admin) abre la vista, se suscribe al canal y llama a `track` para
   anunciar que mira. Al cerrar la vista o la pestaña, `untrack` (o simplemente se desconecta).
2. **La app del paciente** se suscribe al mismo canal y escucha `presence` con `sync`. Transmite **solo si
   `presenceState()` no está vacío**. Cuando se vacía, deja de transmitir y le pide a la pulsera que apague el modo en vivo.
3. Al cambiar de vacío a con espectadores, la app pide a la pulsera el modo en vivo y empieza a publicar.

Reglas para que funcione:

- Registra el oyente de presencia **antes** de `subscribe()`, o el primer `sync` se pierde.
- **Envía solo cuando el estado sea `SUBSCRIBED`.** Si se manda antes, el mensaje sale por HTTP y no por el WebSocket.
- Llama siempre a `setAuth()` con la sesión iniciada antes de suscribirte (ver abajo).

## Uso en código (Flutter, tanto la web como la app)

Los dos clientes usan `supabase_flutter`. Las dos opciones del canal son obligatorias:
- `private: true`: sin eso el canal es público y las políticas no se aplican.
- `enabled: true`: activa Presence en el cliente. Con el valor por defecto (`false`) el cliente no recibe el estado de presencia.

Antes de suscribirse, con la sesión iniciada, el cliente llama a `supabase.realtime.setAuth()`.

**Web (quien mira: enfermero, epileptólogo o admin)**
```dart
await supabase.realtime.setAuth();
final canal = supabase.channel(
  'senales:P-007',
  opts: const RealtimeChannelConfig(private: true, enabled: true),
);
canal
  .onBroadcast(event: 'trozo', callback: (payload) { /* validar y dibujar */ })
  .subscribe((estado, error) async {
    if (estado == RealtimeSubscribeStatus.subscribed) {
      await canal.track({'rol': 'enfermero'});   // avisa a la app que alguien mira
    }
  });
// al cerrar la vista:
await canal.untrack();
await supabase.removeChannel(canal);
```

**App del paciente (quien transmite)**
```dart
await supabase.realtime.setAuth();
final canal = supabase.channel(
  'senales:P-007',
  opts: const RealtimeChannelConfig(private: true, enabled: true),
);
var suscrito = false;
var hayQuienMira = false;

canal
  .onPresenceSync((_) {                      // se registra ANTES de subscribe()
    hayQuienMira = canal.presenceState().isNotEmpty;
    // true: pedir el modo en vivo a la pulsera (VIVO = 1); false: dejar de transmitir y VIVO = 0
  })
  .subscribe((estado, error) {
    suscrito = estado == RealtimeSubscribeStatus.subscribed;
  });

// Por cada trozo de 50 muestras que llega de la pulsera:
if (suscrito && hayQuienMira) {
  await canal.sendBroadcastMessage(event: 'trozo', payload: {...});
}
```
Si el mensaje se envía antes de `SUBSCRIBED`, sale por HTTP y no por el WebSocket. Por eso se envía solo dentro
de esa condición.

Los nombres exactos (`onBroadcast`, `onPresenceSync`, `presenceState()`, `track`, `enabled`) dependen de la versión de
`supabase_flutter`: confirmarlos con la versión que usa el proyecto. Si alguien usara supabase-js, las opciones son las
mismas: `config: { private: true, presence: { enabled: true } }`.

## Mensaje `trozo` (broadcast)

Formato `v: 1`, **un trozo por segundo con 50 muestras** (50 Hz, como el `.bin` de Storage). Formato confirmado; lo implementa el PR #28.

Campos y validaciones (el receptor descarta el trozo que no las cumpla):
- `v`: versión del formato (entero 1).
- `boot_id`: entero. Identifica el arranque de la pulsera; cambia si se reinicia.
- `t_ms`: **lista de 50 enteros**, el instante de cada muestra en milisegundos según el reloj de la pulsera,
  **estrictamente crecientes** (a 50 Hz, 20 ms entre muestras seguidas).
- `acc_x_g`, `acc_y_g`, `acc_z_g`: 50 valores cada una, **sin null**.
- `ppg_ir`: 50 enteros **no negativos**, sin null.
- `eda_us`: 50 valores; **es la única señal que admite null** (por ejemplo, sin contacto).

El contrato de unidades y de tiempo es el de `docs/senales-storage.md`.

**Cortes de línea por pérdida de muestras.** El gráfico interrumpe el trazo, sin interpolar, cuando el salto entre
dos muestras seguidas supera **40 ms** (el doble del intervalo esperado de 20 ms). El salto se mide también entre la
última muestra de un trozo y la primera del siguiente. Al cambiar `boot_id` se reinicia el tramo: no se compara
con las muestras del arranque anterior. Una pérdida corta de trozos en vivo es normal (el canal no reenvía); la
señal completa está en Storage.

**Trozos repetidos.** Si llega un trozo con el mismo `boot_id` y los mismos `t_ms` que uno ya dibujado, la web lo descarta.

**Al reconectar** (el canal vuelve a `SUBSCRIBED`), la web conserva el búfer y corta el trazo si el salto entre la última
muestra anterior y la primera nueva supera 40 ms (PR #28).
