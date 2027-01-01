"""Pruebas de la versión submuestreada de las señales (senales_sub.py), de ble.decodificar_archivo y
de los pares de prueba sintéticos (pares_prueba/). Correr con:  python -m pytest datos/reproductor
"""
import json
import re
from pathlib import Path

import pytest

import ble
import senales_sub

PARES = sorted((Path(__file__).resolve().parent / "pares_prueba").glob("*.sub.json"))
# Misma regla que la política de subida de Storage (migración 20261227180000)
NOMBRE_VALIDO = re.compile(r"^[A-Za-z0-9_-]+\.(bin|sub\.json)$")


def muestras_planas(n, t0=0, boot_id=1, eda=520):
    """n muestras de reposo (1 g en z) como paquetes CRUDA ya decodificados (de 16 muestras cada uno)."""
    por_paquete = ble.n_por_paquete()
    crudos = [ble.cruda(0, i, boot_id, t0 + k * ble.PERIODO_MS,
                        [(0, 0, 256, 100_000, 120_000, eda)] * min(por_paquete, n - k))
              for i, k in enumerate(range(0, n, por_paquete))]
    return [ble.decodificar(b) for b in crudos]


def test_decodificar_archivo_ida_y_vuelta():
    m1 = [(1, 2, 3, 4, 5, 6)] * 3
    m2 = [(-1, -2, -3, 40, 50, 60)] * 2
    datos = ble.cruda(2, 0, 1, 0, m1) + ble.cruda(0, 1, 1, 60, m2)
    paq = ble.decodificar_archivo(datos)
    assert [p["n"] for p in paq] == [3, 2]
    assert paq[0]["muestras"] == m1 and paq[1]["muestras"] == m2
    assert [p["origen"] for p in paq] == [2, 0]


def test_decodificar_archivo_truncado_o_con_otro_mensaje():
    datos = ble.cruda(0, 0, 1, 0, [(0, 0, 256, 1, 1, 1)] * 4)
    with pytest.raises(ValueError, match="truncado"):
        ble.decodificar_archivo(datos[:-3])
    with pytest.raises(ValueError, match="cabecera"):
        ble.decodificar_archivo(datos[:5])
    with pytest.raises(ValueError, match="CRUDA"):
        ble.decodificar_archivo(datos + ble.resumen(1, 0, 70, 520, 10, 80, 7))


def test_arranques_distintos_no_se_mezclan():
    paq = muestras_planas(5, boot_id=1) + muestras_planas(5, boot_id=2)
    with pytest.raises(ValueError, match="boot_id"):
        senales_sub.muestras_de_paquetes(paq)
    assert len(senales_sub.muestras_de_paquetes(paq, boot_id=2)) == 5
    with pytest.raises(ValueError, match="ningun paquete"):
        senales_sub.muestras_de_paquetes(paq, boot_id=9)


def test_el_submuestreo_conserva_los_picos():
    muestras = senales_sub.muestras_de_paquetes(muestras_planas(1000))
    # un pico de 3 g en una sola muestra (la 505) en medio de una señal plana
    m = list(muestras)
    t, ax, ay, az, ir, eda = m[505]
    m[505] = (t, ax, ay, 769, ir, eda)
    sub = senales_sub.submuestrear(m, "P-007", "x", 0, buckets=10)
    maximos = sub["canales"]["acc_z_g"]["max"]
    assert max(maximos) == pytest.approx(769 * senales_sub.G_POR_CUENTA, abs=1e-3)
    assert maximos.index(max(maximos)) == 5
    assert all(v == pytest.approx(256 * senales_sub.G_POR_CUENTA, abs=1e-3)
               for i, v in enumerate(maximos) if i != 5)


def test_cubetas_sin_muestras_salen_en_null():
    paq = muestras_planas(100, t0=0) + muestras_planas(100, t0=4000)    # hueco de 2 s a 4 s
    sub = senales_sub.submuestrear(senales_sub.muestras_de_paquetes(paq), "P-007", "x", 0, buckets=10)
    assert sub["canales"]["acc_x_g"]["min"].count(None) > 0
    assert len(sub["t_ms"]) == 10


def test_eda_cero_es_canal_no_disponible():
    sub = senales_sub.submuestrear(senales_sub.muestras_de_paquetes(muestras_planas(100, eda=0)),
                                   "P-007", "x", 0, buckets=10)
    assert sub["canales"]["eda_us"]["min"] == [None] * 10


def test_hay_pares_de_prueba():
    assert len(PARES) >= 2


@pytest.mark.parametrize("ruta_sub", PARES, ids=lambda p: p.name[:8])
def test_par_de_prueba_es_consistente(ruta_sub):
    ruta_bin = ruta_sub.with_name(ruta_sub.name.replace(".sub.json", ".bin"))
    assert NOMBRE_VALIDO.match(ruta_sub.name) and NOMBRE_VALIDO.match(ruta_bin.name)
    sub = json.loads(ruta_sub.read_text(encoding="utf-8"))
    paq = ble.decodificar_archivo(ruta_bin.read_bytes())
    boot = paq[0]["boot_id"]
    muestras = senales_sub.muestras_de_paquetes(paq, boot_id=boot)
    de_nuevo = senales_sub.submuestrear(muestras, sub["paciente"], sub["id_evento"], sub["t_ms_inicio_crisis"])
    assert de_nuevo == sub
    # lo que promete el formato
    assert sub["version"] == 1 and sub["cubetas"] == 1000 and sub["puntos_por_canal"] == 2000
    assert ruta_sub.name.startswith(f"{sub['id_evento']}_{sub['t_desde_ms']}_{sub['t_hasta_ms']}")
    assert all(len(c["min"]) == 1000 and len(c["max"]) == 1000 for c in sub["canales"].values())
    assert senales_sub.cubetas_por_segundo(sub) > 0


def test_los_dos_pares_cubren_el_caso_sin_eda_y_con_hueco():
    por_eda = {}
    for ruta in PARES:
        sub = json.loads(ruta.read_text(encoding="utf-8"))
        por_eda[any(v is not None for v in sub["canales"]["eda_us"]["min"])] = sub
    assert set(por_eda) == {True, False}            # uno con EDA y otro sin EDA
    sin_eda = por_eda[False]
    assert sin_eda["canales"]["acc_x_g"]["min"].count(None) > 0        # y con hueco
