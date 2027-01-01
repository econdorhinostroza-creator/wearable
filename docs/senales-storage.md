# Señales de las crisis en Storage

Responsable: Elizabeth. Consume: Joseph (vista peri-ictal de la web) y Ariana (la app las sube).

## Bucket y rutas

- Bucket: `senales` (privado, máximo 20 MiB por archivo; solo `application/octet-stream` y `application/json`).
- Nombre del objeto en el bucket: `<código del paciente>/<nombre>.<extensión>`, con la extensión `.bin` (señal
  completa) o `.sub.json` (reducida). El nombre solo puede llevar letras, números, `-` y `_`; sin subcarpetas.
  Cualquier otro nombre lo rechaza la política de subida.
- **Nombre de una crisis real:** `<uuid del EVENTO>_<t_desde_ms>_<t_hasta_ms>`, por ejemplo
  `P-007/a1b2c3d4-0000-4000-8000-000000000001_120000_1019980.bin` y el mismo nombre con `.sub.json`.
  El uuid es el del mensaje EVENTO del contrato BLE (el mismo que identifica la crisis en la pulsera) y el
  rango es el de `senales.t_desde_ms` y `t_hasta_ms`. Un archivo ya subido no se reemplaza, así que un segundo
  tramo de la misma crisis (otro rango) es otro archivo con su propia fila.
- Los datos de prueba de Mayo se llaman por su id (`P-007/E01.bin`): es solo para el reproductor.
- `senales.ruta_storage` guarda el bucket y el nombre del objeto juntos: `senales/P-007/E01.bin`.
  Para usar el SDK, quita el prefijo `senales/`: `ruta_storage.replace(/^senales\//, '')`.
- La base **valida** `ruta_storage` al guardar la fila: debe empezar por `senales/<código del paciente de la
  crisis>/`, seguir con un nombre válido y terminar en `.sub.json` si `submuestreada = true` y en `.bin` si es
  `false`. Si no, `sincronizar` responde **400**. Reenviar el mismo lote no lo arregla: la app debe registrar el
  error y no reintentar ese lote.

## Cómo enlaza cada archivo con su fila

Cada crisis tiene **dos filas** en `senales` (clave natural: `crisis_id, t_desde_ms, t_hasta_ms, submuestreada`):

| Fila | submuestreada | ruta_storage | frecuencia_hz | Contenido |
|---|---|---|---|---|
| completa | false | `senales/P-007/<nombre>.bin` | 50 | Paquetes CRUDA del contrato BLE v0.1, uno detrás de otro |
| reducida | true | `senales/P-007/<nombre>.sub.json` | cubetas por segundo (~0,9 en una ventana de 18 min) | JSON de abajo, para graficar |

`t_desde_ms` y `t_hasta_ms` son iguales en las dos filas y están en el reloj de la pulsera
(milisegundos desde el arranque, el mismo de `crisis.t_ms_inicio`). Tiempo relativo al inicio de la
crisis: `(t_ms - crisis.t_ms_inicio) / 1000` segundos. Ese reloj vuelve a cero si la pulsera se reinicia
(`boot_id`): un archivo solo debe tener paquetes de un mismo `boot_id`, el de la crisis.

## Quién puede qué

| | Sube | Lee el archivo |
|---|---|---|
| Paciente | Solo a su carpeta | Sí |
| Enfermero asignado | No | Sí |
| Epileptólogo asignado | No | Sí |
| Admin | No | Sí |
| **Segundo contacto** | No | **No** (ve la crisis y las filas de `senales`, pero no descarga la señal) |

- Modificar o borrar: nadie con sesión de usuario. Un archivo ya subido no se reemplaza (`upsert: false`).
- La señal es un dato de salud: el segundo contacto recibe el aviso, no revisa la señal. Si más adelante debe
  verla, se cambia la política `senales_storage_leer` (función `ve_senales_paciente`) y se anota en
  `decisiones.md`.

## Quién genera el `.sub.json` y qué pasa si falta

- **La app** genera el `.bin` y el `.sub.json` de la misma ventana y sube los dos. El servidor no genera nada:
  no hay función que pueda fallar sin que la app se entere.
- Para portar el submuestreo a Dart sin desviarse del formato hay **pares de prueba sintéticos** en
  `datos/reproductor/pares_prueba/` (`<nombre>.bin` + `<nombre>.sub.json`, ninguno viene de un paciente).
  La prueba es: decodificar el `.bin`, submuestrear con las mismas reglas y obtener el `.sub.json`.
  El par 1 trae las seis señales; el par 2 no tiene EDA (`eda_us` todo `null`) y tiene un hueco de 5 s
  (cubetas en `null`). Referencia en Python: `senales_sub.py`; se regeneran con `generar_pares_prueba.py`.
- **Si falta la versión reducida** (no se subió todavía o falló), la web v1 muestra el resto de la crisis y el
  aviso «La señal de esta crisis aún no está disponible», y vuelve a consultar al recargar. No decodifica el `.bin`
  completo en el navegador.

## Cómo subirlas desde la app (receta)

1. Subir solo cuando la ventana está completa (FIN_VENTANA con `ok`).
2. Subir primero el `.bin` y después el `.sub.json`, con `upsert: false` y el `contentType` exacto:
   `application/octet-stream` para el `.bin` y `application/json` para el `.sub.json`.
   ```dart
   await supabase.storage.from('senales').uploadBinary(
     'P-007/$nombre.bin', bytes,
     fileOptions: const FileOptions(contentType: 'application/octet-stream', upsert: false));
   ```
3. Una respuesta **409 o 400 «Duplicate»** significa que ya estaba: cuenta como éxito.
4. Llamar a `sincronizar` con la crisis y sus dos filas de `senales`.
5. Borrar el archivo local solo después de recibir el 200 de `sincronizar`.

## Archivo `.sub.json` (versión 1)

Para graficar sin cargar 54 000 muestras por canal. El tiempo se divide en 1000 cubetas iguales y, de
cada canal, se guarda el **mínimo y el máximo de cada cubeta** (1000 + 1000 = 2000 puntos por canal).
Así no se pierden los picos: se dibuja como una banda entre `min` y `max`. La `version` va dentro del archivo.

```json
{
  "version": 1,
  "formato": "min_max_por_cubeta",
  "paciente": "P-007",
  "id_evento": "a1b2c3d4-0000-4000-8000-000000000001",
  "t_ms_inicio_crisis": 200000,
  "t_desde_ms": 120000,
  "t_hasta_ms": 1019980,
  "cubetas": 1000,
  "puntos_por_canal": 2000,
  "t_ms": [120000, 121080, "... 1000 valores: inicio de cada cubeta"],
  "unidades": {"acc_x_g": "g", "...": "..."},
  "canales": {
    "acc_x_g":   {"min": ["... 1000 valores"], "max": ["... 1000 valores"]},
    "acc_y_g":   {"min": [], "max": []},
    "acc_z_g":   {"min": [], "max": []},
    "acc_mag_g": {"min": [], "max": []},
    "ppg_ir":    {"min": [], "max": []},
    "eda_us":    {"min": [], "max": []}
  }
}
```

- `t_ms[i]` es el inicio de la cubeta `i` (reloj de la pulsera); cada cubeta dura
  `(t_hasta_ms - t_desde_ms + 20) / cubetas` ms (≈ 1,08 s en una ventana de 18 min).
- ACC en g (cuentas del ADXL345 × 0,0039); `acc_mag_g` es la magnitud del vector, calculada con
  las muestras, no con las envolventes.
- `ppg_ir`: cuentas crudas del infrarrojo. **El paquete BLE reserva 24 bits, pero el MAX30102 entrega 18**
  (máximo 262 143). Con la señal simulada de Mayo el valor es 8 388 608 + 100 × BVP del E4: ese desfase no
  aparecerá con la pulsera real, así que la web no debe fijar su escala con los datos de prueba. Para ver
  la forma, resta la media. Con cubetas de ~1 s es una envolvente, no se ven los latidos.
- `eda_us` en µS; `null` si no hay dato (la sesión E12 no tiene EDA útil: todo `null`).
- Cualquier valor `null` es una cubeta sin muestras o sin dato.

## Cómo leerlo (supabase-js)

```js
const { data: filas } = await supabase.from('senales')
  .select('ruta_storage, submuestreada, t_desde_ms, t_hasta_ms, frecuencia_hz')
  .eq('crisis_id', crisisId);
const reducida = filas.find(f => f.submuestreada);
if (!reducida) { /* mostrar «La señal de esta crisis aún no está disponible» */ }
const objeto = reducida.ruta_storage.replace(/^senales\//, '');
const { data: blob, error } = await supabase.storage.from('senales').download(objeto);
const sub = JSON.parse(await blob.text());
const x = sub.t_ms.map(t => (t - sub.t_ms_inicio_crisis) / 1000);   // segundos desde el inicio
```

## Archivo `.bin` (señal completa)

Los paquetes CRUDA tal como llegaron de la pulsera, uno detrás de otro: cabecera de 11 B
(`tipo 0x01, origen, seq, boot_id, t0, n`) y `n` muestras de 14 B (`ax, ay, az` int16, `red` y `ir`
24 bits, `eda` en mV, todo little-endian). El búfer previo a la detección (origen 2) va primero y la señal
en vivo (origen 0) después.

- **Versión:** el `.bin` no lleva versión propia: vale lo que diga el contrato BLE para el paquete CRUDA
  (hoy v0.1). Si el formato cambia, el archivo nuevo usa otra extensión (por ejemplo `.v2.bin`) y se agrega a la
  política de subida con una migración.
- **Decodificar:** `ble.decodificar` lee **un** paquete; para el archivo entero usa
  `ble.decodificar_archivo(bytes)` (datos/reproductor/ble.py), que recorre los paquetes y falla si el archivo
  está truncado. Para el submuestreo usa `senales_sub.muestras_de_paquetes(paquetes, boot_id=...)`.

## Cómo se generan y suben los de prueba

```
python cargar_prueba.py        (genera .bin, .sub.json y la carga SQL)
docker exec -i supabase_db_backend psql -U postgres -d postgres < reproduccion\carga_prueba.sql
python subir_senales.py CONTRASENA_DE_paciente007
```

Los pares sintéticos: `python datos/reproductor/generar_pares_prueba.py`. Pruebas de Python:
`python -m pytest datos/reproductor`.

Migraciones: `20261224180000_storage_senales.sql` (bucket y políticas) y
`20261227180000_storage_senales_ajustes.sql` (segundo contacto, nombres y validación de `ruta_storage`).
Prueba de las políticas y de la validación: `backend/supabase/pruebas/prueba_storage.sql` (26 casos).
