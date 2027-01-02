import base64
import json
import unittest

from validar_config_web import validar_publicacion


def jwt_ficticio(rol):
    segmento = base64.urlsafe_b64encode(json.dumps({"role": rol}).encode()).decode().rstrip("=")
    return f"cabecera.{segmento}.firma"


class ConfiguracionWebTest(unittest.TestCase):
    url = "https://proyecto.supabase.co"
    publicable = "sb_publishable_" + "x" * 24

    def test_publicable(self):
        validar_publicacion(self.url, self.publicable)

    def test_anon_legacy(self):
        validar_publicacion(self.url, jwt_ficticio("anon"))

    def test_service_role(self):
        with self.assertRaises(ValueError):
            validar_publicacion(self.url, jwt_ficticio("service_role"))

    def test_secret(self):
        with self.assertRaises(ValueError):
            validar_publicacion(self.url, "sb_secret_" + "x" * 24)

    def test_token_de_usuario(self):
        with self.assertRaises(ValueError):
            validar_publicacion(self.url, jwt_ficticio("authenticated"))

    def test_clave_vacia_o_malformada(self):
        for clave in ("", "abc", "a.invalid.c", self.publicable + " "):
            with self.subTest(clave=clave), self.assertRaises(ValueError):
                validar_publicacion(self.url, clave)

    def test_url_no_publicable(self):
        for url in ("", "http://proyecto.supabase.co", "https://localhost",
                    "https://127.0.0.1", "https://192.168.1.10",
                    "https://[::1]", "https://backend.local",
                    "https://proyecto.supabase.co/auth/v1",
                    "https://usuario:clave@proyecto.supabase.co",
                    "https://proyecto.supabase.co?token=x"):
            with self.subTest(url=url), self.assertRaises(ValueError):
                validar_publicacion(url, self.publicable)


if __name__ == "__main__":
    unittest.main()
