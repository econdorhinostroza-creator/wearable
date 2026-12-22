"""J3.1: informe de comparación etiqueta contra modelo (retraso de detección y falsas alarmas).

Lee el resumen.csv que escribe datos/reproductor/reproductor_modelo.py y arma una tabla en
Markdown con el modelo que usó cada evento. No vuelve a correr el modelo.

Uso (PowerShell, desde modelo/entrenamiento):
    python informe_comparacion.py --resumen "<ruta a reproduccion_modelo\\resumen.csv>"
Escribe modelo/exportado/comparacion_etiqueta_modelo.md (cambia el destino con --salida).
"""
import argparse
import csv
import statistics
from pathlib import Path

RAIZ_MODELO = Path(__file__).resolve().parents[1]


def numero(texto):
    try:
        return float(texto)
    except (TypeError, ValueError):
        return None


def modelos_por_evento(ruta):
    if not ruta.exists():
        return {}
    with open(ruta, encoding="utf-8", newline="") as f:
        return {fila["id_evento"]: fila for fila in csv.DictReader(f)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--resumen", required=True, type=Path)
    ap.add_argument("--salida", type=Path, default=RAIZ_MODELO / "exportado" / "comparacion_etiqueta_modelo.md")
    ap.add_argument("--demo", type=Path, default=RAIZ_MODELO / "exportado" / "demo_modelos_por_evento.csv")
    a = ap.parse_args()

    with open(a.resumen, encoding="utf-8-sig", newline="") as f:
        filas = list(csv.DictReader(f))
    if not filas:
        raise SystemExit("resumen.csv está vacío")
    demo = modelos_por_evento(a.demo)

    lineas = [
        "# Comparación etiqueta contra modelo",
        "",
        "Cada recorte de crisis se pasa por el modelo del pliegue que dejó fuera su sesión "
        "(`demo_modelos_por_evento.csv`) con ventanas de 10 s cada 5 s, y se compara con la etiqueta "
        "del dataset. Fuente: `reproduccion_modelo/resumen.csv` de `datos/reproductor/reproductor_modelo.py`.",
        "",
        "| Evento | Modelo | Detectada | Retraso (s) | Ventanas ictales detectadas | "
        "Falsas alarmas | Falsas por hora | Ventanas fuera marcadas |",
        "|---|---|---|---|---|---|---|---|",
    ]
    retrasos, detectadas = [], 0
    for fila in filas:
        ev = fila["id_evento"]
        info = demo.get(ev)
        modelo = f"{info['variante']} ({info['pliegue']})" if info else "—"
        sens = numero(fila.get("sensibilidad_ventanas_%"))
        fuera = numero(fila.get("ventanas_crisis_fuera_%"))
        retraso = numero(fila.get("retraso_s"))
        if fila["detectada"] == "sí":
            detectadas += 1
            if retraso is not None:
                retrasos.append(retraso)
        lineas.append(
            f"| {ev} | {modelo} | {fila['detectada']} | "
            f"{'—' if retraso is None else f'{retraso:g}'} | "
            f"{'—' if sens is None else f'{sens:g} %'} ({fila['ventanas_ictales']} ventanas) | "
            f"{fila['falsas_alarmas']} | {fila.get('falsas_por_hora') or '—'} | "
            f"{'—' if fuera is None else f'{fuera:g} %'} |"
        )

    resumen = f"El modelo detectó {detectadas} de {len(filas)} eventos"
    if retrasos:
        resumen += (f"; el retraso va de {min(retrasos):g} a {max(retrasos):g} s "
                    f"(mediana {statistics.median(retrasos):g} s)")
    lineas += [
        "",
        resumen + ".",
        "",
        "## Cómo leer la tabla",
        "",
        "- Retraso: final de la primera ventana con crisis dentro del evento menos el inicio etiquetado. "
        "Con ventanas de 10 s que cuentan como ictales desde que su centro entra en el evento, nunca baja de 5 s.",
        "- Falsas alarmas: detecciones que empiezan fuera de la crisis. Cada recorte tiene solo unos 18 minutos "
        "fuera de la crisis, así que las falsas por hora son orientativas y pueden variar mucho.",
        "- Ventanas fuera marcadas: porcentaje de ventanas sin crisis que el modelo marcó como crisis.",
        "- Los eventos son de pocas crisis y, según el equipo, probablemente de un solo paciente: "
        "no demuestra que funcione en otras personas.",
        "- E12 no tiene EDA útil, por eso usa el modelo solo ACC+BVP.",
        "",
    ]
    a.salida.parent.mkdir(parents=True, exist_ok=True)
    a.salida.write_text("\n".join(lineas), encoding="utf-8")
    print("\n".join(lineas))
    print(f"\nGuardado {a.salida}")


if __name__ == "__main__":
    main()
