# Ficha del modelo v1: detección de crisis

| Campo | Valor |
|---|---|
| Archivo | `exportado/modelo-v1.joblib` (guardado por `entrenamiento/etapa_prueba.py` como `modelo_epilepsia_honesto.pkl`) |
| Fecha de entrenamiento | 3 de noviembre de 2026 |
| Fecha de exportación | 29 de noviembre de 2026; validación por sesión añadida el 1 de diciembre de 2026 |
| Responsable | Joseph (revisa Elizabeth) |
| Algoritmo | Random Forest, 100 árboles, profundidad máxima 12, `random_state=42` |
| Librería | scikit-learn 1.9.1 (un modelo guardado con otra versión puede no abrir bien) |
| Uso recomendado | Demo del reproductor. No es un detector listo para uso clínico (ver validación por sesión). |

## Qué recibe y qué devuelve

- Entrada: una ventana de 10 s con ACC 320 x 3 (32 Hz), BVP 640 (64 Hz) y EDA 40 (4 Hz), tal como están en `ventanas.npz`, sin re-centrar. Las tres señales son obligatorias.
- Se calculan 9 características: media, desviación estándar y "energía" (máximo de |FFT|) de ACC, BVP y EDA. Para ACC se promedian los tres ejes.
- Salida de `inferencia.predecir`: `{"crisis": bool, "confianza": 0 a 100}`. La confianza es la probabilidad del modelo por 100; hay crisis si es mayor que 50.
- `predecir(ventana, modelo=...)` acepta también un modelo entrenado solo con ACC y BVP, que no exige EDA.

## Datos

- Dataset: My Seizure Gauge Long-term Wearable Data (Mayo): 254 744 ventanas de 10 s, 69 ictales. El `ventanas.npz` usado tiene el mismo SHA-256 que el del manifiesto (`37647C81...4E0DC1A8`), y el `meta.csv` coincide fila a fila (columna `y`).
- Según el equipo, todos los eventos parecen ser de un mismo paciente (1110).

## División original (por ventana) y su resultado

- Balanceo por submuestreo: 69 ictales y 69 normales (138 ventanas), dividido al azar por ventana, `random_state=42`: 110 para entrenar (54 ictales y 56 normales) y 28 para probar (15 ictales y 13 normales). Listado en `division_v1.csv`.
- Resultado en esa prueba: exactitud 92,86 % (26 de 28); crisis: precisión 0,88, sensibilidad 1,00; normal: sensibilidad 0,85; matriz [[11, 2], [0, 15]].
- **Este resultado es optimista.** Las ventanas ictales se solapan al 50 % y la división no respetó eventos ni sesiones, así que ventanas casi iguales quedaron a ambos lados. `division_v1.csv` no debe usarse como "datos no vistos" ni agregarse al manifiesto.

## Validación por sesión (reemplaza a la anterior)

Se deja fuera una sesión completa a la vez (E01, E09+E10 y E12), con todas sus ventanas normales. Tablas completas en `validacion_por_sesion_v1.md` y `.csv`; las ventanas de prueba de cada pliegue están en `division_por_sesion_v1.csv`; los modelos de cada pliegue, en `por_sesion/`. Se probaron dos variantes. La sesión de E12 no tiene EDA útil, así que en la variante con EDA se excluye del entrenamiento y ese pliegue no se evalúa.

**Con ACC + BVP + EDA** (pliegues E01 y E09+E10):

| Evento | Ventanas ictales detectadas | Ventanas normales marcadas como crisis | Falsas por hora aprox. |
|---|---|---|---|
| E01 | 21/21 (100 %) | 94/2089 (4,5 %) | 16 |
| E09 | 7/14 (50 %) | 37/2508 (1,5 %) | 5 |
| E10 | 13/17 (76 %) | 37/2508 (1,5 %) | 5 |

**Solo con ACC + BVP** (los tres pliegues):

| Evento | Ventanas ictales detectadas | Ventanas normales marcadas como crisis | Falsas por hora aprox. |
|---|---|---|---|
| E01 | 21/21 (100 %) | 373/2089 (17,9 %) | 64 |
| E09 | 11/14 (79 %) | 173/2508 (6,9 %) | 25 |
| E10 | 8/17 (47 %) | 173/2508 (6,9 %) | 25 |
| E12 | 17/17 (100 %) | 397/2289 (17,3 %) | 62 |

Las falsas por hora suponen que el detector evalúa una ventana cada 10 s (proporción de ventanas normales marcadas × 360; el doble si evalúa cada 5 s). Las ventanas normales de la base están muestreadas una por minuto, así que las horas no son horas continuas de registro.

- Los cuatro eventos se detectan en al menos una ventana, pero la sensibilidad por ventana va de 47 % a 100 %.
- La EDA ayuda a bajar las falsas alarmas (1,5 % a 4,5 % de las ventanas normales frente a 7 % a 18 % sin ella), pero aun así son varias por hora si se alertara ventana a ventana. Hace falta suavizar en el tiempo y ajustar el umbral antes de hablar de falsas alarmas por día.
- El modelo v1 exportado se entrenó con todas las ventanas, incluida la sesión de E12, que no tiene EDA útil. Al excluir esa sesión del entrenamiento, las falsas alarmas de la variante con EDA bajaron a menos de la mitad, lo que sugiere que esa EDA inservible lo perjudicaba. Conviene reentrenar una versión sin esa sesión.

## Modelos para la demo del reproductor

El modelo v1 se entrenó con ventanas de estas mismas crisis, así que **no sirve para la demo**: sus aciertos serían de datos ya vistos. Cada evento se prueba con el modelo del pliegue que dejó fuera su sesión (`por_sesion/`), según `demo_modelos_por_evento.csv`:

| Evento | Sesión | Modelo |
|---|---|---|
| E01 | 1598624269_A01EE3 | `modelo-completo-sin-E01` (ACC+BVP+EDA) |
| E09 y E10 | 1604525961_A02294 | `modelo-completo-sin-E09+E10` (ACC+BVP+EDA) |
| E12 | 1617460460_A01EEC | `modelo-sin_EDA-sin-E12` (solo ACC+BVP) |

En código: `inferencia.modelo_de_evento("E01")` devuelve ese modelo y se usa con `predecir(ventana, modelo=...)`. Las ventanas de prueba de cada pliegue están en `division_por_sesion_v1.csv`. Todas las ventanas de esas sesiones son de prueba para su modelo, también las que el reproductor recorta de los zips originales.

## Qué señales pesan más (modelo v1)

EDA_std 0,40; ACC_std 0,22; ACC_energia 0,13; EDA_energia 0,08; EDA_mean 0,08; BVP_std 0,03; ACC_mean 0,03; BVP_energia 0,02; BVP_mean 0,02. Las tres características de EDA suman cerca del 56 %.

## Limitaciones

1. Pocos eventos (4) y probablemente un solo paciente: no demuestra que funcione en otras personas.
2. Con tan pocos eventos, cada pliegue entrena con muy pocas ventanas ictales; las cifras varían mucho entre eventos.
3. Las falsas por hora dependen de cada cuánto evalúa el detector (ver la nota de las tablas): con una ventana cada 5 s serían el doble.
4. El modelo v1 necesita ACC, BVP y EDA y depende mucho de EDA. En ventanas sin EDA útil (E12, SeizeIT2) hay que usar la variante solo ACC+BVP, que da más falsas alarmas.
5. La "energía" incluye el componente de frecuencia cero, así que para EDA es casi igual a la media.
6. El contrato de la pulsera usa 50 Hz, cuentas del ADXL345 y mV. En modo modelo, el reproductor prepara la ventana con el código de `datos/extraccion` (mismos filtros, en g, sin re-centrar) y la pasa por `inferencia.py`. Con la pulsera real habrá que adaptar la entrada o reentrenar.
7. `entrenamiento/entrenar_ia.py` produce una versión con todas las ventanas balanceadas y sin prueba aparte; no se exporta porque no se puede evaluar de forma independiente.

## Próximos pasos

- Reentrenar sin la sesión de E12 en la variante con EDA.
- Suavizar en el tiempo (varias ventanas seguidas) y ajustar el umbral para bajar las falsas alarmas.
- Probar con más eventos o pacientes.
- Reentrenar con las revisiones del epileptólogo.
