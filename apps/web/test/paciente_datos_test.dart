import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_core/wearable_core.dart';
import 'package:wearable_web/paciente_datos.dart';
import 'package:wearable_web/reporte_paciente.dart';

Crisis ejemplo({
  String id = 'c1',
  String pacienteId = 'p1',
  DateTime? inicio,
  DateTime? inicioCorregido,
  DateTime? fin,
  Origen origen = Origen.real,
  EstadoRevision revision = EstadoRevision.sinRevisar,
}) => Crisis(
  id: id,
  pacienteId: pacienteId,
  dispositivoId: 'd1',
  bootId: 1,
  tMsInicio: 100,
  inicio: inicio ?? DateTime.utc(2027, 1, 1, 12),
  inicioCorregido: inicioCorregido,
  fin: fin,
  origen: origen,
  revision: revision,
);

DatosPaciente datos(List<Crisis> crisis) => DatosPaciente(
  usuarioId: 'u1',
  paciente: const Paciente(id: 'p1', codigo: 'P-007'),
  crisis: crisis,
  falsasAlarmas: const {'c1'},
);

void main() {
  final periodo = PeriodoPaciente(DateTime(2027, 1, 1), DateTime(2027, 1, 1));

  test('Incluye medianoche de Lima y excluye la del siguiente día', () {
    expect(
      periodo.contiene(ejemplo(inicio: DateTime.utc(2027, 1, 1, 4, 59, 59))),
      isFalse,
    );
    expect(
      periodo.contiene(ejemplo(inicio: DateTime.utc(2027, 1, 1, 5))),
      isTrue,
    );
    expect(
      periodo.contiene(ejemplo(inicio: DateTime.utc(2027, 1, 2, 4, 59, 59))),
      isTrue,
    );
    expect(
      periodo.contiene(ejemplo(inicio: DateTime.utc(2027, 1, 2, 5))),
      isFalse,
    );
  });

  test('Usa el inicio corregido para filtrar y ordenar', () {
    final c = ejemplo(
      inicio: DateTime.utc(2026, 12, 31),
      inicioCorregido: DateTime.utc(2027, 1, 1, 15),
    );
    expect(periodo.contiene(c), isTrue);
    expect(
      datos([ejemplo(id: 'c2'), c]).filtrar(periodo, simuladas: false).first,
      c,
    );
  });

  test('Rechaza crisis que pertenecen a otro paciente', () {
    expect(() => datos([ejemplo(pacienteId: 'p2')]), throwsStateError);
  });

  test('Simulaciones y falsos positivos se cuentan aparte', () {
    final d = datos([
      ejemplo(revision: EstadoRevision.confirmada),
      ejemplo(id: 'c2', revision: EstadoRevision.falsoPositivo),
      ejemplo(
        id: 'c3',
        origen: Origen.simulada,
        revision: EstadoRevision.confirmada,
      ),
      ejemplo(id: 'c4'),
    ]);
    final reales = d.filtrar(periodo, simuladas: false);
    expect(reales.length, 3);
    final resumen = ResumenPaciente(d.filtrar(periodo, simuladas: true));
    expect(resumen.confirmadas, 1);
    expect(resumen.falsosPositivos, 1);
    expect(resumen.sinRevisar, 1);
    expect(resumen.simuladas, 1);
    expect(d.revision(d.crisis.first), contains('falsa alarma'));
  });

  test('Fecha completa y duración segura', () {
    expect(
      fechaHoraPaciente(DateTime.utc(2027, 1, 1, 4, 59, 3)),
      '31/12/2026 23:59:03',
    );
    expect(duracionPaciente(ejemplo()), 'Sin cierre registrado');
    expect(
      duracionPaciente(ejemplo(fin: DateTime.utc(2027, 1, 1, 12, 1, 30))),
      '1 min 30 s',
    );
    expect(
      duracionPaciente(ejemplo(fin: DateTime.utc(2027, 1, 1, 11))),
      'No disponible',
    );
  });

  test('Genera PDF local incluso sin eventos', () async {
    final bytes = await generarReportePaciente(
      datos([]),
      periodo,
      incluirSimuladas: false,
      generadoEn: DateTime.utc(2027, 1, 1, 12),
    );
    expect(ascii.decode(bytes.take(4).toList()), '%PDF');
    expect(bytes.length, greaterThan(500));
  });

  test('Genera PDF con múltiples páginas', () async {
    final d = datos(List.generate(100, (i) => ejemplo(id: 'c$i')));
    final bytes = await generarReportePaciente(
      d,
      periodo,
      incluirSimuladas: true,
      generadoEn: DateTime.utc(2027, 1, 1, 12),
    );
    expect(ascii.decode(bytes.take(4).toList()), '%PDF');
  });

  test('Limita el tamaño del reporte sin truncarlo silenciosamente', () async {
    final d = datos(
      List.generate(maximoFilasReporte + 1, (i) => ejemplo(id: 'c$i')),
    );
    await expectLater(
      generarReportePaciente(
        d,
        periodo,
        incluirSimuladas: true,
        generadoEn: DateTime.utc(2027, 1, 1, 12),
      ),
      throwsStateError,
    );
  });
}
