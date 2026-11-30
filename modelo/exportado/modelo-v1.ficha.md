# Ficha del modelo v1: detección de crisis

| Campo | Valor |
|---|---|
| Archivo | `exportado/modelo-v1.joblib` (guardado por `entrenamiento/etapa_prueba.py` como `modelo_epilepsia_honesto.pkl`) |
| Fecha de entrenamiento | 3 de noviembre de 2026 |
| Fecha de exportación | 29 de noviembre de 2026 |
| Responsable | Joseph (revisa Elizabeth) |
| Algoritmo | Random Forest, 100 árboles, profundidad máxima 12, `random_state=42` |
| Librería | scikit-learn 1.9.1 (un modelo guardado con otra versión puede no abrir bien) |

## Qué recibe y qué devuelve

- Entrada: una ventana de 10 s con ACC 320 x 3 (32 Hz), BVP 640 (64 Hz) y EDA 40 (4 Hz), en las unidades del dataset de entrenamiento. Las tres señales son obligatorias.
- Se calculan 9 características: media, desviación estándar y "energía" (máximo de |FFT|) de ACC, BVP y EDA. Para ACC se promedian los tres ejes.
- Salida de `inferencia.predecir`: `{"crisis": bool, "confianza": 0 a 100}`. La confianza es la probabilidad del modelo por 100; hay crisis si es mayor que 50.

## Datos

- Dataset: My Seizure Gauge Long-term Wearable Data (Mayo), en ventanas de 10 s (`ventanas.npz`).
- Balanceo: submuestreo de las ventanas normales hasta igualar las de crisis, unas 140 ventanas en total (la cifra exacta está en `division_v1.csv`).
- División: 80 % entrenamiento y 20 % prueba, al azar por ventana, `random_state=42`. Unas 112 ventanas para entrenar y 28 para probar (13 normales y 15 de crisis).
- Qué ventanas quedaron en cada conjunto: `exportado/division_v1.csv`, reconstruido con `entrenamiento/reproducir_division_prueba.py`, que además comprueba que el modelo reproduce el resultado de abajo.

## Resultado en la prueba (28 ventanas)

| Clase | Precisión | Sensibilidad | F1 | Ventanas |
|---|---|---|---|---|
| Normal | 1,00 | 0,85 | 0,92 | 13 |
| Crisis | 0,88 | 1,00 | 0,94 | 15 |

- Exactitud: 92,86 % (26 de 28).
- Matriz de confusión: [[11, 2], [0, 15]]. Dos ventanas normales se marcaron como crisis y ninguna crisis se perdió.

## Qué señales pesan más

EDA_std 0,40; ACC_std 0,22; ACC_energia 0,13; EDA_energia 0,08; EDA_mean 0,08; BVP_std 0,03; ACC_mean 0,03; BVP_energia 0,02; BVP_mean 0,02. Las tres características de EDA suman cerca del 56 %.

## Limitaciones

1. La división fue por ventana, no por evento. Las ventanas de una misma crisis se parecen mucho, así que si unas quedaron en entrenamiento y otras en prueba, el resultado sale mejor de lo real.
2. La prueba tiene solo 28 ventanas: cada una mueve la exactitud unos 3,6 puntos.
3. La prueba está balanceada, así que no mide las falsas alarmas por hora. Con la proporción real de ventanas normales pueden ser muchas más.
4. Los datos son de Mayo, con pocos eventos y, según la ficha de formato del equipo, probablemente un solo paciente. No hay evidencia de que funcione en otras personas.
5. Necesita ACC, BVP y EDA. Las ventanas sin EDA (E12, SeizeIT2) no se pueden evaluar.
6. La "energía" incluye el componente de frecuencia cero, así que para EDA es casi igual a la media.
7. El contrato de la pulsera usa 50 Hz, cuentas del ADXL345 y mV. El reproductor debe convertir la ventana al formato de entrenamiento antes de llamar a `predecir` (a acordar con Elizabeth).
8. `entrenamiento/entrenar_ia.py` produce una versión con todas las ventanas balanceadas y sin prueba aparte (`modelo_epilepsia_rf_optimizado.pkl`). No se exporta porque no se puede evaluar de forma independiente.

## Próximos pasos

- Evaluar dejando un evento fuera cada vez.
- Medir las falsas alarmas por hora con la proporción real de ventanas normales (`reproducir_division_prueba.py --falsas-alarmas`).
- Reentrenar con las revisiones del epileptólogo.
