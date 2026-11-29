"""Dibuja cada intervalo de intervalos_ictales.csv (sombreado) con ±120 s de contexto
para comprobar que inicio y fin coinciden con la ráfaga. Guarda PNG en 'verificacion'."""
import zipfile
from pathlib import Path
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

CARPETA = Path("raw/mayo/Empatica_Chronic")
SALIDA = Path("verificacion"); SALIDA.mkdir(exist_ok=True)
CONTEXTO = 120
COLOR = {"ictal": "red", "probable": "orange", "dudosa": "gray"}
iv = pd.read_csv("intervalos_ictales.csv", encoding="utf-8-sig")
iv = iv[iv.tipo != "excluir"]


def leer_csv(zf, nombre):
    with zf.open(nombre) as fh:
        t0 = float(fh.readline().decode().split(",")[0])
        fs = float(fh.readline().decode().split(",")[0])
        df = pd.read_csv(fh, header=None)
    return t0, fs, df.to_numpy(dtype=float)


for z in sorted(CARPETA.glob("*.zip")):
    try:
        zf = zipfile.ZipFile(z)
    except zipfile.BadZipFile:
        continue
    with zf:
        nombres = {n.split("/")[-1].upper(): n for n in zf.namelist()}
        if not {"BVP.CSV", "ACC.CSV", "EDA.CSV"} <= nombres.keys():
            continue
        tb, fb, bvp = leer_csv(zf, nombres["BVP.CSV"])
        ta, fa, acc = leer_csv(zf, nombres["ACC.CSV"])
        te, fe, eda = leer_csv(zf, nombres["EDA.CSV"])
    fin_ses = tb + len(bvp) / fb
    for _, r in iv.iterrows():
        if not (tb <= r.inicio_utc <= fin_ses):
            continue
        a, b = r.inicio_utc - CONTEXTO, r.fin_utc + CONTEXTO
        mag = np.sqrt((acc[:, :3] ** 2).sum(axis=1)) / 64
        fig, ax = plt.subplots(3, 1, figsize=(10, 8), sharex=True)
        for axi, (t0, fs, y, nom) in zip(ax, [(ta, fa, mag, "ACC [g]"), (te, fe, eda[:, 0], "EDA [uS]"), (tb, fb, bvp[:, 0], "BVP")]):
            t = t0 + np.arange(len(y)) / fs
            m = (t >= a) & (t <= b)
            axi.plot(t[m] - r.inicio_utc, y[m], lw=0.6)
            axi.axvspan(0, r.fin_utc - r.inicio_utc, color=COLOR[r.tipo], alpha=0.2)
            axi.set_ylabel(nom)
        ax[2].set_xlabel("segundos desde el inicio propuesto")
        fig.suptitle(f"{r.id_evento} ({r.tipo})  {r.inicio_iso} a {r.fin_iso} UTC")
        fig.tight_layout()
        fig.savefig(SALIDA / f"{r.id_evento}.png", dpi=110)
        plt.close(fig)
        print("guardada", r.id_evento)