# Espacio por paciente (E2.3)

Responsable: Elizabeth. Medido el 30-nov-2026 en Supabase local con las 4 crisis de Mayo
convertidas al contrato BLE v0.1 (datos/reproductor/cargar_prueba.py).

## Resultados

| Dato | Por paciente | Cómo se midió |
|---|---|---|
| Resúmenes (1 por minuto) | 311 KB por día ≈ 111 MB por año | 1 semana simulada (10 080 filas) en la tabla resumenes, con índices; dentro de una transacción con ROLLBACK |
| Señal de una crisis (−3/+15 min, 50 Hz) | 829 KB en promedio (819–843 KB) | Bytes CRUDA del búfer y del vivo, como los guardaría la app (reproduccion/senales/*.bin) |
| Fila de crisis y de señal | Despreciable (unos pocos KB) | Tablas crisis y senales con las 4 crisis cargadas |

## Qué significa
- Base de datos: 1 paciente ≈ 111 MB/año. Con 500 MB de base de datos alcanzan unos
  4 pacientes durante 1 año, o 4 veces más pacientes si se guardan 3 meses de resúmenes.
- Storage: 100 crisis ≈ 81 MB. Las señales pesan poco frente a los resúmenes.
- Lo que más ocupa son los resúmenes por minuto; si hiciera falta, la primera opción es
  borrar o agregar los resúmenes antiguos (por ejemplo, conservar 1 por hora después de 3 meses).

## Límites de la medición
- Supabase local; en la nube el tamaño de las tablas debe ser parecido, pero conviene confirmarlo.
- El tamaño de las señales se midió en archivo; ya existen las políticas de Storage (docs/senales-storage.md) y la versión submuestreada pesa unos 90 KB por crisis.
- Los resúmenes simulados tienen todos los campos llenos; con fc_lpm vacío ocuparían un poco menos.
- La señal usa el formato provisional del contrato v0.1 (14 B por muestra a 50 Hz).
