"""Ventanas de 10 s (paso 5 s) de la magnitud del ACC del módulo EEG SD de SeizeIT2.
Uso (desde la carpeta de datos, después de descargar_mov.py): python ventanas_seizeit2.py
Salida: ventanas_seizeit2/ventanas_seizeit2.npz y meta.csv (fuera del repositorio).
y = 1 si la ventana se solapa (cualquier solape) con una crisis tónico-clónica."""
import glob
import os
import numpy as np
import pandas as pd
import mne
from scipy.signal import butter, filtfilt

RUTA = "seizeit2"
SALIDA = "ventanas_seizeit2"
FS = 25.0
VENT = 250      # 10 s a 25 Hz
PASO = 125      # 5 s
GUARDA = 120    # s alrededor de cualquier crisis
TC = ["sz_foc_f2b", "sz_gen_m_tonicClonic", "sz_uo_m_tonicClonic"]

os.makedirs(SALIDA, exist_ok=True)
b, a = butter(4, [0.5 / (FS / 2), 10 / (FS / 2)], btype="band")

sujetos = sorted(pd.read_csv(os.path.join(RUTA, "fbtc_candidatos.csv"))["sujeto"].unique())
sujetos = [s for s in sujetos if s not in ("sub-054", "sub-121")]

X, y, suj, run, t0 = [], [], [], [], []

for sub in sujetos:
    for mov in sorted(glob.glob(os.path.join(RUTA, sub, "ses-*", "mov", "*_mov.edf"))):
        ev_path = mov.replace(os.sep + "mov" + os.sep, os.sep + "eeg" + os.sep).replace("_mov.edf", "_events.tsv")

        raw = mne.io.read_raw_edf(mov, preload=True, verbose=False)
        idx = [i for i, n in enumerate(raw.ch_names) if "EEG SD" in n and "ACC" in n]
        if len(idx) != 3:
            print("Sin ACC del módulo EEG SD:", os.path.basename(mov))
            continue
        x = raw.get_data(picks=idx)
        mag = filtfilt(b, a, np.sqrt((x ** 2).sum(axis=0)))

        ev = pd.read_csv(ev_path, sep="\t")
        if abs(raw.times[-1] - ev["recordingDuration"].iloc[0]) > 60:
            print("AVISO duración distinta:", os.path.basename(mov))

        ini = ev["onset"].to_numpy(float)
        fin = ini + ev["duration"].to_numpy(float)
        tipo = ev["eventType"].astype(str).to_numpy()
        es_tc = np.isin(tipo, TC)
        es_sz = np.array([t.startswith("sz") for t in tipo])
        es_bck = tipo == "bckg"

        n_win = (len(mag) - VENT) // PASO + 1
        k_neg = 0
        for k in range(n_win):
            s = k * PASO
            ti = s / FS
            tf = ti + VENT / FS
            if np.any((ini < tf) & (fin > ti) & es_tc):
                lab = 1
            else:
                cerca = np.any((ini - GUARDA < tf) & (fin + GUARDA > ti) & es_sz)
                dentro = np.any((ini <= ti) & (fin >= tf) & es_bck)
                if not (dentro and not cerca):
                    continue
                lab = 0
                k_neg += 1
                if k_neg % 12 != 0:
                    continue
            X.append(mag[s:s + VENT])
            y.append(lab)
            suj.append(sub)
            run.append(os.path.basename(mov))
            t0.append(ti)

X = np.array(X, dtype=np.float32)
y = np.array(y)
np.savez_compressed(os.path.join(SALIDA, "ventanas_seizeit2.npz"),
                    acc=X, y=y, sujeto=np.array(suj), run=np.array(run), t_ini_s=np.array(t0))
meta = pd.DataFrame({"sujeto": suj, "run": run, "t_ini_s": t0, "y": y})
meta.to_csv(os.path.join(SALIDA, "meta.csv"), index=False)

print("Ventanas:", len(y), "| positivas:", int(y.sum()), "| negativas:", int(len(y) - y.sum()))
print("Sujetos:", meta["sujeto"].nunique())
print("Forma:", X.shape, "| magnitud media:", float(X.mean()))