"""Codificar y decodificar los mensajes del contrato BLE v0.1 (pulsera -> app).

Todo en little-endian, salvo el uuid (orden de la cadena de texto). Lo usan
convertidor_ble.py y reproductor.py, y sirve de referencia para el decodificador de la app.
"""
import struct
import uuid as _uuid

VERSION_PROTO = 0x01
PERIODO_MS = 20                      # 50 Hz
TAM_MUESTRA = 14


def n_por_paquete(mtu=247):
    return (mtu - 3 - 11) // TAM_MUESTRA


def uuid_v4_de(texto):
    """uuid fijo a partir de un texto, con los bits de versión 4 que pide el contrato."""
    b = bytearray(_uuid.uuid5(_uuid.NAMESPACE_URL, texto).bytes)
    b[6] = (b[6] & 0x0F) | 0x40
    b[8] = (b[8] & 0x3F) | 0x80
    return bytes(b)


def u24(x):
    return int(x).to_bytes(3, "little")


# ---------- pulsera -> app ----------
def evento(uid, boot_id, t_ini, t_fin, confianza, estado):
    return struct.pack("<B16sHIIBB", 0x02, uid, boot_id, t_ini, t_fin, confianza, estado)


def resumen(boot_id, t, fc_lpm, eda_mv, actividad, bateria, calidad):
    return struct.pack("<BHIBHHBB", 0x03, boot_id, t, fc_lpm, eda_mv, actividad, bateria, calidad)


def cruda(origen, seq, boot_id, t0, muestras):
    """muestras: lista de (ax, ay, az, red, ir, eda_mv)."""
    cab = struct.pack("<BBHHIB", 0x01, origen, seq & 0xFFFF, boot_id, t0, len(muestras))
    cuerpo = b"".join(struct.pack("<hhh", ax, ay, az) + u24(red) + u24(ir) + struct.pack("<H", eda)
                      for ax, ay, az, red, ir, eda in muestras)
    return cab + cuerpo


def estado(boot_id, t_ms, bateria_mv, sd_libre_mb, errores, version_fw, bufer, motivo):
    return struct.pack("<BHIHHHHBBB", 0x04, boot_id, t_ms, bateria_mv, sd_libre_mb, errores,
                       version_fw, VERSION_PROTO, bufer, motivo)


def fin_ventana(origen, boot_id, t_desde, t_hasta, paquetes, ok):
    return struct.pack("<BBHIIIB", 0x05, origen, boot_id, t_desde, t_hasta, paquetes, ok)


# ---------- decodificar ----------
def decodificar(b):
    tipo = b[0]
    if tipo == 0x02:
        assert len(b) == 29, "EVENTO debe medir 29 B"
        _, uid, boot, ti, tf, conf, est = struct.unpack("<B16sHIIBB", b)
        return {"tipo": "EVENTO", "uuid": str(_uuid.UUID(bytes=uid)), "boot_id": boot,
                "t_ini": ti, "t_fin": tf, "confianza": conf, "estado": est}
    if tipo == 0x03:
        assert len(b) == 14, "RESUMEN debe medir 14 B"
        _, boot, t, fc, eda, act, bat, cal = struct.unpack("<BHIBHHBB", b)
        return {"tipo": "RESUMEN", "boot_id": boot, "t": t, "fc_lpm": fc, "eda_media_mV": eda,
                "actividad": act, "bateria_pct": bat, "calidad": cal}
    if tipo == 0x01:
        _, origen, seq, boot, t0, n = struct.unpack("<BBHHIB", b[:11])
        assert len(b) == 11 + TAM_MUESTRA * n, "CRUDA con largo incorrecto"
        m = []
        for k in range(n):
            s = b[11 + TAM_MUESTRA * k: 11 + TAM_MUESTRA * (k + 1)]
            ax, ay, az = struct.unpack("<hhh", s[:6])
            m.append((ax, ay, az, int.from_bytes(s[6:9], "little"), int.from_bytes(s[9:12], "little"),
                      struct.unpack("<H", s[12:])[0]))
        return {"tipo": "CRUDA", "origen": origen, "seq": seq, "boot_id": boot, "t0": t0, "n": n, "muestras": m}
    if tipo == 0x04:
        assert len(b) == 18, "ESTADO debe medir 18 B"
        v = struct.unpack("<BHIHHHHBBB", b)
        return dict(zip(["tipo", "boot_id", "t_ms", "bateria_mV", "sd_libre_MB", "errores", "version_fw",
                         "version_proto", "bufer", "motivo"], ["ESTADO", *v[1:]]))
    if tipo == 0x05:
        assert len(b) == 17, "FIN_VENTANA debe medir 17 B"
        _, origen, boot, td, th, paq, ok = struct.unpack("<BBHIIIB", b)
        return {"tipo": "FIN_VENTANA", "origen": origen, "boot_id": boot, "t_desde": td, "t_hasta": th,
                "paquetes": paq, "ok": ok}
    raise ValueError(f"tipo desconocido: 0x{tipo:02X}")


def decodificar_archivo(datos):
    """Decodifica un .bin de senales: paquetes CRUDA uno detras de otro (docs/senales-storage.md).
    Devuelve la lista de paquetes decodificados. Falla con ValueError si el archivo esta truncado
    o trae un mensaje que no es CRUDA."""
    paquetes, i = [], 0
    while i < len(datos):
        if datos[i] != 0x01:
            raise ValueError(f"byte {i}: se esperaba un paquete CRUDA (0x01), llego 0x{datos[i]:02X}")
        if i + 11 > len(datos):
            raise ValueError(f"byte {i}: la cabecera de CRUDA esta truncada")
        largo = 11 + TAM_MUESTRA * datos[i + 10]
        if i + largo > len(datos):
            raise ValueError(f"byte {i}: el paquete CRUDA esta truncado")
        paquetes.append(decodificar(datos[i:i + largo]))
        i += largo
    return paquetes
