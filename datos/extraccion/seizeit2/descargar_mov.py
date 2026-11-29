"""Descarga los EDF de movimiento (mov) de los sujetos con crisis tónico-clónicas.
Uso (desde la carpeta de datos, después de buscar_fbtc.py): python descargar_mov.py
Necesita: pip install openneuro-py."""
import os
import subprocess
import pandas as pd

RUTA = "seizeit2"
subs = sorted(pd.read_csv(os.path.join(RUTA, "fbtc_candidatos.csv"))["sujeto"].unique())

for sub in subs:
    subprocess.run([
        "openneuro-py", "download",
        "--dataset=ds005873",
        "--tag=1.1.0",
        f"--include={sub}/*/mov",
        f"--target-dir={RUTA}",
    ])
    print("Listo:", sub)
