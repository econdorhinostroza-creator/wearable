import zipfile
from pathlib import Path
from datetime import datetime, timezone
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

CARPETA = Path("raw/mayo/Empatica_Chronic")
SALIDA = Path("graficas")
SALIDA.mkdir(exist_ok=True)
RANGO = 300            # segundos a cada lado de la crisis
DESPLAZAMIENTO = 0     # prueba con -18000 si los tiempos estuvieran en hora de Lima

crisis = [float(x) + DESPLAZAMIENTO for x in (CARPETA / "1110.txt").read_text().split() if x.strip()]

def a_utc(t):
    return datetime.fromtimestamp(t, tz=timezone.utc).strftime("%Y-%m-%d %H:%M:%S")

def leer_csv(zf, nombre):
    with zf.open(nombre) as fh:
        t0 = float(fh.readline().decode().split(",")[0])
        fs = float(fh.readline().decode().split(",")[0])
        df = pd.read_csv(fh, header=None)
    return t0, fs, df

def ventana(t0, fs, valores, c):
    t = t0 + np.arange(len(valores)) / fs
    m = (t >= c - RANGO) & (t <= c + RANGO)
    return t[m] - c, valores[m]

for z in sorted(CARPETA.glob("*.zip")):
    try:
        zf = zipfile.ZipFile(z)
    except zipfile.BadZipFile:
        continue
    with zf:
        nombres = {n.split("/")[-1].upper(): n for n in zf.namelist()}
        if not {"BVP.CSV", "ACC.CSV", "EDA.CSV"} <= nombres.keys():
            continue
        t0, fs_b, bvp = leer_csv(zf, nombres["BVP.CSV"])
        fin = t0 + len(bvp) / fs_b
        dentro = [c for c in crisis if t0 <= c <= fin]
        if not dentro:
            continue
        ta, fa, acc = leer_csv(zf, nombres["ACC.CSV"])
        te, fe, eda = leer_csv(zf, nombres["EDA.CSV"])
        tags = []
        if "TAGS.CSV" in nombres:
            with zf.open(nombres["TAGS.CSV"]) as fh:
                tags = [float(l) + DESPLAZAMIENTO for l in fh.read().decode().split() if l.strip()]

    mag = (acc.iloc[:, :3].to_numpy() ** 2).sum(axis=1) ** 0.5 / 64
    eda_v = eda.iloc[:, 0].to_numpy()
    bvp_v = bvp.iloc[:, 0].to_numpy()

    for c in dentro:
        fig, ax = plt.subplots(3, 1, figsize=(10, 8), sharex=True)
        x, y = ventana(ta, fa, mag, c)
        ax[0].plot(x, y, lw=0.6)
        ax[0].axhline(1, ls=":", c="gray")
        ax[0].set_ylabel("ACC [g]")
        x, y = ventana(te, fe, eda_v, c)
        ax[1].plot(x, y, lw=0.8)
        ax[1].set_ylabel("EDA [uS]")
        x, y = ventana(t0, fs_b, bvp_v, c)
        ax[2].plot(x, y, lw=0.4)
        ax[2].set_ylabel("BVP")
        ax[2].set_xlabel("segundos desde la crisis")
        for a in ax:
            a.axvline(0, c="red")
            for t in tags:
                if abs(t - c) <= RANGO:
                    a.axvline(t - c, c="green", ls="--")
        fig.suptitle(f"{z.stem}  crisis {a_utc(c)} UTC")
        fig.tight_layout()
        ruta = SALIDA / f"crisis_{int(c)}.png"
        fig.savefig(ruta, dpi=110)
        plt.close(fig)
        print("guardada", ruta)