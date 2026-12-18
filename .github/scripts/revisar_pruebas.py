"""Revisa la salida de los scripts de prueba de Supabase (lee de la entrada estándar).

Falla (código 1) si:
  - una línea "(debe ser N) | M" de prueba_roles.sql tiene M distinto de N;
  - una fila "A1 ... | esperado | obtenido" tiene valores distintos;
  - aparece REVISAR o FALLA;
  - hay más líneas "ERROR:" que las esperadas (--errores-esperados, por defecto 0).
Uso: psql ... < prueba.sql 2>&1 | python revisar_pruebas.py [--errores-esperados N]
"""
import re
import sys

esperados = 0
if "--errores-esperados" in sys.argv:
    esperados = int(sys.argv[sys.argv.index("--errores-esperados") + 1])

texto = sys.stdin.read()
print(texto)
fallas = []
for m in re.finditer(r"debe ser (\d+)\)\s*\|\s*(\d+)", texto):
    if m.group(1) != m.group(2):
        fallas.append(m.group(0))
for m in re.finditer(r"^\s*([AR]\d[^|\n]*)\|\s*(\d+)\s*\|\s*(\d+)\s*$", texto, re.M):
    if m.group(2) != m.group(3):
        fallas.append(m.group(0).strip())
fallas += [l.strip() for l in texto.splitlines() if "REVISAR" in l or "FALLA" in l]
errores = [l for l in texto.splitlines() if "ERROR:" in l]
if len(errores) != esperados:
    fallas.append(f"{len(errores)} líneas ERROR (se esperaban {esperados})")
comprobadas = len(re.findall(r"debe ser \d+\)|^\s*[AR]\d|OK", texto, re.M))
if comprobadas == 0:
    fallas.append("no se encontró ninguna comprobación en la salida")
if fallas:
    print("FALLAS:", *fallas, sep="\n  ")
    sys.exit(1)
print(f"Todo bien ({comprobadas} comprobaciones).")
