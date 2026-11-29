import zipfile
from pathlib import Path
from datetime import datetime, timezone
import pandas as pd

CARPETA = Path("raw/mayo/Empatica_Chronic")
VENTANA = 60  # segundos antes y despues de cada crisis

crisis = [float(x) for x in (CARPETA / "1110.txt").read_text().split() if x.strip()]

def a_utc(t):
    return datetime.fromtimestamp(t, tz=timezone.utc).strftime("%Y-%m-%d %H:%M:%S")

def leer_csv(zf, nombre):
    with zf.open(nombre) as fh:
        t0 = float(fh.readline().decode().split(",")[0])
        fs = float(fh.readline().decode().split(",")[0])
        df = pd.read_csv(fh, header=None)
    return t0, fs, df

cubiertas = set()

for z in sorted(CARPETA.glob("*.zip")):
    try:
        zf = zipfile.ZipFile(z)
    except zipfile.BadZipFile:
        continue
    with zf:
        nombres = {n.split("/")[-1].upper(): n for n in zf.namelist()}
        if "BVP.CSV" not in nombres:
            continue
        t0, fs_bvp, bvp = leer_csv(zf, nombres["BVP.CSV"])
        fin = t0 + len(bvp) / fs_bvp
        dentro = [c for c in crisis if t0 <= c <= fin]
        if not dentro:
            continue
        cubiertas.update(dentro)
        senales = {}
        for clave in ("ACC.CSV", "EDA.CSV", "BVP.CSV"):
            if clave in nombres:
                senales[clave[:-4]] = leer_csv(zf, nombres[clave])
        tags = []
        if "TAGS.CSV" in nombres:
            with zf.open(nombres["TAGS.CSV"]) as fh:
                tags = [float(l) for l in fh.read().decode().split() if l.strip()]

    print(f"\n=== {z.name}  inicio={a_utc(t0)}  fin={a_utc(fin)}  tags={len(tags)}")
    for c in dentro:
        partes = [f"crisis={a_utc(c)} (a {c - t0:.0f} s del inicio)"]
        for nombre, (t0s, fs, df) in senales.items():
            esperadas = 2 * VENTANA * fs
            i0 = max(0, int((c - VENTANA - t0s) * fs))
            i1 = min(len(df), int((c + VENTANA - t0s) * fs))
            w = df.iloc[i0:i1]
            cobertura = 100 * len(w) / esperadas
            if nombre == "EDA":
                ceros = 100 * (w.iloc[:, 0] <= 0.01).mean() if len(w) else 0
                partes.append(f"EDA cob={cobertura:.0f}% ceros={ceros:.0f}%")
            elif nombre == "ACC":
                mag = (w.iloc[:, :3] ** 2).sum(axis=1) ** 0.5 / 64 if len(w) else pd.Series([0.0])
                partes.append(f"ACC cob={cobertura:.0f}% max={mag.max():.2f} g")
            else:
                partes.append(f"BVP cob={cobertura:.0f}%")
        cerca = [t for t in tags if abs(t - c) <= VENTANA]
        partes.append(f"tags_cerca={len(cerca)}")
        print("  " + " | ".join(partes))

sin_sesion = [c for c in crisis if c not in cubiertas]
print(f"\nCrisis asignadas: {len(cubiertas)} de {len(crisis)}")
print(f"Crisis sin sesion: {len(sin_sesion)}")
for c in sin_sesion:
    print("  ", a_utc(c))