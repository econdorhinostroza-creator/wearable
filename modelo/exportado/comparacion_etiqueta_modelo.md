# Comparación etiqueta contra modelo

Cada recorte de crisis se pasa por el modelo del pliegue que dejó fuera su sesión (`demo_modelos_por_evento.csv`) con ventanas de 10 s cada 5 s, y se compara con la etiqueta del dataset. Fuente: `reproduccion_modelo/resumen.csv` de `datos/reproductor/reproductor_modelo.py`.

| Evento | Modelo | Detectada | Retraso (s) | Ventanas ictales detectadas | Falsas alarmas | Falsas por hora | Ventanas fuera marcadas |
|---|---|---|---|---|---|---|---|
| E01 | completo (E01) | sí | 5 | 100 % (22 ventanas) | 6 | 20.2 | 46 % |
| E09 | completo (E09+E10) | sí | 25 | 47 % (15 ventanas) | 7 | 23.6 | 40 % |
| E10 | completo (E09+E10) | sí | 25 | 76 % (17 ventanas) | 5 | 16.8 | 29 % |
| E12 | sin_EDA (E12) | sí | 5 | 100 % (18 ventanas) | 14 | 47.1 | 52 % |

## Dónde marca crisis el modelo

Ventanas marcadas como crisis sobre el total de ventanas de cada tramo del recorte (unos 3 min antes del inicio, la crisis y unos 15 min después).

| Evento | Antes de la crisis | Durante la crisis | Después de la crisis |
|---|---|---|---|
| E01 | 35/35 (100 %) | 22/22 (100 %) | 64/179 (36 %) |
| E09 | 3/35 (9 %) | 7/15 (47 %) | 82/179 (46 %) |
| E10 | 7/35 (20 %) | 13/17 (76 %) | 56/179 (31 %) |
| E12 | 1/35 (3 %) | 18/18 (100 %) | 110/179 (61 %) |

El tramo posterior a la crisis es el más largo del recorte y el cuerpo suele seguir alterado (movimiento, EDA alta): si las marcas se concentran ahí, no son falsas alarmas de la vida diaria. Por eso estas cifras no son comparables con las de la validación por sesión (`validacion_por_sesion_v1.md`), que mide sobre ventanas normales de cualquier momento del día.

El modelo detectó 4 de 4 eventos; el retraso va de 5 a 25 s (mediana 15 s).

## Cómo leer la tabla

- Retraso: final de la primera ventana con crisis dentro del evento menos el inicio etiquetado. Con ventanas de 10 s que cuentan como ictales desde que su centro entra en el evento, nunca baja de 5 s.
- Falsas alarmas: detecciones que empiezan fuera de la crisis. Cada recorte tiene solo unos 18 minutos fuera de la crisis, así que las falsas por hora son orientativas y pueden variar mucho.
- Ventanas fuera marcadas: porcentaje de ventanas sin crisis que el modelo marcó como crisis.
- Los eventos son de pocas crisis y, según el equipo, probablemente de un solo paciente: no demuestra que funcione en otras personas.
- E12 no tiene EDA útil, por eso usa el modelo solo ACC+BVP.
