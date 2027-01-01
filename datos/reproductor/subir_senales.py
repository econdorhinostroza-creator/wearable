"""Sube a Storage (bucket "senales") las señales de reproduccion/senales/: los .bin y los .sub.json.

Lo hace como el paciente (inicia sesión con su correo y contraseña), igual que lo haría la app, así
las políticas de Storage se prueban de verdad: el paciente solo puede subir a su carpeta.

Uso (desde la carpeta de datos, con Supabase encendido y después de cargar_prueba.py):
    python subir_senales.py CONTRASENA_DE_paciente007
Opciones: --paciente P-007  --correo paciente007@example.com  --carpeta reproduccion/senales
          --url http://127.0.0.1:54321  --clave <clave publicable>
La clave publicable también se puede dar con la variable de entorno SUPABASE_PUBLISHABLE_KEY
(para otro proyecto que no sea el local).

Si un archivo ya está subido lo deja como está (no se pueden modificar ni borrar con sesión de usuario).
Para volver a subirlo, bórralo antes desde Studio (Storage) o con la clave de servicio.
"""
import argparse
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

CLAVE_LOCAL = os.environ.get("SUPABASE_PUBLISHABLE_KEY",
                             "sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH")   # por defecto la clave local (no es secreta)
BUCKET = "senales"
TIPOS = {".bin": "application/octet-stream", ".json": "application/json"}


def pedir(metodo, url, clave, cuerpo=None, tipo="application/json", token=None):
    cab = {"apikey": clave, "Content-Type": tipo}
    if token:
        cab["Authorization"] = "Bearer " + token
    req = urllib.request.Request(url, data=cuerpo, headers=cab, method=metodo)
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            texto = r.read().decode(errors="replace")
            return r.status, (json.loads(texto) if texto else {})
    except urllib.error.HTTPError as e:
        texto = e.read().decode(errors="replace")
        try:
            return e.code, json.loads(texto)
        except ValueError:
            return e.code, texto


def ya_existe(estado, r):
    texto = json.dumps(r) if not isinstance(r, str) else r
    return estado in (400, 409) and ("Duplicate" in texto or "already exists" in texto)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("clave_paciente", help="contraseña del paciente")
    ap.add_argument("--paciente", default="P-007")
    ap.add_argument("--correo", default="paciente007@example.com")
    ap.add_argument("--carpeta", default="reproduccion/senales")
    ap.add_argument("--url", default="http://127.0.0.1:54321")
    ap.add_argument("--clave", default=CLAVE_LOCAL)
    a = ap.parse_args()

    archivos = sorted(p for p in Path(a.carpeta).iterdir() if p.name.endswith((".bin", ".sub.json")))
    if not archivos:
        sys.exit(f"No hay .bin ni .sub.json en {a.carpeta}. Corre antes cargar_prueba.py")

    estado, r = pedir("POST", a.url + "/auth/v1/token?grant_type=password", a.clave,
                      json.dumps({"email": a.correo, "password": a.clave_paciente}).encode())
    if estado != 200:
        sys.exit(f"No pude iniciar sesion ({estado}): {r}")
    token = r["access_token"]
    print("Sesion iniciada como", a.correo)

    fallos = 0
    for p in archivos:
        objeto = f"{a.paciente}/{p.name}"
        url = f"{a.url}/storage/v1/object/{BUCKET}/{urllib.parse.quote(objeto)}"
        estado, r = pedir("POST", url, a.clave, p.read_bytes(), TIPOS[p.suffix], token)
        if estado == 200:
            print(f"  subido    {BUCKET}/{objeto}  ({p.stat().st_size / 1024:.0f} KB)")
        elif ya_existe(estado, r):
            print(f"  ya estaba {BUCKET}/{objeto}")
        else:
            fallos += 1
            print(f"  FALLO     {BUCKET}/{objeto}: {estado} {r}")

    estado, r = pedir("POST", f"{a.url}/storage/v1/object/list/{BUCKET}", a.clave,
                      json.dumps({"prefix": a.paciente + "/", "limit": 100}).encode(), token=token)
    if estado == 200:
        print(f"\nEn Storage, carpeta {a.paciente}/ ({len(r)} objetos):")
        for o in r:
            print("  ", o.get("name"), (o.get("metadata") or {}).get("size", ""))
    else:
        print("No pude listar la carpeta:", estado, r)
    sys.exit(1 if fallos else 0)


if __name__ == "__main__":
    main()
