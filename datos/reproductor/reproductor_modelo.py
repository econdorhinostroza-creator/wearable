"""E3.1: reproductor en modo modelo. Pasa cada recorte de crisis por el modelo de Joseph
(modelo/inferencia.py) y emite los EVENTO del contrato BLE v0.1 con la confianza real.

Uso (desde la carpeta de datos, donde está recortes/):
    python reproductor_modelo.py
    python reproductor_modelo.py --salida reproduccion_modelo --separacion 1
Salida en reproduccion_modelo/:
  - <id_evento>.jsonl: cabecera + los EVENTO (en curso y finalizada) de cada detección.
  - <id_evento>_ventanas.csv: la confianza de cada ventana, para graficar.
  - resumen.csv: por crisis, si se detectó, el retraso y las falsas alarmas.
Solo lee los recortes y el modelo; no los modifica.

Cómo prepara cada ventana (igual que datos/extraccion/preprocesar_ventanas.py):
  ACC en g (cuentas/64) con pasa banda 0,5–15 Hz; EDA con pasabajos 1 Hz; BVP con pasa banda
  0,5–8 Hz; Butterworth de orden 4 con filtrado en ambos sentidos. Sin re-centrar.
  Diferencia: aquí se filtra el recorte (~20 min) y no la sesión entera, así que los primeros
  y últimos segundos del recorte pueden diferir un poco de ventanas.npz.
Ventanas de 10 s cada 5 s. Una detección agrupa ventanas seguidas con crisis (se permite
--separacion ventanas sin crisis entre ellas). EVENTO en curso al final de la primera ventana
de la detección; EVENTO finalizada al final de la última.
Evaluación (con la misma regla de etiqueta de las ventanas: centro dentro del intervalo):
  - detectada: alguna ventana ictal marcada como crisis; retraso = final de la primera − inicio.
  - sensibilidad_ventanas_%: ventanas ictales marcadas como crisis.
  - falsas_alarmas: detecciones que empiezan fuera de la crisis (aunque luego la alcancen).
  - ventanas_crisis_fuera_%: ventanas no ictales marcadas como crisis.
  Cada recorte tiene solo ~18 min fuera de la crisis: las falsas por hora son orientativas.
"""
import argparse
import csv
import json
import sys
from pathlib import Path

import numpy as np
from scipy.signal import butter, sosfiltfilt

RAIZ = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(RAIZ / "modelo"))
import ble  # noqa: E402
import inferencia  # noqa: E402

VENT, PASO = 10, 5
FS = {"acc": 32, "eda": 4, "bvp": 64}
BOOT_ID = 1


def filtrar(x, fs, tipo, f):                 # idéntico a preprocesar_ventanas.py
    sos = butter(4, f, btype=tipo, fs=fs, output="sos")
    if len(x) <= 50:
        return x
    return sosfiltfilt(sos, x, axis=0)


def preparar(d):
    acc = filtrar(d["acc"][:, :3].astype(float) / 64.0, 32, "bandpass", [0.5, 15])
    eda = filtrar(d["eda"].astype(float), 4, "lowpass", 1.0)
    bvp = filtrar(d["bvp"].astype(float), 64, "bandpass", [0.5, 8])
    return {"acc": acc, "eda": eda, "bvp": bvp}


def usar_eda_de(ruta):
    ind = ruta.parent / "indice.csv"
    if ind.exists():
        for fila in csv.DictReader(open(ind, encoding="utf-8")):
            if fila["id_evento"] == ruta.stem:
                return fila.get("usar_eda", "Sí") != "No"
    return True


def detecciones(crisis, separacion):
    """Agrupa índices de ventanas con crisis en (primera, última)."""
    grupos, actual = [], None
    for k, c in enumerate(crisis):
        if not c:
            continue
        if actual and k - actual[1] <= separacion + 1:
            actual[1] = k
        else:
            actual = [k, k]
            grupos.append(actual)
    return [tuple(g) for g in grupos]


def procesar(ruta, salida, separacion):
    d = np.load(ruta)
    ev = ruta.stem
    modelo = inferencia.modelo_de_evento(ev)
    s = preparar(d)
    t_ini_sig = {k: float(d[f"t_inicio_{k}"]) for k in FS}
    inicio, fin = float(d["inicio_utc"]), float(d["fin_utc"])
    desde = max(t_ini_sig.values())
    hasta = min(t_ini_sig[k] + len(s[k]) / FS[k] for k in FS)

    ventanas = []
    t = desde
    while t + VENT <= hasta:
        v = {}
        for k in FS:
            a = int(round((t - t_ini_sig[k]) * FS[k]))
            v[k] = s[k][a:a + VENT * FS[k]]
        r = inferencia.predecir(v, modelo=modelo)
        ventanas.append((t, r["crisis"], r["confianza"]))
        t += PASO

    grupos = detecciones([c for _, c, _ in ventanas], separacion)
    t_boot = float(d["ventana_desde_utc"]) - 60
    def ms(utc):
        return int(round((utc - t_boot) * 1000))

    def es_ictal(t):                                        # misma regla de etiqueta que las ventanas
        return inicio <= t + VENT / 2 <= fin

    lineas, falsas = [], 0
    for n_det, (a, b) in enumerate(grupos):
        t_a, t_b = ventanas[a][0], ventanas[b][0] + VENT
        conf = max(c for _, _, c in ventanas[a:b + 1])
        uid = ble.uuid_v4_de(f"wearable-fbtcs/modelo/{d['sesion']}/{ev}/{n_det}")
        lineas.append({"t_ms": ms(ventanas[a][0] + VENT), "car": "EVENTO",
                       "hex": ble.evento(uid, BOOT_ID, ms(t_a), 0, ventanas[a][2], 0).hex()})
        lineas.append({"t_ms": ms(t_b), "car": "EVENTO",
                       "hex": ble.evento(uid, BOOT_ID, ms(t_a), ms(t_b), conf, 1).hex()})
        if not es_ictal(t_a):                               # la alarma empezó fuera de la crisis
            falsas += 1
    primera = next((t for t, c, _ in ventanas if c and es_ictal(t)), None)

    cab = {"tipo": "cabecera", "id_evento": ev, "sesion": str(d["sesion"]), "modo": "modelo",
           "modelo": "modelo por sesión (sin la sesión de este evento)", "boot_id": BOOT_ID, "epoch_utc_boot": t_boot,
           "contrato": "BLE v0.1 (propuesta del 29-nov-2026)"}
    with open(salida / f"{ev}.jsonl", "w", encoding="utf-8") as f:
        f.write(json.dumps(cab, ensure_ascii=False) + "\n")
        for l in sorted(lineas, key=lambda x: x["t_ms"]):
            f.write(json.dumps(l) + "\n")
    with open(salida / f"{ev}_ventanas.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["t_ini_utc", "s_desde_inicio_etiquetado", "crisis", "confianza", "etiqueta_ictal"])
        for t, c, conf in ventanas:
            ictal = inicio <= t + VENT / 2 <= fin            # misma regla de etiqueta que las ventanas
            w.writerow([f"{t:.1f}", f"{t - inicio:.1f}", int(c), conf, int(ictal)])

    ictales = [(c, conf) for t, c, conf in ventanas if es_ictal(t)]
    fuera = [c for t, c, _ in ventanas if not es_ictal(t)]
    fuera_h = len(fuera) * PASO / 3600
    return {
        "id_evento": ev,
        "evaluable": "sí" if usar_eda_de(ruta) else "sí (solo ACC+BVP)",
        "ventanas_ictales": len(ictales),
        "detectada": "sí" if primera is not None else "no",
        "retraso_s": round(primera + VENT - inicio, 1) if primera is not None else "",
        "sensibilidad_ventanas_%": round(100 * sum(c for c, _ in ictales) / len(ictales)) if ictales else "",
        "confianza_max_ictal": max(conf for _, conf in ictales) if ictales else "",
        "falsas_alarmas": falsas,
        "falsas_por_hora": round(falsas / fuera_h, 1) if fuera_h > 0 else "",
        "ventanas_crisis_fuera_%": round(100 * sum(fuera) / len(fuera)) if fuera else "",
    }


def comparar_muestras(recortes, ruta_muestras):
    """Compara las ventanas preparadas desde los recortes con las de muestras_mayo.npz."""
    m = np.load(ruta_muestras)
    meta = list(csv.DictReader(open(Path(ruta_muestras).with_suffix(".csv"), encoding="utf-8")))
    for j, fila in enumerate(meta):
        for ruta in sorted(Path(recortes).glob("E*.npz")):
            d = np.load(ruta)
            t = float(fila["t_ini_utc"])
            t0 = {k: float(d[f"t_inicio_{k}"]) for k in FS}
            if str(d["sesion"]) != fila["sesion"] or t < max(t0.values()):
                continue
            s = preparar(d)
            fin_rec = min(t0[k] + len(s[k]) / FS[k] for k in FS)
            if t + VENT > fin_rec:
                continue
            p_mod = {}
            texto = []
            for k in FS:
                a = int(round((t - t0[k]) * FS[k]))
                v = s[k][a:a + VENT * FS[k]]
                p_mod[k] = v
                ref = m[k][j]
                texto.append(f"{k}: dif. máx {np.max(np.abs(v - ref)):.4f}")
            r_rec = inferencia.predecir(p_mod)["confianza"]
            r_ref = inferencia.predecir({k: m[k][j] for k in FS})["confianza"]
            print(f"fila {fila['fila_original']} ({fila['id_evento'] or 'interictal'}, recorte {ruta.stem}): "
                  + "; ".join(texto) + f" | confianza recorte {r_rec} vs ventana {r_ref}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--recortes", default="recortes")
    ap.add_argument("--salida", default="reproduccion_modelo")
    ap.add_argument("--separacion", type=int, default=1,
                    help="ventanas sin crisis permitidas dentro de una misma detección")
    ap.add_argument("--comparar-muestras", metavar="NPZ",
                    help="compara con datos/muestras/muestras_mayo.npz en vez de reproducir")
    a = ap.parse_args()
    if a.comparar_muestras:
        comparar_muestras(a.recortes, a.comparar_muestras)
        return
    salida = Path(a.salida)
    salida.mkdir(exist_ok=True)
    filas = [procesar(r, salida, a.separacion) for r in sorted(Path(a.recortes).glob("E*.npz"))]
    with open(salida / "resumen.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(filas[0]))
        w.writeheader()
        w.writerows(filas)
    cols = list(filas[0])
    print(" | ".join(cols))
    for fila in filas:
        print(" | ".join(str(fila[c]) for c in cols))
    print("Cada evento usa el modelo entrenado sin su sesión "
          "(modelo/exportado/demo_modelos_por_evento.csv).")


if __name__ == "__main__":
    main()
