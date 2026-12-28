"""Reproduce una crisis convertida (reproduccion/<id_evento>.jsonl) como lo haría la pulsera.

Uso (desde la carpeta de datos):
    python reproductor.py reproduccion/E01.jsonl --verificar        (sin esperar; revisa todo)
    python reproductor.py reproduccion/E01.jsonl --velocidad 10     (10 veces más rápido)
En modo verificar decodifica cada mensaje con ble.py, revisa largos, huecos de seq, el
cierre del búfer y la secuencia de EVENTO, y termina con un resumen.
Sin --verificar espera entre mensajes según t_ms y muestra los EVENTO, RESUMEN y cierres:
sirve para ver la crisis "en vivo". Mientras no haya pulsera ni app, la salida es la pantalla;
el mismo .jsonl sirve de datos de prueba para el decodificador de la app (A2.1).
"""
import argparse
import json
import sys
import time
from collections import Counter

import ble


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("archivo")
    ap.add_argument("--velocidad", type=float, default=1.0)
    ap.add_argument("--verificar", action="store_true")
    a = ap.parse_args()

    with open(a.archivo, encoding="utf-8") as f:
        cab = json.loads(f.readline())
        lineas = [json.loads(l) for l in f]
    print(f"Crisis {cab['id_evento']} ({cab['sesion']}), {len(lineas)} mensajes, {cab['contrato']}")

    cuenta, errores = Counter(), []
    seq_previo = {}
    eventos = []
    t_anterior = lineas[0]["t_ms"]
    for l in lineas:
        if not a.verificar:
            time.sleep(max(0, (l["t_ms"] - t_anterior) / 1000 / a.velocidad))
        t_anterior = l["t_ms"]
        try:
            m = ble.decodificar(bytes.fromhex(l["hex"]))
        except (AssertionError, ValueError) as e:
            errores.append(f"t={l['t_ms']}: {e}")
            continue
        cuenta[m["tipo"]] += 1
        mm = f"{l['t_ms'] / 1000:9.1f} s"
        if m["tipo"] == "CRUDA":
            o = m["origen"]
            if o in seq_previo and m["seq"] != (seq_previo[o] + 1) % 65536:
                errores.append(f"hueco de seq en origen {o}: {seq_previo[o]} -> {m['seq']}")
            seq_previo[o] = m["seq"]
            cuenta[f"CRUDA origen {o}"] += 1
        elif m["tipo"] == "EVENTO":
            eventos.append(m["estado"])
            print(f"{mm}  EVENTO {['en curso', 'finalizada', 'cancelada'][m['estado']]}  "
                  f"t_ini={m['t_ini']} t_fin={m['t_fin']} confianza={m['confianza']}")
        elif m["tipo"] == "FIN_VENTANA":
            if m["paquetes"] != seq_previo.get(m["origen"], -1) + 1:
                errores.append("FIN_VENTANA no coincide con los paquetes enviados")
            print(f"{mm}  FIN_VENTANA origen {m['origen']}: {m['paquetes']} paquetes, ok={m['ok']}")
        elif m["tipo"] == "RESUMEN" and not a.verificar:
            print(f"{mm}  RESUMEN eda={m['eda_media_mV']} mV actividad={m['actividad']} calidad={m['calidad']:03b}")

    if eventos != [0, 1]:
        errores.append(f"secuencia de EVENTO inesperada: {eventos}")
    print("Mensajes:", dict(cuenta))
    print("Errores:", errores or "ninguno")
    sys.exit(1 if errores else 0)


if __name__ == "__main__":
    main()
