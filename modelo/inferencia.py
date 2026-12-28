"""Detección de crisis con el modelo v1 (Random Forest).

Es la única función que usa el reproductor de ventanas:

    from inferencia import predecir
    resultado = predecir({"acc": acc, "bvp": bvp, "eda": eda})
    # -> {"crisis": True, "confianza": 87}

Formato de la ventana (el mismo del entrenamiento, ventanas de 10 s):
    acc: 320 x 3   (32 Hz, ejes x, y, z)
    bvp: 640       (64 Hz)
    eda: 40        (4 Hz)
Las tres señales son obligatorias y deben estar en las unidades del dataset
de entrenamiento. Si el reproductor trabaja en el formato de la pulsera
(50 Hz, cuentas, mV), debe convertir la ventana ANTES de llamar a predecir().
"""
from __future__ import annotations

from pathlib import Path

import csv

import joblib
import numpy as np
import pandas as pd
from scipy.fft import fft

RUTA_MODELO = Path(__file__).resolve().parent / "exportado" / "modelo-v1.joblib"
RUTA_DEMO = Path(__file__).resolve().parent / "exportado" / "demo_modelos_por_evento.csv"

# El modelo dice "crisis" cuando su probabilidad es mayor que este umbral
# (igual que model.predict). La confianza es esa probabilidad de 0 a 100.
UMBRAL = 0.5

COLUMNAS = [
    "ACC_mean", "ACC_std", "ACC_energia",
    "BVP_mean", "BVP_std", "BVP_energia",
    "EDA_mean", "EDA_std", "EDA_energia",
]

FORMAS = {"acc": (320, 3), "bvp": (640,), "eda": (40,)}

_modelo = None
_modelos_demo = {}


def cargar_modelo():
    """Carga el modelo una sola vez."""
    global _modelo
    if _modelo is None:
        _modelo = joblib.load(RUTA_MODELO)
    return _modelo


def _extraer(matriz, eje):
    # Idéntico al de etapa_prueba.py. Ojo: "energia" es el máximo de |FFT|,
    # que incluye el componente de frecuencia cero (media x n).
    media = np.mean(matriz, axis=eje)
    std = np.std(matriz, axis=eje)
    fft_vals = np.abs(fft(matriz, axis=eje))
    energia_max = np.max(fft_vals, axis=eje)
    return media, std, energia_max


def caracteristicas_lote(acc, bvp, eda) -> pd.DataFrame:
    """Calcula las 9 características de N ventanas (mismo cálculo del entrenamiento).

    acc: (N, 320, 3), bvp: (N, 640), eda: (N, 40).
    """
    acc_mean_raw, acc_std_raw, acc_eng_raw = _extraer(acc, 1)
    acc_mean = np.mean(acc_mean_raw, axis=1)
    acc_std = np.mean(acc_std_raw, axis=1)
    acc_eng = np.mean(acc_eng_raw, axis=1)

    bvp_mean, bvp_std, bvp_eng = _extraer(bvp, 1)
    eda_mean, eda_std, eda_eng = _extraer(eda, 1)

    return pd.DataFrame(
        {
            "ACC_mean": acc_mean, "ACC_std": acc_std, "ACC_energia": acc_eng,
            "BVP_mean": bvp_mean, "BVP_std": bvp_std, "BVP_energia": bvp_eng,
            "EDA_mean": eda_mean, "EDA_std": eda_std, "EDA_energia": eda_eng,
        },
        columns=COLUMNAS,
    )


def _validar(ventana, necesarias) -> dict:
    senales = {}
    for nombre in necesarias:
        forma = FORMAS[nombre]
        valor = ventana.get(nombre)
        if valor is None:
            raise ValueError(f"Falta la señal {nombre.upper()}: este modelo la necesita.")
        arreglo = np.asarray(valor, dtype=float)
        if arreglo.shape != forma:
            raise ValueError(
                f"La señal {nombre.upper()} debe tener forma {forma}, llegó {arreglo.shape}."
            )
        if not np.isfinite(arreglo).all():
            raise ValueError(f"La señal {nombre.upper()} tiene valores vacíos o infinitos.")
        senales[nombre] = arreglo
    return senales


def predecir(ventana, umbral: float = UMBRAL, modelo=None) -> dict:
    """Recibe una ventana y devuelve {"crisis": bool, "confianza": int de 0 a 100}.

    Con el modelo v1 (por defecto) hacen falta ACC, BVP y EDA. Si se pasa un modelo
    entrenado sin EDA (variante para ventanas sin EDA útil), la EDA no es obligatoria.
    """
    modelo = modelo if modelo is not None else cargar_modelo()
    columnas = list(modelo.feature_names_in_)
    necesarias = ["acc", "bvp"] + (["eda"] if any(c.startswith("EDA") for c in columnas) else [])
    s = _validar(ventana, necesarias)
    eda = s["eda"][None] if "eda" in s else np.zeros((1, FORMAS["eda"][0]))
    x = caracteristicas_lote(s["acc"][None], s["bvp"][None], eda)[columnas]
    probabilidad = float(modelo.predict_proba(x)[0, 1])
    return {"crisis": probabilidad > umbral, "confianza": int(round(probabilidad * 100))}


def modelo_de_evento(id_evento: str):
    """Modelo que la demo debe usar para un evento (E01, E09, E10 o E12).

    Cada evento se prueba con un modelo que NUNCA vio su sesión durante el
    entrenamiento (ver exportado/demo_modelos_por_evento.csv). No uses el modelo v1
    para la demo: se entrenó con ventanas de estas mismas crisis.
    Para E12 devuelve el modelo solo ACC+BVP, porque esa sesión no tiene EDA útil.
    """
    with open(RUTA_DEMO, encoding="utf-8", newline="") as f:
        filas = {fila["id_evento"]: fila for fila in csv.DictReader(f)}
    if id_evento not in filas:
        raise KeyError(
            f"Sin modelo de demo para {id_evento!r}. Eventos con modelo: {sorted(filas)}"
        )
    ruta = RUTA_DEMO.parent / filas[id_evento]["modelo"]
    if ruta not in _modelos_demo:  # eventos de una misma sesión comparten modelo
        _modelos_demo[ruta] = joblib.load(ruta)
    return _modelos_demo[ruta]
