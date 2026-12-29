"""Versión submuestreada de la señal de una crisis, para graficarla en la web (E3.1 / J4).

La señal completa (.bin) son los paquetes CRUDA del contrato BLE v0.1: 50 Hz durante 18 minutos
son ~54 000 muestras por canal, demasiado para dibujarlas en el navegador. Esta versión
(.sub.json) divide el tiempo en BUCKETS cubetas iguales y guarda, de cada canal, el mínimo y el
máximo de cada cubeta: 1000 mínimos + 1000 máximos = 2000 puntos por canal. Así no se pierden
los picos (un submuestreo "uno de cada N" los perdería) y la gráfica se dibuja como una banda
entre el mínimo y el máximo. Formato completo: docs/senales-storage.md.
"""
import math

import ble

BUCKETS = 1000
G_POR_CUENTA = 0.0039          # ADXL345: 3,9 mg por cuenta
CANALES = ["acc_x_g", "acc_y_g", "acc_z_g", "acc_mag_g", "ppg_ir", "eda_us"]
UNIDADES = {
    "acc_x_g": "g", "acc_y_g": "g", "acc_z_g": "g", "acc_mag_g": "g (magnitud del vector)",
    "ppg_ir": "cuentas crudas del canal infrarrojo (el paquete usa 24 bits; el MAX30102 entrega 18, maximo 262143)",
    "eda_us": "microsiemens (µS)",
}


def eda_mv_a_us(v):
    """EDA de la pulsera (mV) a µS, o None si no hay dato. Inversa de la fórmula del convertidor:
    eda_mV = 500 + 500·x/(1 + x), con x = 0,1·G[µS] (R4 = R13 = 100 kΩ)."""
    if v == 0:
        return None
    r = (v - 500) / 500
    if not 0 <= r < 1:
        return None
    return 10 * r / (1 - r)


def muestras_de_paquetes(paquetes, boot_id=None):
    """paquetes: mensajes CRUDA ya decodificados con ble.decodificar (o ble.decodificar_archivo).
    Devuelve una lista ordenada de (t_ms, ax, ay, az, ir, eda_mv), sin tiempos repetidos (si el
    búfer y la señal en vivo se solapan, se queda la primera muestra).

    t_ms es el reloj de la pulsera desde su arranque: si la pulsera se reinicia, el reloj vuelve a
    cero y dos arranques no se pueden mezclar. Si los paquetes traen más de un boot_id y no se
    indica cuál, falla; con boot_id se queda solo con ese arranque (el de la crisis)."""
    ids = sorted({p["boot_id"] for p in paquetes})
    if boot_id is None:
        if len(ids) > 1:
            raise ValueError(f"los paquetes mezclan arranques de la pulsera (boot_id {ids}): indica boot_id")
    else:
        paquetes = [p for p in paquetes if p["boot_id"] == boot_id]
        if not paquetes:
            raise ValueError(f"ningun paquete con boot_id {boot_id} (hay {ids})")
    por_t = {}
    for p in paquetes:
        for k, (ax, ay, az, _red, ir, eda) in enumerate(p["muestras"]):
            t = p["t0"] + k * ble.PERIODO_MS
            por_t.setdefault(t, (t, ax, ay, az, ir, eda))
    return [por_t[t] for t in sorted(por_t)]


def submuestrear(muestras, paciente, id_evento, t_ms_inicio_crisis, buckets=BUCKETS):
    """Devuelve el diccionario que se guarda como .sub.json."""
    if not muestras:
        raise ValueError("no hay muestras")
    t_desde = muestras[0][0]
    t_hasta = muestras[-1][0]
    ancho = (t_hasta - t_desde + ble.PERIODO_MS) / buckets      # ms por cubeta
    minimos = {c: [None] * buckets for c in CANALES}
    maximos = {c: [None] * buckets for c in CANALES}
    for t, ax, ay, az, ir, eda_mv in muestras:
        i = min(buckets - 1, int((t - t_desde) / ancho))
        gx, gy, gz = ax * G_POR_CUENTA, ay * G_POR_CUENTA, az * G_POR_CUENTA
        valores = {"acc_x_g": gx, "acc_y_g": gy, "acc_z_g": gz,
                   "acc_mag_g": math.sqrt(gx * gx + gy * gy + gz * gz),
                   "ppg_ir": ir, "eda_us": eda_mv_a_us(eda_mv)}
        for c, v in valores.items():
            if v is None:
                continue
            if minimos[c][i] is None or v < minimos[c][i]:
                minimos[c][i] = v
            if maximos[c][i] is None or v > maximos[c][i]:
                maximos[c][i] = v

    def redondear(lista, c):
        dec = 0 if c == "ppg_ir" else (3 if c == "eda_us" else 4)
        return [None if v is None else (int(v) if dec == 0 else round(v, dec)) for v in lista]

    return {
        "version": 1,
        "formato": "min_max_por_cubeta",
        "paciente": paciente,
        "id_evento": id_evento,
        "t_ms_inicio_crisis": t_ms_inicio_crisis,
        "t_desde_ms": t_desde,
        "t_hasta_ms": t_hasta,
        "cubetas": buckets,
        "puntos_por_canal": 2 * buckets,
        "t_ms": [round(t_desde + i * ancho) for i in range(buckets)],
        "unidades": UNIDADES,
        "canales": {c: {"min": redondear(minimos[c], c), "max": redondear(maximos[c], c)} for c in CANALES},
    }


def cubetas_por_segundo(sub):
    """Valor de frecuencia_hz para la fila de senales de la versión submuestreada."""
    duracion_s = (sub["t_hasta_ms"] - sub["t_desde_ms"] + ble.PERIODO_MS) / 1000
    return round(sub["cubetas"] / duracion_s, 4)
