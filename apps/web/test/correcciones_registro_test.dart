import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_core/wearable_core.dart';
import 'package:wearable_web/patrones.dart';
import 'package:wearable_web/estado_paciente.dart';

Crisis ejemplo({
  Origen origen = Origen.real,
  EstadoRevision revision = EstadoRevision.sinRevisar,
}) {
  return Crisis(
    pacienteId: 'p1',
    dispositivoId: 'd1',
    bootId: 1,
    tMsInicio: 1000,
    inicio: DateTime.utc(2026, 12, 14, 13, 12),
    fin: DateTime.utc(2026, 12, 14, 13, 13),
    inicioCorregido: DateTime.utc(2026, 12, 14, 13, 12, 10),
    finCorregido: DateTime.utc(2026, 12, 14, 13, 13, 40),
    origen: origen,
    revision: revision,
  );
}

void main() {
  test('La duracion utiliza inicio y fin corregidos', () {
    final c = ejemplo();

    expect(duracionTexto(inicioEfectivo(c), finEfectivo(c)), '01:30');
  });

  test('No se muestra una duracion negativa', () {
    final inicio = DateTime.utc(2026, 12, 14, 13);

    expect(
      duracionTexto(inicio, inicio.subtract(const Duration(seconds: 10))),
      'Intervalo invalido',
    );
  });

  test('Las crisis simuladas no cuentan para patrones', () {
    expect(cuentaParaPatrones(ejemplo(origen: Origen.simulada)), false);
  });

  test('Solo cuentan crisis reales que no son falsos positivos', () {
    expect(cuentaParaPatrones(ejemplo()), true);

    expect(
      cuentaParaPatrones(ejemplo(revision: EstadoRevision.falsoPositivo)),
      false,
    );
  });

  test('El registro muestra fecha completa y hora de Lima', () {
    final instante = DateTime.utc(2027, 1, 1, 4, 59, 3);

    expect(fechaHoraCompleta(utcALima(instante)), '31/12/2026 23:59:03');
  });
}
