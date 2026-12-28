# Convertidor y reproductor (E2.2)

Convierte los recortes de crisis de Mayo al formato de la pulsera (contrato BLE v0.1) y los
reproduce como si la pulsera hubiera detectado la crisis (modo etiqueta: el detector es la
etiqueta de intervalos_ictales.csv). Responsable: Elizabeth.

## Uso (desde la carpeta de datos, donde está recortes/)

```
python convertidor_ble.py
python reproductor.py reproduccion/E01.jsonl --verificar
python reproductor.py reproduccion/E01.jsonl --velocidad 10
```

- convertidor_ble.py: crea reproduccion/<id_evento>.jsonl (una línea por mensaje: t_ms,
  característica y bytes en hex; la primera línea es una cabecera) e indice.csv.
- reproductor.py: con --verificar decodifica y revisa todos los mensajes; sin él, los
  reproduce al ritmo real (o más rápido con --velocidad).
- ble.py: codifica y decodifica los mensajes; sirve de referencia para el decodificador de
  la app (A2.1). Los .jsonl sirven como datos de prueba.

## Línea de tiempo de cada crisis (sección 7 del contrato)
1. ESTADO al empezar (encendido ficticio 1 min antes del recorte; boot_id = 1).
2. Detección = inicio etiquetado + 10 s (--retraso): EVENTO en curso, búfer de los 3 min
   previos (CRUDA origen 2 + FIN_VENTANA origen 2) y ESTADO con bufer = 1.
3. CRUDA en vivo (origen 0) hasta fin + 15 min. EVENTO finalizada al fin etiquetado.
4. RESUMEN de cada minuto.

## Conversiones provisionales (confirmar con firmware y el equipo)
- Todo se remuestrea a 50 Hz con interpolación lineal (ACC 32 Hz, EDA 4 Hz, BVP 64 Hz).
- ACC: cuentas del E4 (1/64 g) -> cuentas del ADXL345 (3,9 mg por cuenta).
- PPG: el E4 no da rojo ni infrarrojo, solo BVP. ir = 8 388 608 + 100 x BVP; red = 0.
- EDA: eda_mV = 500 + 500·x/(1 + x), con x = 0,1·G[µS]. Sale de R4 = R13 = 100 kΩ y de los
  puntos de la ficha (1 µS -> 545,5 mV; 10 µS -> 750 mV). Si usar_eda = No (E12), va 0.
- RESUMEN: fc_lpm = 0 (sin dato); actividad = media de |magnitud − 1 g| en mg;
  calidad: PPG y ACC siempre ok, EDA según usar_eda; batería 100 %.
- uuid del evento: fijo por sesión y evento, con los bits de versión 4.
- Las señales de E4 no son las de la pulsera real: sirven para probar el flujo, no para
  validar el detector.

## Datos de prueba en Supabase y espacio por paciente (E2.3)

```
python cargar_prueba.py
docker exec -i supabase_db_backend psql -U postgres -d postgres < reproduccion\carga_prueba.sql
docker exec -i supabase_db_backend psql -U postgres -d postgres < reproduccion\medir_espacio.sql
```

- cargar_prueba.py: genera carga_prueba.sql (resúmenes, crisis con origen 'simulada' y señales
  del paciente P-007; cada crisis con su propio boot_id) y medir_espacio.sql. También deja la
  señal de cada crisis como la guardaría la app en reproduccion/senales/<id_evento>.bin.
- carga_prueba.sql se puede correr varias veces sin duplicar filas. db reset la borra.
- Subir las señales a Storage (después de cargar_prueba.py y de aplicar la migración de Storage):
  `python subir_senales.py CONTRASENA_DE_paciente007`. Sube los .bin y los .sub.json como el
  paciente P-007 (así se prueban las políticas). Formato y rutas: docs/senales-storage.md.

## Modo modelo (E3.1)

```
python reproductor_modelo.py
python reproductor_modelo.py --comparar-muestras "D:\proyectos\wearable\datos\muestras\muestras_mayo.npz"
```

- reproductor_modelo.py: prepara cada ventana de 10 s (cada 5 s) igual que
  preprocesar_ventanas.py, la pasa por modelo/inferencia.py (modelo v1 de Joseph) y emite los
  EVENTO con la confianza real. Deja en reproduccion_modelo/ los EVENTO (.jsonl), la confianza
  de cada ventana (_ventanas.csv) y resumen.csv: si detectó, retraso, sensibilidad por ventana
  y falsas alarmas.
- --comparar-muestras: comprueba que las ventanas preparadas desde los recortes son iguales a
  las de muestras_mayo.npz y que el modelo da la misma confianza.
- El modelo necesita EDA: E12 sale como "no evaluable".
- Los números son provisionales: modelo v1 se entrenó con una división por ventana (ver su
  ficha). Cuando Joseph exporte el modelo con división por sesión, basta volver a correrlo.
- Necesita las librerías de modelo/requirements.txt (scikit-learn 1.9.1).

## Señales submuestreadas y pares de prueba para la app
- senales_sub.py: versión reducida de la señal de una crisis (formato en docs/senales-storage.md).
- generar_pares_prueba.py: crea en pares_prueba/ dos pares `.bin` + `.sub.json` con señales sintéticas
  (sin datos de pacientes), para que la app pruebe su submuestreo contra esta referencia.
- Pruebas: `python -m pytest datos/reproductor`.
