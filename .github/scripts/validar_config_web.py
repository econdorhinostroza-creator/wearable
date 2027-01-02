"""Validaciones estructurales de la configuración pública de Flutter web."""
import base64
import ipaddress
import json
import os
import re
from urllib.parse import urlsplit


def validar_publicacion(url: str, clave: str) -> None:
    if not url or url != url.strip() or any(c.isspace() for c in url):
        raise ValueError("Configura SUPABASE_URL sin espacios.")
    try:
        destino = urlsplit(url)
        host = destino.hostname
        puerto = destino.port
    except ValueError:
        raise ValueError("SUPABASE_URL no es una URL válida.") from None

    if (
        destino.scheme != "https"
        or not host
        or destino.username is not None
        or destino.password is not None
        or destino.path not in ("", "/")
        or destino.query
        or destino.fragment
        or puerto not in (None, 443)
    ):
        raise ValueError("SUPABASE_URL debe ser el origen HTTPS del backend.")
    if (
        "." not in host
        or host.endswith((".localhost", ".local", ".test", ".invalid"))
        or host in ("localhost", "0.0.0.0")
    ):
        raise ValueError("No se permite un backend local o de prueba ficticio.")
    try:
        ip = ipaddress.ip_address(host)
    except ValueError:
        ip = None
    if ip is not None and not ip.is_global:
        raise ValueError("No se permite una dirección IP privada o reservada.")

    # Una publicación incorpora esta clave en JavaScript. No admite claves
    # privilegiadas ni tokens de usuario. No se imprime su valor.
    if re.fullmatch(r"sb_publishable_[A-Za-z0-9_-]{16,}", clave):
        return
    if re.fullmatch(r"[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+", clave):
        try:
            payload = clave.split(".")[1]
            rol = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
            if isinstance(rol, dict) and rol.get("role") == "anon":
                return
        except (ValueError, UnicodeError):
            pass
    raise ValueError("Usa solo una clave publicable o JWT anon; nunca service_role ni sb_secret.")


if __name__ == "__main__":
    try:
        validar_publicacion(
            os.environ.get("SUPABASE_URL", ""),
            os.environ.get("SUPABASE_ANON_KEY", ""),
        )
    except ValueError as error:
        raise SystemExit(str(error)) from None
    print("Configuración pública válida estructuralmente.")
