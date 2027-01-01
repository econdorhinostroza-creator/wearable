import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_core/wearable_core.dart';
import 'package:wearable_web/registro_datos.dart';
import 'package:wearable_web/patrones.dart';

void main() {
  test('Acepta la respuesta vigente del paciente seleccionado', () {
    expect(respuestaRegistroVigente(2, 2, 'A', 'A'), true);
  });

  test('Rechaza respuestas de otro paciente', () {
    expect(respuestaRegistroVigente(2, 2, 'A', 'B'), false);
  });

  test('Rechaza respuestas antiguas incluso al regresar a A', () {
    expect(respuestaRegistroVigente(1, 3, 'A', 'A'), false);
  });

  test('Rechaza respuestas si no hay paciente seleccionado', () {
    expect(respuestaRegistroVigente(2, 2, 'A', null), false);
  });

  test('Diferencia falsa alarma del paciente y revision clinica', () {
    final c = Crisis(
      pacienteId: 'p1',
      dispositivoId: 'd1',
      bootId: 1,
      tMsInicio: 1000,
      inicio: DateTime.utc(2027, 1, 1),
    );

    expect(
      textoRevisionRegistro(c, falsaAlarmaPaciente: true),
      'Sin revisar - Falsa alarma indicada por el paciente',
    );

    expect(textoRevisionRegistro(c, falsaAlarmaPaciente: false), 'Sin revisar');
  });
}
