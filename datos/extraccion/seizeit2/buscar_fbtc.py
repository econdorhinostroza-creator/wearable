"""Busca las crisis tónico-clónicas en los events.tsv de SeizeIT2 y guarda
seizeit2/fbtc_candidatos.csv (sujeto, tipo, onset, duracion).
Uso (desde la carpeta de datos, después de descargar_eventos.py): python buscar_fbtc.py"""
import glob
import os
import pandas as pd

RUTA = "seizeit2"
TC = {"sz_foc_f2b", "sz_gen_m_tonicClonic", "sz_uo_m_tonicClonic"}

filas = []
for f in glob.glob(os.path.join(RUTA, "sub-*", "ses-*", "eeg", "*events.tsv")):
    sujeto = os.path.normpath(f).split(os.sep)[-4]
    df = pd.read_csv(f, sep="\t")
    for _, r in df[df["eventType"].isin(TC)].iterrows():
        filas.append((sujeto, r["eventType"], r["onset"], r["duration"]))

res = pd.DataFrame(filas, columns=["sujeto", "tipo", "onset", "duracion"])
res.to_csv(os.path.join(RUTA, "fbtc_candidatos.csv"), index=False)
print("Total de crisis tónico-clónicas:", len(res))
print("Sujetos con FBTC:", res["sujeto"].nunique())
print(res.groupby("sujeto").size())
