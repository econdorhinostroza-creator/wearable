import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_web/estado_paciente.dart';

void main() {
  final ahora = DateTime.utc(2026, 12, 17, 15, 0, 0);

  test('una crisis en curso manda sobre todo lo demás', () {
    expect(
      calcularEstado(ahora: ahora, ultimoDato: null, crisisActiva: true),
      EstadoPaciente.enCrisis,
    );
  });

  test('sin ningún dato es SIN DATOS', () {
    expect(
      calcularEstado(ahora: ahora, ultimoDato: null, crisisActiva: false),
      EstadoPaciente.sinDatos,
    );
  });

  test('un dato reciente es NORMAL', () {
    final reciente = ahora.subtract(const Duration(minutes: 2));
    expect(
      calcularEstado(ahora: ahora, ultimoDato: reciente, crisisActiva: false),
      EstadoPaciente.normal,
    );
  });

  test('justo en el límite sigue NORMAL y pasado el límite es SIN DATOS', () {
    final enElLimite = ahora.subtract(const Duration(minutes: minutosSinDatos));
    final pasado = ahora.subtract(const Duration(minutes: minutosSinDatos, seconds: 1));
    expect(calcularEstado(ahora: ahora, ultimoDato: enElLimite, crisisActiva: false),
        EstadoPaciente.normal);
    expect(calcularEstado(ahora: ahora, ultimoDato: pasado, crisisActiva: false),
        EstadoPaciente.sinDatos);
  });

  test('textos del estado', () {
    expect(textoEstado(EstadoPaciente.sinDatos), 'SIN DATOS');
    expect(textoEstado(EstadoPaciente.enCrisis), 'EN CRISIS');
    expect(textoEstado(EstadoPaciente.normal), 'NORMAL');
  });

  test('formato de hora y fecha', () {
    final t = DateTime.utc(2026, 11, 3, 8, 5, 9);
    expect(horaCorta(t), '08:05:09');
    expect(fechaHoraCorta(t), '03/11 08:05:09');
  });
}
