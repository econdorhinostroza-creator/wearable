"""Saca 5 ventanas de muestra de ventanas.npz (Mayo) para la demo de la app y para pruebas.

Elige 3 ventanas ictales (la del medio de E01, E10 y E12) y 2 interictales (sin EDA en cero,
1 h antes de E01 y de E10, en la misma sesión). Lee el .npz por partes, sin cargarlo entero.

Uso (desde la carpeta de datos, donde está ventanas_completo/):
    python extraer_muestras.py "D:\\proyectos\\wearable\\datos\\muestras"
Salida en esa carpeta: muestras_mayo.npz, muestras_mayo.csv y muestras_mayo.json.
Solo lee ventanas.npz y meta.csv; no los modifica.
"""
import json
import sys
import zipfile
from pathlib import Path

import numpy as np
import pandas as pd
from numpy.lib import format as npf

NPZ = Path("ventanas_completo/ventanas.npz")
META = Path("ventanas_completo/meta.csv")
EVENTOS_ICTALES = ["E01", "E10", "E12"]
FS = {"acc": 32, "eda": 4, "bvp": 64}
UNIDADES = {"acc": "g (filtrado 0,5-15 Hz, sin gravedad)", "eda": "uS (pasabajos 1 Hz)",
            "bvp": "unidades del E4 (filtrado 0,5-8 Hz)"}


def elegir_filas(meta):
    filas = []
    for ev in EVENTOS_ICTALES:
        idx = meta.index[(meta.y == 1) & (meta.id_evento == ev)].to_numpy()
        filas.append(int(idx[len(idx) // 2]))
    for ev in ("E01", "E10"):
        primera = meta[(meta.y == 1) & (meta.id_evento == ev)].iloc[0]
        cand = meta[(meta.y == 0) & (meta.sesion == primera.sesion) & (meta.eda_cero_frac == 0)
                    & (meta.t_ini_utc <= primera.t_ini_utc - 3600)]
        if len(cand) == 0:
            raise SystemExit(f"No hay ventana interictal 1 h antes de {ev} en su sesión")
        filas.append(int(cand.index[-1]))
    return filas


def leer_filas(zf, clave, filas):
    """Lee solo las filas pedidas (ordenadas) del arreglo `clave` dentro del .npz."""
    with zf.open(clave + ".npy") as f:
        version = npf.read_magic(f)
        leer = npf.read_array_header_1_0 if version == (1, 0) else npf.read_array_header_2_0
        shape, fortran, dtype = leer(f)
        if fortran:
            raise SystemExit(f"{clave} está en orden Fortran; no previsto")
        bytes_fila = int(np.prod(shape[1:], dtype=np.int64)) * dtype.itemsize
        salida, actual = {}, 0
        for i in sorted(set(filas)):
            saltar = (i - actual) * bytes_fila
            while saltar > 0:                       # descomprime y descarta hasta la fila i
                trozo = f.read(min(saltar, 64 * 2**20))
                if not trozo:
                    raise SystemExit(f"{clave}: el archivo termina antes de la fila {i}")
                saltar -= len(trozo)
            datos = f.read(bytes_fila)
            salida[i] = np.frombuffer(datos, dtype=dtype).reshape(shape[1:]).copy()
            actual = i + 1
    return np.stack([salida[i] for i in filas])


def main(destino):
    destino = Path(destino)
    destino.mkdir(parents=True, exist_ok=True)
    meta = pd.read_csv(META, encoding="utf-8-sig")
    filas = elegir_filas(meta)
    print("Filas elegidas:", filas)

    with zipfile.ZipFile(NPZ) as zf:
        senales = {k: leer_filas(zf, k, filas) for k in ("acc", "eda", "bvp", "y")}
    m = meta.loc[filas].reset_index().rename(columns={"index": "fila_original"})
    if not (senales["y"] == m.y.to_numpy()).all():
        raise SystemExit("La columna y no coincide con meta.csv: algo está mal")

    np.savez_compressed(destino / "muestras_mayo.npz", acc=senales["acc"], eda=senales["eda"],
                        bvp=senales["bvp"], y=senales["y"], fila_original=m.fila_original.to_numpy())
    m.to_csv(destino / "muestras_mayo.csv", index=False)

    ventanas = []
    for j, r in m.iterrows():
        ventanas.append({
            "fila_original": int(r.fila_original), "sesion": r.sesion, "t_ini_utc": float(r.t_ini_utc),
            "y": int(r.y), "id_evento": "" if pd.isna(r.id_evento) else r.id_evento,
            "usar_acc": r.usar_acc, "usar_eda": r.usar_eda, "eda_cero_frac": float(r.eda_cero_frac),
            "acc": np.round(senales["acc"][j], 4).tolist(),
            "eda": np.round(senales["eda"][j], 4).tolist(),
            "bvp": np.round(senales["bvp"][j], 3).tolist(),
        })
    doc = {"fuente": "My Seizure Gauge (Mayo Clinic), Zenodo 10.5281/zenodo.17380899, CC BY 4.0",
           "duracion_s": 10, "fs_hz": FS, "unidades": UNIDADES, "ventanas": ventanas}
    with open(destino / "muestras_mayo.json", "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False)

    for p in sorted(destino.glob("muestras_mayo.*")):
        print(f"{p.name}: {p.stat().st_size / 1024:.0f} KB")
    print(m[["fila_original", "sesion", "y", "id_evento", "usar_eda", "eda_cero_frac"]].to_string(index=False))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
