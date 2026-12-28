"""Revisa la salida de los scripts de prueba de Supabase (lee de la entrada estándar).

Falla (código 1) si:
  - una línea "(debe ser N) | M" de prueba_roles.sql tiene M distinto de N;
  - una fila "A1 ... | esperado | obtenido" tiene valores distintos;
  - una fila de resultado termina en "| REVISAR", o aparece FALLA en alguna línea;
  - el número de comprobaciones encontradas no es --comprobaciones (así, una prueba que se corta a medias
    o que pierde filas no pasa en verde);
  - hay un número de líneas "ERROR:" distinto de --errores-esperados (por defecto 0).
Una comprobación es una línea "(debe ser N) | M", una fila "A1/R1 ... | esperado | obtenido" o una fila de
resultado que termina en "| OK" o "| REVISAR".

Uso: psql ... < prueba.sql 2>&1 | python revisar_pruebas.py --comprobaciones N [--errores-esperados M]
"""
import argparse
import re
import sys

RE_DEBE_SER = re.compile(r"debe ser (\d+)\)\s*\|\s*(\d+)")
RE_FILA_AR = re.compile(r"^\s*([AR]\d[^|\n]*)\|\s*(\d+)\s*\|\s*(\d+)\s*$", re.M)
RE_RESULTADO = re.compile(r"\|\s*(OK|REVISAR)\s*$", re.M)


def revisar(texto, comprobaciones, errores_esperados=0):
    """Devuelve (lista de fallas, número de comprobaciones encontradas)."""
    fallas = []
    debe_ser = RE_DEBE_SER.findall(texto)
    filas_ar = RE_FILA_AR.findall(texto)
    resultados = RE_RESULTADO.findall(texto)
    for esperado, obtenido in debe_ser:
        if esperado != obtenido:
            fallas.append(f"(debe ser {esperado}) | {obtenido}")
    for nombre, esperado, obtenido in filas_ar:
        if esperado != obtenido:
            fallas.append(f"{nombre.strip()} | esperado {esperado} | obtenido {obtenido}")
    fallas += [l.strip() for l in texto.splitlines() if "REVISAR" in l or "FALLA" in l]
    errores = [l for l in texto.splitlines() if "ERROR:" in l]
    if len(errores) != errores_esperados:
        fallas.append(f"{len(errores)} líneas ERROR (se esperaban {errores_esperados})")
    encontradas = len(debe_ser) + len(filas_ar) + len(resultados)
    if encontradas != comprobaciones:
        fallas.append(f"{encontradas} comprobaciones en la salida (se esperaban {comprobaciones})")
    return fallas, encontradas


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--comprobaciones", type=int, required=True)
    ap.add_argument("--errores-esperados", type=int, default=0)
    args = ap.parse_args()
    texto = sys.stdin.read()
    print(texto)
    fallas, encontradas = revisar(texto, args.comprobaciones, args.errores_esperados)
    if fallas:
        print("FALLAS:", *fallas, sep="\n  ")
        sys.exit(1)
    print(f"Todo bien ({encontradas} comprobaciones).")


if __name__ == "__main__":
    main()
