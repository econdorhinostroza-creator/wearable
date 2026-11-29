# Muestras pequeñas

Ventanas de muestra para la demo de la app (A1.2), las pruebas del paquete core y la web.
Responsable: Elizabeth. Máximo 5 MB en total. Formato completo en docs/formato-ventanas.md.

## muestras_mayo (5 ventanas de 10 s)
- Fuente: My Seizure Gauge (Mayo Clinic), Zenodo 10.5281/zenodo.17380899, licencia CC BY 4.0.
  Citar: Brinkmann, B. y Nasseri, M. My Seizure Gauge Long-term Wearable Data.
- Ventanas: 3 ictales (la del medio de E01, E10 y E12) y 2 interictales (1 h antes de E01 y
  de E10, en la misma sesión y sin EDA en cero). E12 tiene usar_eda = No: su EDA no se usa.
- Señales: ACC 32 Hz (320 × 3, en g, filtrado 0,5–15 Hz, sin gravedad); EDA 4 Hz (40, µS,
  pasabajos 1 Hz); BVP 64 Hz (640, filtrado 0,5–8 Hz).
- Archivos:
  - muestras_mayo.npz: acc, eda, bvp, y y fila_original (fila en ventanas.npz).
  - muestras_mayo.csv: los datos de meta.csv de cada ventana.
  - muestras_mayo.json: lo mismo en JSON, para la app y la web.
- Se generan con datos/extraccion/extraer_muestras.py.
- Ojo (J2.2): estas ventanas pueden haber sido usadas al entrenar el modelo. Para medir el
  modelo en la demo, usar las ventanas que Joseph marque como de prueba.
