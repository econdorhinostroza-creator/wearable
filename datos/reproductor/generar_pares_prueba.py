"""Genera los pares de prueba pares_prueba/<nombre>.bin + <nombre>.sub.json, con señales SINTÉTICAS
(no vienen de ningún paciente ni de los recortes de Mayo: se pueden subir al repo público).

Sirven para que la app (Dart) pruebe su submuestreo contra la referencia en Python
(senales_sub.py): decodificar el .bin, submuestrear y comparar con el .sub.json de al lado.
Formato de los dos archivos: docs/senales-storage.md.

Dos pares:
  par 1: 60 s, con las seis señales (ACC, PPG y EDA). Una "convulsión" de 4 Hz entre los 15 y los 45 s.
         Los primeros 15 s van como búfer previo (origen 2) y el resto como señal en vivo (origen 0).
  par 2: 60 s, boot_id distinto, sin EDA (eda_mv = 0: "canal no disponible") y con un hueco de 5 s
         (se perdieron paquetes): las cubetas sin muestras salen en null.

El nombre sigue la convención de una crisis real: <uuid del EVENTO>_<t_desde_ms>_<t_hasta_ms>.

Uso (desde cualquier carpeta):
    python datos/reproductor/generar_pares_prueba.py
"""
import json
import math
import random
import uuid
from pathlib import Path

import ble
import senales_sub

CARPETA = Path(__file__).resolve().parent / "pares_prueba"
PACIENTE = "P-007"
T0 = 120_000                 # ms: primera muestra, en el reloj de la pulsera
DURACION_S = 60
INICIO_CRISIS_S = 15         # la detección ocurre a los 15 s de la ventana


def eda_mv(g_us):
    """EDA en mV para g_us microsiemens (inversa de senales_sub.eda_mv_a_us, R4 = R13 = 100 kΩ)."""
    x = 0.1 * g_us
    return round(500 + 500 * x / (1 + x))


def muestra(k, rng, con_eda):
    t = k / 50
    conv = INICIO_CRISIS_S <= t < 45
    a = 380 if conv else 0                                   # amplitud de la "convulsión" en cuentas
    f = 2 * math.pi * 4 * t
    ax = round(rng.gauss(0, 8) + a * math.sin(f))
    ay = round(rng.gauss(0, 8) + a * math.sin(f + 1.1))
    az = round(256 + rng.gauss(0, 8) + a * math.sin(f + 2.2))   # 256 cuentas = 1 g en reposo
    pulso = math.sin(2 * math.pi * (1.2 + (0.5 if conv else 0)) * t)
    ir = round(120_000 + 3_000 * pulso + rng.gauss(0, 150))      # 18 bits como máximo: < 262 143
    rojo = round(100_000 + 2_400 * pulso + rng.gauss(0, 150))
    eda = eda_mv(2 + 0.08 * t + (3 if conv else 0)) if con_eda else 0
    return ax, ay, az, rojo, ir, eda


def paquetes(boot_id, con_eda, hueco_s, semilla):
    rng = random.Random(semilla)
    n = DURACION_S * 50
    ks = [k for k in range(n) if not (hueco_s and hueco_s[0] <= k / 50 < hueco_s[1])]
    n_pkt = ble.n_por_paquete()
    salida, seq, i = [], 0, 0
    while i < len(ks):
        # un paquete solo agrupa muestras consecutivas (sin saltar el hueco)
        j = i + 1
        while j < len(ks) and j - i < n_pkt and ks[j] == ks[j - 1] + 1:
            j += 1
        origen = 2 if ks[i] / 50 < INICIO_CRISIS_S else 0
        salida.append(ble.cruda(origen, seq, boot_id, T0 + ks[i] * ble.PERIODO_MS,
                                [muestra(k, rng, con_eda) for k in ks[i:j]]))
        seq += 1
        i = j
    return salida


def generar(nombre_par, boot_id, con_eda, hueco_s, semilla):
    datos = b"".join(paquetes(boot_id, con_eda, hueco_s, semilla))
    pq = ble.decodificar_archivo(datos)
    muestras = senales_sub.muestras_de_paquetes(pq, boot_id=boot_id)
    uid = str(uuid.UUID(bytes=ble.uuid_v4_de(nombre_par)))
    t_inicio_crisis = T0 + INICIO_CRISIS_S * 1000
    sub = senales_sub.submuestrear(muestras, PACIENTE, uid, t_inicio_crisis)
    nombre = f"{uid}_{sub['t_desde_ms']}_{sub['t_hasta_ms']}"
    (CARPETA / f"{nombre}.bin").write_bytes(datos)
    (CARPETA / f"{nombre}.sub.json").write_text(json.dumps(sub, separators=(",", ":")), encoding="utf-8")
    print(f"{nombre}: .bin {len(datos) / 1024:.0f} KB, .sub.json "
          f"{(CARPETA / (nombre + '.sub.json')).stat().st_size / 1024:.0f} KB, boot_id {boot_id}")


def main():
    CARPETA.mkdir(exist_ok=True)
    for f in CARPETA.glob("*"):
        f.unlink()
    generar("par-prueba-1", boot_id=1, con_eda=True, hueco_s=None, semilla=1)
    generar("par-prueba-2", boot_id=2, con_eda=False, hueco_s=(20, 25), semilla=2)


if __name__ == "__main__":
    main()
