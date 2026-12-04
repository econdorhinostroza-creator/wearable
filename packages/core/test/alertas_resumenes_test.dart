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

  test('Alerta: toJson manda el id y las fechas en UTC', () {
    final a = Alerta(
      id: 'a1',
      crisisId: 'c1',
      canal: Canal.sms,
      enviadaEn: DateTime.utc(2026, 11, 23, 13, 12, 18),
    );
    final json = a.toJson();
    expect(json['id'], 'a1');
    expect(json['crisis_id'], 'c1');
    expect(json['canal'], 'sms');
    expect(json['enviada_en'], '2026-11-23T13:12:18.000Z');
    expect(json['visto_en'], isNull);
    expect(json['destinatario_id'], isNull);
  });

  test('Alerta: ida y vuelta de JSON', () {
    final original = Alerta(
      id: 'a1',
      crisisId: 'c1',
      canal: Canal.push,
      destinatarioId: 'u1',
      enviadaEn: DateTime.utc(2026, 11, 23, 13, 12, 18),
      vistoEn: DateTime.utc(2026, 11, 23, 13, 12, 40),
    );
    final copia = Alerta.fromJson(original.toJson());
    expect(copia.toJson(), original.toJson());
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

  test('Resumen: toJson trae la clave natural y los vacíos como null', () {
    final r = Resumen(
      dispositivoId: 'd1',
      bootId: 2,
      tMs: 60000,
      momento: DateTime.utc(2026, 11, 23, 13, 12),
      fcLpm: 72,
    );
    final json = r.toJson();
    expect(json['dispositivo_id'], 'd1');
    expect(json['boot_id'], 2);
    expect(json['t_ms'], 60000);
    expect(json['momento'], '2026-11-23T13:12:00.000Z');
    expect(json['fc_lpm'], 72);
    expect(json['eda_us'], isNull);
    expect(json.containsKey('calidad_eda'), isTrue);
  });

  test('Resumen: ida y vuelta de JSON', () {
    final original = Resumen(
      dispositivoId: 'd1',
      bootId: 2,
      tMs: 60000,
      momento: DateTime.utc(2026, 11, 23, 13, 12),
      fcLpm: 72,
      edaUs: 2.5,
      actividad: 0.4,
      calidadPpg: true,
      calidadEda: false,
      calidadAcc: true,
    );
    expect(Resumen.fromJson(original.toJson()).toJson(), original.toJson());
  });
}
