"""Valida el modelo dejando fuera una SESIÓN completa a la vez (propuesta de Elizabeth).

Pliegues: una sesión que contiene eventos ictales (p. ej. E01 / E09+E10 / E12).
  - PRUEBA: todas las ventanas de esa sesión, ictales e interictales, con su
    proporción real. Así no hay fuga por ventanas solapadas ni por cercanía en el tiempo.
  - ENTRENAMIENTO: ventanas de las demás sesiones, con el mismo balanceo por
    submuestreo y la misma configuración del modelo v1 (100 árboles, profundidad 12).

Dos variantes:
  - completo: ACC + BVP + EDA. Se excluyen las sesiones sin EDA útil (E12) del
    entrenamiento, y ese pliegue no se evalúa (la EDA es cero).
  - sin_EDA: solo ACC + BVP. Sirve para todos los pliegues, incluido E12.

Mide por evento la sensibilidad (ventanas ictales detectadas y si el evento se
detectó en al menos una ventana) y las falsas alarmas sobre las ventanas normales reales.
Todos los eventos parecen ser de un mismo paciente: no demuestra generalización.

Uso (PowerShell, desde modelo/entrenamiento):
    python validacion_por_sesion.py --datos "<carpeta con ventanas.npz>" --meta "<ruta a meta.csv>"
"""
import argparse
import sys
from pathlib import Path

import joblib
import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestClassifier

RAIZ_MODELO = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RAIZ_MODELO))
from inferencia import COLUMNAS, caracteristicas_lote  # noqa: E402

COLUMNAS_SIN_EDA = [c for c in COLUMNAS if not c.startswith("EDA")]
LOTE = 20000
NECESARIAS = ["y", "id_evento", "sesion"]


def predecir_en_lotes(modelo, cols, acc, bvp, eda, indices):
    salida = []
    for ini in range(0, len(indices), LOTE):
        i = indices[ini:ini + LOTE]
        salida.append(modelo.predict(caracteristicas_lote(acc[i], bvp[i], eda[i])[cols]))
    return np.concatenate(salida) if salida else np.array([], dtype=int)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--datos", required=True, type=Path)
    p.add_argument("--meta", required=True, type=Path)
    p.add_argument("--salida", type=Path, default=RAIZ_MODELO / "exportado")
    p.add_argument("--sesiones-sin-eda", default="", help="lista separada por comas (opcional)")
    p.add_argument("--guardar-modelos", action="store_true")
    args = p.parse_args()

    z = np.load(args.datos / "ventanas.npz")
    acc, bvp, eda, y = z["acc"], z["bvp"], z["eda"], np.squeeze(z["y"]).astype(int)
    meta = pd.read_csv(args.meta, encoding="utf-8-sig")
    faltan = [c for c in NECESARIAS if c not in meta.columns]
    if faltan:
        sys.exit(f"meta.csv no tiene {faltan}. Columnas que sí tiene: {list(meta.columns)}")
    if len(meta) != len(y) or not np.array_equal(meta["y"].to_numpy().astype(int), y):
        sys.exit("meta.csv NO encaja con ventanas.npz (largo o etiquetas distintas). No sigo.")
    sesion = meta["sesion"].astype(str)
    print(f"{len(y)} ventanas; {int((y == 1).sum())} ictales")

    eda_cero = (eda == 0).mean(axis=1)
    mediana = pd.Series(eda_cero).groupby(sesion.to_numpy()).median()
    if args.sesiones_sin_eda:
        sin_eda = set(args.sesiones_sin_eda.split(","))
    else:
        sin_eda = set(mediana.index[mediana >= 0.5])
    print("Sesiones sin EDA útil:", sorted(sin_eda) or "ninguna (usa --sesiones-sin-eda para indicarlas)")
    eda_std = pd.Series(eda.std(axis=1)).groupby(sesion.to_numpy()).median()
    for ses in sorted(sesion[y == 1].unique()):
        print(f"  sesión {ses}: EDA mediana de ceros {mediana[ses]:.2f}, desviación mediana {eda_std[ses]:.4f}")

    args.salida.mkdir(parents=True, exist_ok=True)
    filas = []
    division = []
    for ses in sorted(sesion[y == 1].unique()):
        en_ses = (sesion == ses).to_numpy()
        eventos = sorted(meta.loc[en_ses & (y == 1), "id_evento"].dropna().astype(str).unique())
        pliegue = "+".join(eventos)
        ict_test = np.where(en_ses & (y == 1))[0]
        norm_test = np.where(en_ses & (y == 0))[0]
        print(f"\nPliegue {pliegue} (sesión {ses}): {len(ict_test)} ictales, {len(norm_test)} normales")
        prueba = np.sort(np.concatenate([ict_test, norm_test]))
        division.append(pd.DataFrame({
            "indice_ventana": prueba, "etiqueta": y[prueba],
            "id_evento": meta.loc[prueba, "id_evento"].fillna("").astype(str).to_numpy(),
            "sesion": ses, "pliegue": pliegue,
        }))

        for variante, cols in (("completo", COLUMNAS), ("sin_EDA", COLUMNAS_SIN_EDA)):
            if variante == "completo" and ses in sin_eda:
                print(f"  {variante}: se omite (esta sesión no tiene EDA útil)")
                continue
            excluidas = sin_eda if variante == "completo" else set()
            pool = np.where(~en_ses & ~sesion.isin(excluidas).to_numpy())[0]
            ict_ent = pool[y[pool] == 1]
            norm_ent = pool[y[pool] == 0]
            if len(ict_ent) == 0 or len(norm_ent) < len(ict_ent):
                print(f"  {variante}: faltan ventanas para entrenar; se omite")
                continue
            rng = np.random.RandomState(42)
            idx_ent = np.concatenate([ict_ent, rng.choice(norm_ent, len(ict_ent), replace=False)])
            modelo = RandomForestClassifier(n_estimators=100, max_depth=12, random_state=42)
            modelo.fit(caracteristicas_lote(acc[idx_ent], bvp[idx_ent], eda[idx_ent])[cols], y[idx_ent])

            pred_ict = predecir_en_lotes(modelo, cols, acc, bvp, eda, ict_test)
            pred_norm = predecir_en_lotes(modelo, cols, acc, bvp, eda, norm_test)
            ev_ict = meta.loc[ict_test, "id_evento"].astype(str).to_numpy()
            for ev in eventos:
                d = pred_ict[ev_ict == ev]
                filas.append({
                    "variante": variante, "pliegue": pliegue, "evento": ev,
                    "ictales_prueba": len(d), "detectadas": int(d.sum()),
                    "sensibilidad": round(float(d.mean()), 3),
                    "evento_detectado": bool(d.sum() > 0),
                    "normales_prueba": len(norm_test), "falsas_alarmas": int(pred_norm.sum()),
                    "proporcion_falsas": round(float(pred_norm.mean()), 4),
                    "horas_aprox_si_10s_sin_solape": round(len(norm_test) * 10 / 3600, 1),
                    "ictales_entrenamiento": len(ict_ent),
                })
                print(f"  {variante} {ev}: {int(d.sum())}/{len(d)} ventanas ictales; "
                      f"falsas alarmas {int(pred_norm.sum())}/{len(norm_test)}")
            if args.guardar_modelos:
                carpeta = args.salida / "por_sesion"
                carpeta.mkdir(exist_ok=True)
                joblib.dump(modelo, carpeta / f"modelo-{variante}-sin-{pliegue}.joblib")

    tabla = pd.DataFrame(filas)
    destino = args.salida / "validacion_por_sesion_v1.csv"
    tabla.to_csv(destino, index=False)
    pd.concat(division).to_csv(args.salida / "division_por_sesion_v1.csv", index=False)

    lineas = [
        "# Validación por sesión (modelo v1)", "",
        "Cada pliegue deja fuera una sesión completa. Las falsas alarmas se miden sobre todas "
        "las ventanas normales de esa sesión. Las falsas por hora suponen que el detector evalúa una ventana cada 10 s (proporción de ventanas normales marcadas × 360; el doble si evalúa cada 5 s). Las ventanas normales de la base están muestreadas una por minuto, así que las horas no son horas continuas de registro.", "",
        "| Variante | Pliegue | Evento | Ictales detectadas | Falsas alarmas | Horas equivalentes | Falsas por hora aprox. |",
        "|---|---|---|---|---|---|---|",
    ]
    for f in filas:
        lineas.append(
            f"| {f['variante']} | {f['pliegue']} | {f['evento']} | "
            f"{f['detectadas']}/{f['ictales_prueba']} ({f['sensibilidad'] * 100:.0f} %) | "
            f"{f['falsas_alarmas']}/{f['normales_prueba']} ({f['proporcion_falsas'] * 100:.1f} %) | "
            f"{f['horas_aprox_si_10s_sin_solape']} | "
            f"{f['falsas_alarmas'] / f['horas_aprox_si_10s_sin_solape']:.0f} |"
        )
    (args.salida / "validacion_por_sesion_v1.md").write_text("\n".join(lineas) + "\n", encoding="utf-8")
    print("\n" + tabla.to_string(index=False))
    print(f"\nGuardados: {destino.name}, validacion_por_sesion_v1.md y division_por_sesion_v1.csv en {args.salida}")


if __name__ == "__main__":
    main()
