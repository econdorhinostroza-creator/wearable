# Esquema de datos

Versión: v0.1 (borrador)
Responsable: Elizabeth. Consumen: Ariana (app) y Joseph (web).
El detalle exacto está en backend/supabase/migrations/20261124150000_esquema_inicial.sql.

## Roles
paciente, enfermero, epileptologo, admin. El rol vive en la tabla perfiles.

## Tablas

| Tabla | Para qué sirve | Campos principales |
|---|---|---|
| perfiles | Un perfil por usuario con sesión | id, rol, nombre |
| pacientes | Un paciente (código tipo P-007) | id, codigo, usuario_id |
| asignaciones | Quién cuida o revisa a cada paciente | paciente_id, usuario_id, funcion (enfermero, segundo_contacto, epileptologo) |
| dispositivos | Pulsera real o simulador | id, paciente_id, tipo, bateria, ultimo_dato |
| resumenes | Métricas por minuto | dispositivo_id, boot_id, t_ms, momento, fc_lpm, eda_us, actividad, calidad_ppg, calidad_eda, calidad_acc |
| crisis | Una crisis detectada | id, paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio, fin, confianza, origen, revision, inicio_corregido, fin_corregido, revisada_por, revisada_en, nota |
| senales | Señal cruda de una crisis, guardada en Storage | crisis_id, ruta_storage, t_desde_ms, t_hasta_ms, frecuencia_hz, submuestreada |
| alertas | Avisos enviados por una crisis | crisis_id, destinatario_id, canal (push o sms), enviada_en, visto_en, escalada_en, falsa_alarma_en |

## Claves naturales (para no duplicar al reenviar)
- resumenes: (dispositivo_id, boot_id, t_ms)
- crisis: (dispositivo_id, boot_id, t_ms_inicio)
- senales: (crisis_id, t_desde_ms, t_hasta_ms, submuestreada)

Ariana: la app debe enviar boot_id y t_ms de la pulsera tal cual; así reenviar un lote no duplica filas.

## Estados de revisión de una crisis
sin_revisar (por defecto), confirmada, falso_positivo. Solo el epileptólogo asignado o el admin los cambia.

## Quién ve y escribe qué
- Paciente: ve y escribe lo suyo (dispositivo, resúmenes, crisis y señales nuevas). No puede crear crisis ya confirmadas.
- Enfermero: ve a sus pacientes y marca "visto" en sus alertas.
- Epileptólogo: ve a sus pacientes y revisa crisis (confirmar, falso positivo, corregir marcas, notas).
- Admin: ve y modifica todo.
- Sin sesión: no ve nada.

## Pendiente
- Tabla de contactos y mensajes de falsa alarma (Sprint 4).
- (Hecho) Políticas de Storage para las señales: ver docs/senales-storage.md.
- Confirmar con Ariana y Joseph los campos que necesitan.

## API de sincronización (app → Supabase)

La app sube lo que recibió de la pulsera en lotes. Reenviar el mismo lote es seguro: no
duplica filas (claves naturales de arriba). La función de base de datos es
`sincronizar_lote(p jsonb)` (migración 20261129170000_sincronizar_lote.sql) y la app la llama
por la Edge Function `sincronizar`.

### Llamada

```
POST /functions/v1/sincronizar
Authorization: Bearer <token de sesión del paciente>
Content-Type: application/json
```

### Cuerpo

```json
{
  "dispositivo_id": "uuid del dispositivo del paciente",
  "bateria": 80,
  "resumenes": [
    {"boot_id": 1, "t_ms": 60000, "momento": "2026-11-29T20:01:00Z", "fc_lpm": 72,
     "eda_us": 3.2, "actividad": 12, "calidad_ppg": true, "calidad_eda": true, "calidad_acc": true}
  ],
  "crisis": [
    {"boot_id": 1, "t_ms_inicio": 120000, "inicio": "2026-11-29T20:02:00Z",
     "fin": "2026-11-29T20:03:30Z", "confianza": 90, "origen": "real",
     "senales": [
       {"ruta_storage": "senales/P-007/x.bin", "t_desde_ms": 0, "t_hasta_ms": 900000,
        "frecuencia_hz": 50, "submuestreada": false}
     ]}
  ]
}
```

| Campo | Obligatorio | Nota |
|---|---|---|
| dispositivo_id | Sí | Debe ser un dispositivo del paciente que llama |
| bateria | No | 0–100; actualiza dispositivos.bateria |
| resumenes | No | Hasta 5000 por lote. boot_id y t_ms tal cual vienen de la pulsera |
| crisis | No | Hasta 50 por lote. fin puede faltar y enviarse en otro lote; origen por defecto "real" |
| crisis[].senales | No | Datos de la señal ya subida a Storage (no los bytes) |

### Respuestas

| Código | Cuándo | Cuerpo |
|---|---|---|
| 200 | Lote guardado | `{"resumenes_nuevos": n, "crisis_nuevas": n, "senales_nuevas": n}` (0 si todo ya estaba) |
| 400 | Cuerpo no es JSON, dispositivo_id inválido, listas demasiado largas, valores mal formados o `ruta_storage` que no es de la carpeta del paciente (docs/senales-storage.md) | `{"error": "..."}` |
| 401 | Falta el token | `{"error": "falta el token"}` |
| 403 | El dispositivo no es del paciente que llama | `{"error": "..."}` |
| 404 | El dispositivo no existe | `{"error": "dispositivo no encontrado"}` |
| 405 | Método distinto de POST | `{"error": "usa POST"}` |

### Reglas
- Una crisis reenviada con fin (o confianza) completa los datos que faltaban, si aún está sin
  revisar. Una crisis ya confirmada o marcada como falso positivo no se modifica.
- Cada llamada actualiza dispositivos.ultimo_dato.
- La app debe reintentar el mismo lote si no recibe 200 (es seguro) y no reintentar los 400,
  403 y 404 sin corregir el lote.
- Probado: backend/supabase/pruebas/prueba_sincronizar.sql (base de datos) y la Edge Function
  en Supabase local (primer envío 200 con 3, 1, 1; reenvío 200 con 0, 0, 0; 401, 404 y 400).
