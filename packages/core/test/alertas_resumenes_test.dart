import 'package:test/test.dart';
import 'package:wearable_core/wearable_core.dart';

void main() {
  test('Alerta: vista por el enfermero', () {
    final a = Alerta.fromJson({
      'id': 'a1',
      'crisis_id': 'c1',
      'destinatario_id': 'u1',
      'canal': 'push',
      'enviada_en': '2026-11-23T13:12:18+00:00',
      'visto_en': '2026-11-23T13:12:40+00:00',
      'escalada_en': null,
      'falsa_alarma_en': null,
    });
    expect(a.canal, Canal.push);
    expect(a.vistoEn!.difference(a.enviadaEn).inSeconds, 22);
    expect(a.escaladaEn, isNull);
  });

  test('Alerta: un canal desconocido falla', () {
    expect(
      () => Alerta.fromJson({
        'id': 'a1',
        'crisis_id': 'c1',
        'canal': 'paloma',
        'enviada_en': '2026-11-23T13:12:18+00:00',
      }),
      throwsFormatException,
    );
  });

  test('Resumen: la EDA puede llegar como entero', () {
    final r = Resumen.fromJson({
      'dispositivo_id': 'd1',
      'boot_id': 1,
      't_ms': 60000,
      'momento': '2026-11-23T13:12:00+00:00',
      'fc_lpm': 72,
      'eda_us': 2,
      'actividad': 0.4,
      'calidad_ppg': true,
      'calidad_eda': true,
      'calidad_acc': true,
    });
    expect(r.edaUs, 2.0);
    expect(r.fcLpm, 72);
  });

  test('Resumen: sin señales llegan en vacío', () {
    final r = Resumen.fromJson({
      'dispositivo_id': 'd1',
      'boot_id': 1,
      't_ms': 120000,
      'momento': '2026-11-23T13:13:00+00:00',
    });
    expect(r.fcLpm, isNull);
    expect(r.calidadEda, isNull);
  });
}
