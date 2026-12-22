"""Reconstruye qué ventanas quedaron en entrenamiento y en prueba del modelo v1.

etapa_prueba.py balanceó y dividió las ventanas pero no guardó cuáles eran.
Este script repite EXACTAMENTE ese balanceo y esa división (random_state=42),
conservando la posición original de cada ventana, y comprueba que el modelo
exportado da el mismo resultado de prueba que tu informe. Si no coincide, no
escribe nada: significaría que las ventanas no son las mismas.

Uso (PowerShell, desde la carpeta modelo/entrenamiento del repo):
    python reproducir_division_prueba.py --datos "C:\\Users\\Joseph\\Desktop\\WEARABLE_DATASET"

Opcional: agrega --falsas-alarmas para medir las falsas alarmas con TODAS las
ventanas normales que el modelo no usó para entrenar (tarda unos minutos).
"""
import argparse
import json
import sys
from pathlib import Path

import joblib
import numpy as np
import pandas as pd
from sklearn.metrics import confusion_matrix
from sklearn.model_selection import train_test_split

RAIZ_MODELO = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RAIZ_MODELO))
from inferencia import caracteristicas_lote  # noqa: E402

# Matriz de confusión del informe: [[11, 2], [0, 15]] -> tn, fp, fn, tp
ESPERADO_POR_DEFECTO = "11,2,0,15"


def cargar_datos(carpeta: Path):
    """Lee acc, bvp, eda y y desde los .npy sueltos o desde ventanas.npz."""
    if (carpeta / "acc.npy").exists():
        return tuple(np.load(carpeta / f"{n}.npy") for n in ("acc", "bvp", "eda", "y"))
    npz = carpeta / "ventanas.npz"
    if not npz.exists():
        sys.exit(f"No encuentro acc.npy ni ventanas.npz en {carpeta}")
    z = np.load(npz)
    faltan = [n for n in ("acc", "bvp", "eda", "y") if n not in z.files]
    if faltan:
        sys.exit(f"ventanas.npz no tiene {faltan}. Claves que sí tiene: {z.files}")
    return tuple(z[n] for n in ("acc", "bvp", "eda", "y"))


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--datos", required=True, type=Path, help="carpeta con acc.npy... o ventanas.npz")
    p.add_argument("--modelo", type=Path, default=RAIZ_MODELO / "exportado" / "modelo-v1.joblib")
    p.add_argument("--salida", type=Path, default=RAIZ_MODELO / "exportado")
    p.add_argument("--esperado", default=ESPERADO_POR_DEFECTO, help="tn,fp,fn,tp del informe")
    p.add_argument("--falsas-alarmas", action="store_true")
    args = p.parse_args()

    print("1. Cargando ventanas...")
    acc, bvp, eda, y = cargar_datos(args.datos)
    y = np.squeeze(y).astype(int)
    print(f"   {len(y)} ventanas: {int((y == 1).sum())} de crisis y {int((y == 0).sum())} normales")

    print("2. Repitiendo el balanceo y la división 80/20 (random_state=42)...")
    df = pd.DataFrame({"indice": np.arange(len(y)), "Crisis": y})
    crisis = df[df["Crisis"] == 1]
    normal = df[df["Crisis"] == 0]
    normal_reducido = normal.sample(n=len(crisis), random_state=42)
    balanceado = (
        pd.concat([crisis, normal_reducido]).sample(frac=1, random_state=42).reset_index(drop=True)
    )
    idx_entrenamiento, idx_prueba = train_test_split(
        balanceado["indice"].to_numpy(), test_size=0.20, random_state=42
    )
    print(f"   entrenamiento: {len(idx_entrenamiento)} ventanas, prueba: {len(idx_prueba)} ventanas")

    print("3. Comprobando que el modelo exportado da el mismo resultado de prueba...")
    modelo = joblib.load(args.modelo)
    x_prueba = caracteristicas_lote(acc[idx_prueba], bvp[idx_prueba], eda[idx_prueba])
    cm = confusion_matrix(y[idx_prueba], modelo.predict(x_prueba), labels=[0, 1])
    obtenida = tuple(int(v) for v in cm.ravel())
    esperada = tuple(int(v) for v in args.esperado.split(","))
    print(f"   obtenida {obtenida} (tn, fp, fn, tp), esperada {esperada}")
    if obtenida != esperada:
        sys.exit(
            "NO COINCIDE: estas ventanas no reproducen el resultado del informe. "
            "No escribo nada. Revisa que ventanas.npz sea el mismo archivo con que entrenaste."
        )
    print("   COINCIDE: la división quedó reconstruida.")

    args.salida.mkdir(parents=True, exist_ok=True)
    filas = [(int(i), int(y[i]), "entrenamiento") for i in sorted(idx_entrenamiento)]
    filas += [(int(i), int(y[i]), "prueba") for i in sorted(idx_prueba)]
    destino = args.salida / "division_v1.csv"
    pd.DataFrame(filas, columns=["indice_ventana", "etiqueta", "conjunto"]).to_csv(destino, index=False)
    print(f"4. Guardado {destino}")

    if args.falsas_alarmas:
        print("5. Midiendo falsas alarmas con todas las ventanas normales no usadas...")
        normales = np.where(y == 0)[0]
        normales = normales[~np.isin(normales, idx_entrenamiento)]
        falsas = 0
        for ini in range(0, len(normales), 20000):
            lote = normales[ini:ini + 20000]
            x = caracteristicas_lote(acc[lote], bvp[lote], eda[lote])
            falsas += int(modelo.predict(x).sum())
        resultado = {
            "ventanas_normales_evaluadas": int(len(normales)),
            "falsas_alarmas": falsas,
            "proporcion_falsas_alarmas": falsas / len(normales),
            "horas_si_ventanas_de_10s_sin_solape": len(normales) * 10 / 3600,
            "nota": "Las horas solo valen si las ventanas no se solapan; con solape son menos horas.",
        }
        ruta = args.salida / "falsas_alarmas_v1.json"
        ruta.write_text(json.dumps(resultado, indent=2, ensure_ascii=False), encoding="utf-8")
        print(json.dumps(resultado, indent=2, ensure_ascii=False))
        print(f"   Guardado {ruta}")


if __name__ == "__main__":
    main()
