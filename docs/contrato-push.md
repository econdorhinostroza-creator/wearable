# Contrato del mensaje push v0.1

Propuesta de Ariana, 17/12/2026. Lo usan la Edge Function `enviar-push` (backend, Elizabeth) y la
app móvil en el rol enfermero (Ariana). Como es un contrato, cualquier cambio sube la versión y
necesita el visto bueno de las otras dos personas.

Ejemplos que deben cumplir los dos lados: `docs/push/ejemplos.json`. La prueba de la función arma
el mensaje y lo compara con `mensaje`; la prueba de la app lee `mensaje.data` y lo compara con
`leido`.

## 1. Cuándo se envía

| Hecho en la base | Tipo de push | Quién lo recibe |
|---|---|---|
| Se inserta una alerta con `canal = 'push'` (el trigger `crisis_crea_alertas` crea una por enfermero) | `crisis` | El destinatario de esa alerta |
| `escalar_alertas()` inserta una alerta para el segundo contacto | `escalada` | El segundo contacto |
| `marcar_falsa_alarma()` llena `falsa_alarma_en` de una alerta (antes vacío) | `falsa_alarma` | El destinatario de esa alerta |

- Una alerta es `escalada` cuando su destinatario tiene `funcion = 'segundo_contacto'` para ese
  paciente y no tiene `funcion = 'enfermero'`. Si no, es `crisis`.
- Solo la base dispara el envío (con `pg_net`, al insertar o actualizar `alertas`). La función
  rechaza cualquier llamada sin el secreto compartido `PUSH_SECRETO`.
- Si falla el envío, la crisis y la alerta igual quedan guardadas: el disparador nunca hace fallar
  el guardado de una crisis.
- Se envía a todos los tokens del destinatario con `plataforma = 'android'` (la web llega en v0.2).
- Para que exista el push `escalada`, una tarea programada debe llamar `escalar_alertas()` cada
  minuto (pendiente en el backend).

## 2. El mensaje (FCM API HTTP v1)

`POST https://fcm.googleapis.com/v1/projects/{id_proyecto}/messages:send`, un mensaje por token:

```json
{
  "message": {
    "token": "<token del celular>",
    "notification": {
      "title": "Posible crisis: P-007",
      "body": "Detectada a las 20:01. Toca para verla y marcar Visto."
    },
    "data": {
      "v": "1",
      "tipo": "crisis",
      "alerta_id": "5b0c3c3e-8d0e-4c43-9a51-2f4b8f1a0a01",
      "crisis_id": "9e1f0a52-3c1d-4b7e-8f20-6d5a4c3b2a10",
      "paciente": "P-007",
      "inicio": "2026-12-17T01:01:00Z",
      "creada_en": "2026-12-17T01:01:20Z",
      "enviado_en": "2026-12-17T01:01:22Z"
    },
    "android": {
      "priority": "HIGH",
      "ttl": "3600s",
      "notification": {
        "channel_id": "alertas_crisis",
        "tag": "9e1f0a52-3c1d-4b7e-8f20-6d5a4c3b2a10"
      }
    }
  }
}
```

### Campos de `data` (todos son texto, como exige FCM)

| Campo | Contenido |
|---|---|
| `v` | Versión del contrato: `"1"`. La app ignora mensajes con otra versión y lo registra en el log |
| `tipo` | `crisis`, `escalada` o `falsa_alarma` |
| `alerta_id` | La alerta de ESTE destinatario. El botón Visto la usa |
| `crisis_id` | La crisis. Sirve para abrir su detalle y como `tag` |
| `paciente` | Código del paciente (`pacientes.codigo`). Nunca el nombre ni el DNI |
| `inicio` | `crisis.inicio` en UTC, ISO 8601 con `Z`, sin milisegundos |
| `creada_en` | `crisis.creado_en` en UTC: cuándo llegó la crisis al servidor |
| `enviado_en` | Cuándo la función mandó el push, en UTC |

Con `creada_en`, `enviado_en` y la hora de llegada, la app mide el retraso en cada prueba
(meta: menos de 10 s desde `creada_en` hasta que llega).

### Textos

La hora va en hora de Lima, en formato `HH:mm` de 24 horas.

| Tipo | Título | Cuerpo |
|---|---|---|
| `crisis` | `Posible crisis: {paciente}` | `Detectada a las {HH:mm}. Toca para verla y marcar Visto.` |
| `escalada` | `Crisis sin atender: {paciente}` | `Nadie la marcó como vista. Detectada a las {HH:mm}. Toca para verla.` |
| `falsa_alarma` | `Falsa alarma: {paciente}` | `El paciente canceló la alerta de las {HH:mm}.` |

### Parte `android`

- `priority: HIGH` despierta al celular aunque esté en reposo.
- `ttl: 3600s`: si el celular no tiene señal por más de 1 hora, el aviso ya no llega. La crisis
  sigue en el historial de la app y de la web.
- `channel_id: alertas_crisis`: canal que la app crea con importancia máxima y sonido.
- `tag` = `crisis_id`: el aviso de falsa alarma reemplaza en la bandeja al aviso de esa crisis.

## 3. Lo que hace la app

1. Al iniciar sesión (no en modo demo) pide permiso de notificaciones, obtiene el token y llama
   a `registrar_token_push(p_token, 'android')`. Lo repite cada vez que el token cambia.
2. Al cerrar sesión borra su fila de `tokens_push` y luego el token del celular. Así el celular
   deja de recibir avisos de esa cuenta.
3. Con la app cerrada o en segundo plano, Android muestra el aviso solo. Con la app abierta, la
   app lo muestra en el mismo canal `alertas_crisis`.
4. Al tocar el aviso abre la pantalla de la alerta (`alerta_id`). Si no hay sesión, pide iniciarla
   y después la abre.
5. El botón Visto actualiza `alertas.visto_en = now()` de esa alerta (lo permite la política
   `alertas_visto`). Cuando alguien marca Visto, `escalar_alertas()` ya no escala esa crisis.
6. Un `falsa_alarma` marca la crisis como cancelada en la pantalla si está abierta.

## 4. Lo que hace la función

1. Comprueba el secreto y lee la alerta, su crisis, el código del paciente, la función del
   destinatario y sus tokens, con la clave de servicio.
2. Arma un mensaje por token según la sección 2 y los envía en paralelo. Ante 429, 5xx o un
   error de red reintenta como máximo 2 veces (esperas de 0,5 s y 1,5 s) para no pasar los 10 s.
3. Si FCM responde que el token ya no existe (`UNREGISTERED`, o `INVALID_ARGUMENT` por token
   inválido), borra ese token de `tokens_push`.
4. Responde `{"enviados": n, "fallidos": n, "tokens_borrados": n}`.

## 5. Claves

| Clave | Dónde vive | Nunca |
|---|---|---|
| Cuenta de servicio de Firebase (JSON) | Secreto `FIREBASE_SERVICE_ACCOUNT` de la Edge Function: en la nube con `supabase secrets set` y en local en `backend/supabase/functions/.env` | En el repositorio, en chats ni en correos |
| `PUSH_SECRETO` | Secreto de la función y Vault de la base (local y nube) | En el repositorio |
| `google-services.json` y `firebase_options.dart` | Cada persona los baja de la consola de Firebase | En el repositorio (regla del equipo sobre claves) |

Cada persona del equipo es miembro del proyecto de Firebase y genera su propia clave cuando la
necesita, para que ninguna clave pase por chat.

## 6. Pendiente para v0.2

- Avisos en la web del enfermero (`plataforma = 'web'`, necesita clave VAPID).
- Avisar a los demás destinatarios cuando alguien marca Visto.
- Pasar del token de registro al Firebase Installation ID (FID). Firebase marcó `getToken()` como
  obsoleto en junio de 2026, pero el campo `token` de la API v1 acepta los dos durante la
  transición y no hay fecha de retiro, así que no afecta al piloto.
- Visto con la hora del servidor: hoy la app envía la hora del celular, y la política
  `alertas_visto` deja cambiar otras columnas de la alerta. Propuesta: una función
  `marcar_visto(p_alerta)` que use `now()` y quitar esa política.
- Qué debe ver el enfermero si la falsa alarma se procesa antes que el aviso de crisis (hoy solo
  recibe "Falsa alarma").
