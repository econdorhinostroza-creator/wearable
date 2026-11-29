"""Descarga los events.tsv de SeizeIT2 (OpenNeuro ds005873 v1.1.0) de los 125 sujetos.
Uso (desde la carpeta de datos): python descargar_eventos.py
Necesita: pip install openneuro-py. Guarda en ./seizeit2 (fuera del repositorio)."""
import subprocess

RUTA = "seizeit2"

for i in range(1, 126):
    sub = f"sub-{i:03d}"
    subprocess.run([
        "openneuro-py", "download",
        "--dataset=ds005873",
        "--tag=1.1.0",
        f"--include={sub}/*/eeg/*events.tsv",
        f"--target-dir={RUTA}",
    ])
    print("Listo:", sub)
