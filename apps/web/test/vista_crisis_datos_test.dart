import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_core/wearable_core.dart';
import 'package:wearable_web/vista_crisis_datos.dart';

void main() {
  test('objetoDesdeRutaStorage quita el prefijo senales/', () {
    expect(objetoDesdeRutaStorage('senales/P-007/E01.sub.json'), 'P-007/E01.sub.json');
    expect(objetoDesdeRutaStorage('P-007/E01.sub.json'), 'P-007/E01.sub.json');
  });

  test('SenalSub.fromJson lee contrato v1 y maneja EDA vacia (E12)', () {
    final sub = SenalSub.fromJson({
      'version': 1, 'formato': 'min_max_por_cubeta', 'paciente': 'P-007',
      'id_evento': 'E12', 't_ms_inicio_crisis': 200000, 't_desde_ms': 80000,
      't_hasta_ms': 1100000, 't_ms': [190000, 200000, 210000],
      'unidades': {'acc_mag_g': 'g', 'eda_us': 'uS'},
      'canales': {
        'acc_mag_g': {'min': [0.9, 1.1, 0.8], 'max': [1.0, 2.5, 1.2]},
        'ppg_ir': {'min': [8388508, 8388608, null], 'max': [8388708, 8388808, null]},
        'eda_us': {'min': [null, null, null], 'max': [null, null, null]},
      },
    });
    expect(sub.tiemposRelativosSeg, [-10.0, 0.0, 10.0]);
    expect(sub.canal('acc_mag_g').rango(), (0.8, 2.5));
    expect(sub.canal('eda_us').tieneDatos, isFalse);
    expect(sub.canal('eda_us').rango(), isNull);
  });

  test('SenalSub.fromJson rechaza version distinta de 1', () {
    expect(
      () => SenalSub.fromJson({'version': 2, 't_ms_inicio_crisis': 0, 't_desde_ms': 0, 't_hasta_ms': 1000}),
      throwsFormatException,
    );
  });

  test('CanalMinMax.centradoMedia resta la media y respeta nulls', () {
    const ppg = CanalMinMax(min: [90, 110, null], max: [110, 130, null]);
    final c = ppg.centradoMedia();
    expect(c.min, [-20.0, 0.0, null]);
    expect(c.max, [0.0, 20.0, null]);
  });

  test('calcularFases calcula 3 fases y soporta crisis sin fin', () {
    final cerrada = calcularFases(xMin: ventanaInicioSeg, xMax: ventanaFinSeg, inicioSeg: 0, finSeg: 85);
    expect(cerrada.enCurso, isFalse);
    expect(cerrada.preIctal.duracionSeg, 120);
    expect(cerrada.ictal!.duracionSeg, 85);
    expect(cerrada.postIctal!.duracionSeg, 815);
    final abierta = calcularFases(xMin: ventanaInicioSeg, xMax: ventanaFinSeg, inicioSeg: 10, finSeg: null);
    expect(abierta.enCurso, isTrue);
    expect(abierta.preIctal.duracionSeg, 130);
    expect(abierta.ictal, isNull);
  });

  test('construirPayloadRevision limpia nota y valida fin posterior a inicio', () {
    final t0 = DateTime.utc(2026, 12, 20, 10, 0, 0);
    final t1 = DateTime.utc(2026, 12, 20, 10, 1, 20);
    final p = construirPayloadRevision(
      revision: EstadoRevision.confirmada, revisadaPor: 'user-1',
      revisadaEn: t1, inicioCorregido: t0, finCorregido: t1, nota: '   ',
    );
    expect(p['revision'], 'confirmada');
    expect(p['nota'], isNull);
    expect(p['inicio_corregido'], '2026-12-20T10:00:00.000Z');
    expect(
      () => construirPayloadRevision(
        revision: EstadoRevision.confirmada, revisadaPor: 'user-1',
        revisadaEn: t1, inicioCorregido: t1, finCorregido: t0,
      ),
      throwsArgumentError,
    );
  });
}