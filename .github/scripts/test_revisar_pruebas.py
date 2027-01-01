"""Pruebas del revisor de salidas de prueba (el que decide si el CI queda en verde)."""
from revisar_pruebas import revisar

BIEN = """ n | prueba | esperado | obtenido | resultado
 1 | uno     | 1 | 1 | OK
 2 | dos     | 0 | 0 | OK
"""


def test_pasa_con_las_comprobaciones_esperadas():
    assert revisar(BIEN, 2) == ([], 2)


def test_falla_si_faltan_filas():
    fallas, n = revisar(BIEN, 3)
    assert n == 2 and any("se esperaban 3" in f for f in fallas)


def test_falla_si_una_fila_dice_revisar():
    fallas, _ = revisar(BIEN.replace("| 0 | OK", "| 1 | REVISAR"), 2)
    assert fallas


def test_falla_con_errores_de_mas_o_de_menos():
    con_error = BIEN + "ERROR:  new row violates row-level security policy\n"
    assert revisar(con_error, 2, errores_esperados=1)[0] == []
    assert any("ERROR" in f for f in revisar(con_error, 2, errores_esperados=0)[0])
    assert any("ERROR" in f for f in revisar(BIEN, 2, errores_esperados=1)[0])


def test_formato_debe_ser_y_filas_a_r():
    roles = " 3. paciente intenta confirmar (debe ser 0) |     0\n 4. enfermera ve (debe ser 1) |     1\n"
    assert revisar(roles, 2) == ([], 2)
    assert revisar(roles.replace("|     1", "|     0"), 2)[0]
    admin = " A1 admin ve todos los pacientes |        2 |        2\n A2 otra |        5 |        4\n"
    fallas, n = revisar(admin, 2)
    assert n == 2 and any("A2" in f for f in fallas)


def test_una_salida_vacia_no_pasa():
    assert revisar("", 6)[0]
