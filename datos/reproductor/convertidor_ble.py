"""Convierte los recortes de crisis (recortar_crisis.py) a mensajes del contrato BLE v0.1,
como si la pulsera hubiera detectado la crisis (modo etiqueta: el detector es la etiqueta).

Uso (desde la carpeta de datos, donde está recortes/):
    python convertidor_ble.py
    python convertidor_ble.py --retraso 10 --salida reproduccion
Salida: reproduccion/<id_evento>.jsonl (una línea por mensaje: t_ms, característica y bytes
en hex) y reproduccion/indice.csv. Solo lee los recortes; no los modifica.

Línea de tiempo de cada crisis (sección 7 del contrato):
  - detección = inicio etiquetado + retraso (por defecto 10 s)
  - EVENTO (en curso) al detectar; luego el búfer de los 3 min previos: CRUDA origen 2 y
    FIN_VENTANA origen 2; luego CRUDA en vivo (origen 0) hasta fin + 15 min
  - EVENTO (finalizada) al fin etiquetado; RESUMEN cada minuto; ESTADO al empezar y al detectar
Conversiones (provisionales, ver datos/reproductor/README.md):
  - todo se remuestrea a 50 Hz (interpolación lineal)
  - ACC: cuentas del E4 (1/64 g) -> cuentas del ADXL345 (3,9 mg por cuenta)
  - PPG: el E4 no da rojo ni infrarrojo; ir = 8 388 608 + 100 x BVP y red = 0 (opción A)
  - EDA: µS -> mV con eda_mV = 500 + 500·x/(1 + x), x = 0,1·G[µS] (R4 = R13 = 100 kΩ);
    0 si usar_eda = No (canal no disponible)
"""
import argparse
import csv
import json
from pathlib import Path

import numpy as np

import ble

ADXL_G_POR_CUENTA = 0.0039
OFFSET_IR = 8_388_608
ESCALA_BVP = 100
BOOT_ID = 1
BUFER_MS = 180_000
POST_MS = 900_000


def eda_a_mv(g_us):
    x = 0.1 * np.clip(g_us, 0, None)
    return 500 + 500 * x / (1 + x)


def a_50hz(t_inicio, fs, x, t_grid_s):
    t = t_inicio + np.arange(len(x)) / fs
    if x.ndim == 1:
        return np.interp(t_grid_s, t, x)
    return np.stack([np.interp(t_grid_s, t, x[:, j]) for j in range(x.shape[1])], axis=1)


def convertir(ruta, retraso_s, n):
    d = np.load(ruta)
    ev = ruta.stem
    usar_eda = True
    ind = ruta.parent / "indice.csv"
    if ind.exists():
        for fila in csv.DictReader(open(ind, encoding="utf-8")):
            if fila["id_evento"] == ev:
                usar_eda = fila.get("usar_eda", "Sí") != "No"

    desde, hasta = float(d["ventana_desde_utc"]), float(d["ventana_hasta_utc"])
    inicio, fin = float(d["inicio_utc"]), float(d["fin_utc"])
    t_boot = desde - 60                                   # encendido ficticio 1 min antes
    def ms(utc):
        return int(round((utc - t_boot) * 1000))

    t_ms = np.arange(ms(desde), ms(hasta), ble.PERIODO_MS)
    t_s = t_boot + t_ms / 1000
    acc = a_50hz(float(d["t_inicio_acc"]), 32, d["acc"].astype(float), t_s)
    eda = a_50hz(float(d["t_inicio_eda"]), 4, d["eda"].astype(float), t_s)
    bvp = a_50hz(float(d["t_inicio_bvp"]), 64, d["bvp"].astype(float), t_s)

    ax = np.clip(np.round(acc / 64 / ADXL_G_POR_CUENTA), -32768, 32767).astype(int)
    ir = np.clip(np.round(OFFSET_IR + ESCALA_BVP * bvp), 0, 2**24 - 1).astype(int)
    eda_mv = np.round(eda_a_mv(eda)).astype(int) if usar_eda else np.zeros(len(t_ms), int)
    muestras = [(int(a[0]), int(a[1]), int(a[2]), 0, int(r), int(e)) for a, r, e in zip(ax, ir, eda_mv)]

    det = ms(inicio + retraso_s)
    t_ini_ms, t_fin_ms = ms(inicio), ms(fin)
    uid = ble.uuid_v4_de(f"wearable-fbtcs/{d['sesion']}/{ev}")
    msgs = []                                             # (t_emision, orden, caracteristica, bytes)

    def agregar(t, car, b, orden=1):
        msgs.append((t, orden, car, b))

    agregar(int(t_ms[0]), "ESTADO", ble.estado(BOOT_ID, int(t_ms[0]), 3900, 0xFFFF, 0, 1, 0, 0), 0)
    agregar(det, "EVENTO", ble.evento(uid, BOOT_ID, t_ini_ms, 0, 100, 0), 0)

    # Búfer de los 3 min previos a la detección (origen 2), enviado en ráfaga al detectar
    i0, i1 = np.searchsorted(t_ms, det - BUFER_MS), np.searchsorted(t_ms, det)
    paquetes = 0
    for k in range(i0, i1, n):
        agregar(det, "CRUDA", ble.cruda(2, paquetes, BOOT_ID, int(t_ms[k]), muestras[k:min(k + n, i1)]), 2)
        paquetes += 1
    agregar(det, "CIERRE", ble.fin_ventana(2, BOOT_ID, int(t_ms[i0]), int(t_ms[i1 - 1]), paquetes, 1), 3)
    agregar(det, "ESTADO", ble.estado(BOOT_ID, det, 3900, 0xFFFF, 0, 1, 1, 0), 4)

    # En vivo (origen 0) desde la detección hasta fin + 15 min; cada paquete sale al llenarse
    fin_vivo = t_fin_ms + POST_MS
    i2 = np.searchsorted(t_ms, fin_vivo)
    for s, k in enumerate(range(i1, i2, n)):
        j = min(k + n, i2)
        agregar(int(t_ms[j - 1]) + ble.PERIODO_MS, "CRUDA", ble.cruda(0, s, BOOT_ID, int(t_ms[k]), muestras[k:j]), 5)

    agregar(t_fin_ms, "EVENTO", ble.evento(uid, BOOT_ID, t_ini_ms, t_fin_ms, 100, 1), 0)

    # RESUMEN de cada minuto completo
    mag = np.linalg.norm(acc / 64, axis=1)
    for m0 in range((int(t_ms[0]) // 60000 + 1) * 60000, int(t_ms[-1]) - 60000 + 1, 60000):
        sel = (t_ms >= m0) & (t_ms < m0 + 60000)
        actividad = int(min(65535, round(1000 * np.mean(np.abs(mag[sel] - 1)))))   # mg, provisional
        eda_media = int(round(eda_mv[sel].mean())) if usar_eda else 0
        calidad = 0b101 | (0b010 if usar_eda else 0)
        agregar(m0 + 60000, "RESUMEN", ble.resumen(BOOT_ID, m0, 0, eda_media, actividad, 100, calidad))

    msgs.sort(key=lambda x: (x[0], x[1]))
    cab = {"tipo": "cabecera", "id_evento": ev, "sesion": str(d["sesion"]), "boot_id": BOOT_ID,
           "epoch_utc_boot": t_boot, "retraso_s": retraso_s, "n_por_paquete": n, "usar_eda": usar_eda,
           "contrato": "BLE v0.1 (propuesta del 29-nov-2026)"}
    return cab, msgs, {"id_evento": ev, "mensajes": len(msgs), "cruda_bufer": paquetes,
                       "cruda_vivo": len(range(i1, i2, n)),
                       "duracion_s": round((t_ms[-1] - t_ms[0]) / 1000), "usar_eda": usar_eda}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--recortes", default="recortes")
    ap.add_argument("--salida", default="reproduccion")
    ap.add_argument("--retraso", type=float, default=10.0, help="s entre el inicio etiquetado y la detección")
    ap.add_argument("--mtu", type=int, default=247)
    a = ap.parse_args()
    salida = Path(a.salida)
    salida.mkdir(exist_ok=True)
    n = ble.n_por_paquete(a.mtu)
    filas = []
    for ruta in sorted(Path(a.recortes).glob("E*.npz")):
        cab, msgs, fila = convertir(ruta, a.retraso, n)
        with open(salida / f"{ruta.stem}.jsonl", "w", encoding="utf-8") as f:
            f.write(json.dumps(cab, ensure_ascii=False) + "\n")
            for t, _, car, b in msgs:
                f.write(json.dumps({"t_ms": t, "car": car, "hex": b.hex()}) + "\n")
        filas.append(fila)
        print(fila)
    with open(salida / "indice.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(filas[0]))
        w.writeheader()
        w.writerows(filas)


if __name__ == "__main__":
    main()
