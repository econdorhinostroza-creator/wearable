import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_core/wearable_core.dart';
import 'package:wearable_web/vista_crisis_datos.dart';

Crisis ejemplo({bool cerrada = true}) {
  return Crisis(
    id: 'c1',
    pacienteId: 'p1',
    dispositivoId: 'd1',
    bootId: 1,
    tMsInicio: 200000,
    inicio: DateTime.utc(2027, 1, 1),
    fin: cerrada ? DateTime.utc(2027, 1, 1, 0, 2) : null,
  );
}

SenalSub senal({String paciente = 'P-007', int inicio = 200000}) {
  return SenalSub.fromJson({
    'version': 1,
    'paciente': paciente,
    't_ms_inicio_crisis': inicio,
    't_desde_ms': 80000,
    't_hasta_ms': 1100000,
    't_ms': [190000, 200000, 210000],
    'canales': {},
  });
}

void main() {
  test('Acepta la senal correcta', () {
    expect(
      () => validarSenalDeCrisis(senal(), ejemplo(), 'P-007'),
      returnsNormally,
    );
  });

  test('Rechaza senales de otro paciente', () {
    expect(
      () => validarSenalDeCrisis(senal(paciente: 'P-008'), ejemplo(), 'P-007'),
      throwsFormatException,
    );
  });

  test('Rechaza senales de otra crisis', () {
    expect(
      () => validarSenalDeCrisis(senal(inicio: 300000), ejemplo(), 'P-007'),
      throwsFormatException,
    );
  });

  test('Duracion no se recorta al limite del grafico', () {
    expect(duracionIctalReal(0, 1500), 1500);
  });

  test('Impide revisar una crisis abierta', () {
    expect(
      () => validarCrisisCerrada(ejemplo(cerrada: false)),
      throwsStateError,
    );
  });

  test('Detecta una revision modificada por otro usuario', () {
    expect(
      revisionCoincide(ejemplo(), {
        'revision': 'confirmada',
        'revisada_por': 'otro',
        'revisada_en': '2027-01-01T00:00:00Z',
      }),
      false,
    );
  });

  test('La marca temporal de revision se obtiene del servidor', () {
    final payload = construirPayloadRevision(
      revision: EstadoRevision.confirmada,
      revisadaPor: 'usuario-1',
    );

    expect(payload['revisada_en'], 'now');
  });
}
