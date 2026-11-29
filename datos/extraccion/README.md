# Extracción de datos

Código de extracción de ventanas y recortes de los datasets (Mayo y SeizeIT2).
Responsable: Elizabeth. Revisa: Joseph. Los datos completos no se suben aquí:
viven fuera del repositorio y se registran en datos/MANIFIESTO.csv.

Todos los scripts se ejecutan desde la carpeta de datos local, que debe tener
`raw/mayo/Empatica_Chronic/` (zips del E4 y 1110.txt), `intervalos_ictales.csv`
y `seizeit2/`. Formato de las salidas: docs/formato-ventanas.md.

## Mayo (My Seizure Gauge, Empatica E4)

| Orden | Script | Qué hace | Salida |
|---|---|---|---|
| 1 | verificar_sesiones.py | Ubica cada marca de 1110.txt en su sesión y mide la cobertura de ACC, EDA y BVP | Pantalla |
| 2 | graficar_crisis.py | Grafica ±300 s alrededor de cada marca de 1110.txt, para marcar los intervalos a mano | graficas/*.png |
| 3 | verificar_intervalos.py | Grafica cada intervalo de intervalos_ictales.csv con ±120 s de contexto, para revisarlo | verificacion/*.png |
| 4 | preprocesar_ventanas.py | Ventanas de 10 s filtradas y etiquetadas | ventanas/ventanas.npz, meta.csv, tabla_dataset.csv |
| 5 | recortar_crisis.py | Recortes crudos −3/+15 min de cada crisis ictal | recortes/*.npz, indice.csv |

intervalos_ictales.csv se escribió a mano a partir de las gráficas del paso 2.

## SeizeIT2 (OpenNeuro ds005873, solo acelerómetro)

| Orden | Script | Qué hace | Salida |
|---|---|---|---|
| 1 | seizeit2/descargar_eventos.py | Descarga los events.tsv de los 125 sujetos | seizeit2/ |
| 2 | seizeit2/buscar_fbtc.py | Lista las crisis tónico-clónicas | seizeit2/fbtc_candidatos.csv |
| 3 | seizeit2/descargar_mov.py | Descarga los EDF de movimiento de esos sujetos | seizeit2/sub-*/ses-*/mov/ |
| 4 | seizeit2/ventanas_seizeit2.py | Ventanas de 10 s de la magnitud del ACC | ventanas_seizeit2/ventanas_seizeit2.npz, meta.csv |

Ojo: en SeizeIT2 una ventana es ictal con cualquier solape con la crisis; en Mayo,
solo si su centro cae dentro del intervalo (solape de 5 s o más).

## Dependencias
numpy, pandas, scipy, matplotlib, mne y openneuro-py.
