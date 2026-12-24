# Señales de las crisis en Storage

Responsable: Elizabeth. Consume: Joseph (vista peri-ictal de la web) y Ariana (la app las sube).

## Bucket y rutas

- Bucket: `senales` (privado, máximo 20 MiB por archivo; solo `application/octet-stream` y `application/json`).
- Nombre del objeto en el bucket: `<código del paciente>/<id del evento>.<extensión>`, por ejemplo
  `P-007/E01.bin` y `P-007/E01.sub.json`.
- `senales.ruta_storage` guarda el bucket y el nombre del objeto juntos: `senales/P-007/E01.bin`.
  Para usar el SDK, quita el prefijo `senales/`: `ruta_storage.replace(/^senales\//, '')`.

## Cómo enlaza cada archivo con su fila

Cada crisis tiene **dos filas** en `senales` (clave natural: `crisis_id, t_desde_ms, t_hasta_ms, submuestreada`):

| Fila | submuestreada | ruta_storage | frecuencia_hz | Contenido |
|---|---|---|---|---|
| completa | false | `senales/P-007/E01.bin` | 50 | Paquetes CRUDA del contrato BLE v0.1, uno detrás de otro |
| reducida | true | `senales/P-007/E01.sub.json` | cubetas por segundo (~0,926) | JSON de abajo, para graficar |

`t_desde_ms` y `t_hasta_ms` son iguales en las dos filas y están en el reloj de la pulsera
(milisegundos desde el arranque, el mismo de `crisis.t_ms_inicio`). Tiempo relativo al inicio de la
crisis: `(t_ms - crisis.t_ms_inicio) / 1000` segundos.

## Quién puede qué

- Subir: el paciente, solo a su carpeta (`P-007/...` si es P-007). La app sube primero el archivo
  y después manda la fila por `sincronizar`.
- Leer: quien ve al paciente (él, su enfermero, su epileptólogo, el admin).
- Modificar o borrar: nadie con sesión de usuario. Un archivo ya subido no se reemplaza.

## Archivo `.sub.json` (versión 1)

Para graficar sin cargar 54 000 muestras por canal. El tiempo se divide en 1000 cubetas iguales y, de
cada canal, se guarda el **mínimo y el máximo de cada cubeta** (1000 + 1000 = 2000 puntos por canal).
Así no se pierden los picos: se dibuja como una banda entre `min` y `max`.

```json
{
  "version": 1,
  "formato": "min_max_por_cubeta",
  "paciente": "P-007",
  "id_evento": "E01",
  "t_ms_inicio_crisis": 200000,
  "t_desde_ms": 20000,
  "t_hasta_ms": 1099980,
  "cubetas": 1000,
  "puntos_por_canal": 2000,
  "t_ms": [20000, 21080, "... 1000 valores: inicio de cada cubeta"],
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
- `ppg_ir`: cuentas crudas del infrarrojo (24 bits). Con la señal simulada de Mayo es
  8 388 608 + 100 × BVP del E4; con la pulsera real será el valor del MAX30102. Si quieres ver
  la forma, resta la media. Con cubetas de ~1 s es una envolvente, no se ven los latidos.
- `eda_us` en µS; `null` si no hay dato (la sesión E12 no tiene EDA útil: todo `null`).
- Cualquier valor `null` es una cubeta sin muestras o sin dato.

## Cómo leerlo (supabase-js)

```js
const { data: filas } = await supabase.from('senales')
  .select('ruta_storage, submuestreada, t_desde_ms, t_hasta_ms, frecuencia_hz')
  .eq('crisis_id', crisisId);
const reducida = filas.find(f => f.submuestreada);
const objeto = reducida.ruta_storage.replace(/^senales\//, '');
const { data: blob, error } = await supabase.storage.from('senales').download(objeto);
const sub = JSON.parse(await blob.text());
const x = sub.t_ms.map(t => (t - sub.t_ms_inicio_crisis) / 1000);   // segundos desde el inicio
```

## Archivo `.bin` (señal completa)

Los paquetes CRUDA tal como llegaron de la pulsera, uno detrás de otro: cabecera de 11 B
(`tipo 0x01, origen, seq, boot_id, t0, n`) y `n` muestras de 14 B (`ax, ay, az` int16, `red` y `ir`
24 bits, `eda` en mV, todo little-endian). Se decodifica con `datos/reproductor/ble.py`
(`decodificar`). El búfer previo a la detección (origen 2) va primero y la señal en vivo (origen 0) después.

## Cómo se generan y suben los de prueba

```
python cargar_prueba.py        (genera .bin, .sub.json y la carga SQL)
docker exec -i supabase_db_backend psql -U postgres -d postgres < reproduccion\carga_prueba.sql
python subir_senales.py CONTRASENA_DE_paciente007
```

Migración: `20261224180000_storage_senales.sql`. Prueba de las políticas:
`backend/supabase/pruebas/prueba_storage.sql` (12 casos).
