"""E2.3: carga las crisis convertidas (reproduccion/*.jsonl) en Supabase local como datos de
prueba del paciente P-007 y prepara la medición del espacio por paciente.

Uso (desde la carpeta de datos, después de convertidor_ble.py):
    python cargar_prueba.py
Salida en reproduccion/:
  - carga_prueba.sql: inserta resúmenes, crisis (origen 'simulada') y señales. Se puede correr
    varias veces sin duplicar (claves naturales). Correr con:
      docker exec -i supabase_db_backend psql -U postgres -d postgres < reproduccion\\carga_prueba.sql
  - medir_espacio.sql: mide cuánto ocupa una semana de resúmenes de un paciente (dentro de una
    transacción que termina en ROLLBACK) y lo cargado.
  - senales/<id_evento>.bin: la señal de cada crisis como la guardaría la app (bytes CRUDA
    seguidos), para medir el espacio en Storage.
  - senales/<id_evento>.sub.json: la misma señal submuestreada (2000 puntos por canal) para la
    web (senales_sub.py, docs/senales-storage.md). Su fila en senales lleva submuestreada = true.
    Los dos archivos se suben a Storage con subir_senales.py.
Cada crisis usa su propio boot_id (1, 2, 3...), para que no choquen sus claves naturales.
"""
import json
from pathlib import Path

import ble
import senales_sub

CARPETA = Path("reproduccion")
PACIENTE = "P-007"


def eda_mv_a_us(v):
    x = senales_sub.eda_mv_a_us(v)
    return "null" if x is None else f"{x:.3f}"


def main():
    (CARPETA / "senales").mkdir(exist_ok=True)
    disp = (f"(select d.id from dispositivos d join pacientes p on p.id = d.paciente_id "
            f"where p.codigo = '{PACIENTE}' and d.tipo = 'simulador' order by d.id limit 1)")
    sql = ["-- Generado por cargar_prueba.py. Datos simulados a partir de los recortes de Mayo.",
           "\\set ON_ERROR_STOP on", "begin;"]
    resumen_tamanos = []
    for b_id, ruta in enumerate(sorted(CARPETA.glob("E*.jsonl")), start=1):
        with open(ruta, encoding="utf-8") as f:
            cab = json.loads(f.readline())
            lineas = [json.loads(l) for l in f]
        epoch0 = cab["epoch_utc_boot"]
        def momento(t_ms):
            return f"to_timestamp({epoch0 + t_ms / 1000:.3f})"

        crudas, ev_ini, ev_fin, resumenes = [], None, None, []
        for l in lineas:
            b = bytes.fromhex(l["hex"])
            m = ble.decodificar(b)
            if m["tipo"] == "CRUDA":
                crudas.append((m, b))
            elif m["tipo"] == "EVENTO":
                if m["estado"] == 0:
                    ev_ini = m
                elif m["estado"] == 1:
                    ev_fin = m
            elif m["tipo"] == "RESUMEN":
                resumenes.append(m)

        # Señal de la crisis: búfer (origen 2) + vivo (origen 0), como la guardaría la app
        datos = b"".join(b for _, b in crudas)
        (CARPETA / "senales" / f"{cab['id_evento']}.bin").write_bytes(datos)
        resumen_tamanos.append((cab["id_evento"], len(datos)))
        t_desde = min(m["t0"] for m, _ in crudas)
        t_hasta = max(m["t0"] + ble.PERIODO_MS * (m["n"] - 1) for m, _ in crudas)
        sub = senales_sub.submuestrear(senales_sub.muestras_de_paquetes([m for m, _ in crudas]),
                                       PACIENTE, cab["id_evento"], ev_ini["t_ini"])
        (CARPETA / "senales" / f"{cab['id_evento']}.sub.json").write_text(
            json.dumps(sub, separators=(",", ":")), encoding="utf-8")

        sql.append(f"-- {cab['id_evento']} ({cab['sesion']}), boot_id {b_id}")
        for r in resumenes:
            c = r["calidad"]
            sql.append(
                "insert into resumenes (dispositivo_id, boot_id, t_ms, momento, fc_lpm, eda_us, actividad, "
                "calidad_ppg, calidad_eda, calidad_acc) values "
                f"({disp}, {b_id}, {r['t']}, {momento(r['t'])}, {r['fc_lpm'] or 'null'}, "
                f"{eda_mv_a_us(r['eda_media_mV'])}, {r['actividad']}, {bool(c & 1)}, {bool(c & 2)}, {bool(c & 4)}) "
                "on conflict do nothing;")
        sql.append(
            "insert into crisis (paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio, fin, confianza, origen, nota) "
            f"values ((select id from pacientes where codigo = '{PACIENTE}'), {disp}, {b_id}, {ev_ini['t_ini']}, "
            f"{momento(ev_ini['t_ini'])}, {momento(ev_fin['t_fin'])}, {ev_ini['confianza']}, 'simulada', "
            f"'Recorte {cab['id_evento']} de Mayo ({cab['sesion']}), modo etiqueta') on conflict do nothing;")
        sql.append(
            "insert into senales (crisis_id, ruta_storage, t_desde_ms, t_hasta_ms, frecuencia_hz, submuestreada) "
            f"values ((select id from crisis where dispositivo_id = {disp} and boot_id = {b_id} "
            f"and t_ms_inicio = {ev_ini['t_ini']}), 'senales/{PACIENTE}/{cab['id_evento']}.bin', "
            f"{t_desde}, {t_hasta}, 50, false) on conflict do nothing;")
        sql.append(
            "insert into senales (crisis_id, ruta_storage, t_desde_ms, t_hasta_ms, frecuencia_hz, submuestreada) "
            f"values ((select id from crisis where dispositivo_id = {disp} and boot_id = {b_id} "
            f"and t_ms_inicio = {ev_ini['t_ini']}), 'senales/{PACIENTE}/{cab['id_evento']}.sub.json', "
            f"{sub['t_desde_ms']}, {sub['t_hasta_ms']}, {senales_sub.cubetas_por_segundo(sub)}, true) "
            "on conflict do nothing;")
    sql += ["commit;",
            "select (select count(*) from resumenes) as resumenes, (select count(*) from crisis) as crisis, "
            "(select count(*) from senales) as senales;"]
    (CARPETA / "carga_prueba.sql").write_text("\n".join(sql) + "\n", encoding="utf-8")

    medir = """-- Mide el espacio de una semana de resúmenes de un paciente (1 por minuto). Termina en ROLLBACK.
\\set ON_ERROR_STOP on
\\pset footer off
select relname as tabla, pg_size_pretty(pg_total_relation_size(relid)) as tamano
from pg_catalog.pg_statio_user_tables where schemaname = 'public' order by pg_total_relation_size(relid) desc;
begin;
select pg_total_relation_size('resumenes') as antes \\gset
insert into resumenes (dispositivo_id, boot_id, t_ms, momento, fc_lpm, eda_us, actividad, calidad_ppg, calidad_eda, calidad_acc)
select (select d.id from dispositivos d join pacientes p on p.id = d.paciente_id where p.codigo = 'P-021' limit 1),
       99, k * 60000, now() + k * interval '1 minute', 70, 3.2, 40, true, true, true
from generate_series(0, 7 * 1440 - 1) as k;
select pg_total_relation_size('resumenes') - :antes as bytes_semana,
       round((pg_total_relation_size('resumenes') - :antes) / 7.0 / 1024, 1) as kb_por_dia,
       round((pg_total_relation_size('resumenes') - :antes) / 7.0 * 365 / 1024 / 1024, 1) as mb_por_anio;
rollback;
"""
    (CARPETA / "medir_espacio.sql").write_text(medir, encoding="utf-8")
    for ev, n in resumen_tamanos:
        print(f"{ev}: señal de la crisis = {n / 1024:.0f} KB")
    print(f"Promedio por crisis: {sum(n for _, n in resumen_tamanos) / len(resumen_tamanos) / 1024:.0f} KB")
    for ruta in sorted((CARPETA / "senales").glob("*.sub.json")):
        print(f"{ruta.name}: {ruta.stat().st_size / 1024:.0f} KB")
    print("Listo: reproduccion/carga_prueba.sql y reproduccion/medir_espacio.sql")


if __name__ == "__main__":
    main()
