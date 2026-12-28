import sys
from pathlib import Path

import numpy as np
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import inferencia  # noqa: E402


def ventana_de_prueba(semilla=0, escala=1.0):
    r = np.random.default_rng(semilla)
    return {
        "acc": r.normal(0, escala, (320, 3)),
        "bvp": r.normal(0, escala, 640),
        "eda": r.normal(2, 0.1 * escala, 40),
    }


def test_devuelve_crisis_y_confianza_validas():
    res = inferencia.predecir(ventana_de_prueba())
    assert set(res) == {"crisis", "confianza"}
    assert isinstance(res["crisis"], bool)
    assert isinstance(res["confianza"], int)
    assert 0 <= res["confianza"] <= 100


def test_coincide_con_predict_del_modelo():
    for semilla in range(20):
        v = ventana_de_prueba(semilla, escala=1 + semilla)
        x = inferencia.caracteristicas_lote(v["acc"][None], v["bvp"][None], v["eda"][None])
        esperado = bool(inferencia.cargar_modelo().predict(x)[0])
        assert inferencia.predecir(v)["crisis"] == esperado


def test_las_caracteristicas_tienen_las_columnas_del_modelo():
    v = ventana_de_prueba()
    x = inferencia.caracteristicas_lote(v["acc"][None], v["bvp"][None], v["eda"][None])
    assert list(x.columns) == list(inferencia.cargar_modelo().feature_names_in_)


def test_falta_una_senal():
    v = ventana_de_prueba()
    v["eda"] = None
    with pytest.raises(ValueError, match="EDA"):
        inferencia.predecir(v)


def test_forma_incorrecta():
    v = ventana_de_prueba()
    v["acc"] = v["acc"][:100]
    with pytest.raises(ValueError, match="ACC"):
        inferencia.predecir(v)


def test_valores_vacios():
    v = ventana_de_prueba()
    v["bvp"][5] = np.nan
    with pytest.raises(ValueError, match="BVP"):
        inferencia.predecir(v)


def test_modelo_sin_eda_no_exige_eda():
    from sklearn.ensemble import RandomForestClassifier

    r = np.random.default_rng(5)
    ventanas = [ventana_de_prueba(i, escala=1 + i % 3) for i in range(40)]
    x = inferencia.caracteristicas_lote(
        np.stack([v["acc"] for v in ventanas]),
        np.stack([v["bvp"] for v in ventanas]),
        np.stack([v["eda"] for v in ventanas]),
    )
    x = x[[c for c in inferencia.COLUMNAS if not c.startswith("EDA")]]
    modelo = RandomForestClassifier(n_estimators=10, random_state=0).fit(x, r.integers(0, 2, 40))
    v = ventana_de_prueba()
    del v["eda"]
    res = inferencia.predecir(v, modelo=modelo)
    assert 0 <= res["confianza"] <= 100


@pytest.mark.parametrize("evento", ["E01", "E09", "E10", "E12"])
def test_cada_evento_de_la_demo_tiene_su_modelo(evento):
    modelo = inferencia.modelo_de_evento(evento)
    usa_eda = any(c.startswith("EDA") for c in modelo.feature_names_in_)
    assert usa_eda == (evento != "E12")
    v = ventana_de_prueba()
    if not usa_eda:
        del v["eda"]  # E12 no tiene EDA útil
    res = inferencia.predecir(v, modelo=modelo)
    assert 0 <= res["confianza"] <= 100


def test_e09_y_e10_comparten_modelo():
    assert inferencia.modelo_de_evento("E09") is inferencia.modelo_de_evento("E10")


def test_evento_sin_modelo_de_demo():
    with pytest.raises(KeyError, match="E99"):
        inferencia.modelo_de_evento("E99")
