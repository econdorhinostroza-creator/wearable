import 'package:test/test.dart';
import 'package:wearable_core/wearable_core.dart';

Map<String, dynamic> filaCrisis({Map<String, dynamic>? cambios}) => {
      'id': 'c1',
      'paciente_id': 'p1',
      'dispositivo_id': 'd1',
      'boot_id': 3,
      't_ms_inicio': 604800000,
      'inicio': '2026-11-23T13:12:03+00:00',
      'fin': null,
      'confianza': null,
      'origen': 'real',
      'revision': 'sin_revisar',
      'inicio_corregido': null,
      'fin_corregido': null,
      'revisada_por': null,
      'revisada_en': null,
      'nota': null,
      ...?cambios,
    };

void main() {
  test('Perfil: ida y vuelta de JSON', () {
    final json = {'id': 'u1', 'rol': 'enfermero', 'nombre': 'Rosa M.'};
    final perfil = Perfil.fromJson(json);
    expect(perfil.rol, Rol.enfermero);
    expect(perfil.toJson(), json);
  });

  test('Perfil: un rol desconocido falla', () {
    final json = {'id': 'u1', 'rol': 'visitante', 'nombre': 'X'};
    expect(() => Perfil.fromJson(json), throwsFormatException);
  });

  test('Crisis en curso: fin y confianza vacíos', () {
    final c = Crisis.fromJson(filaCrisis());
    expect(c.fin, isNull);
    expect(c.confianza, isNull);
    expect(c.revision, EstadoRevision.sinRevisar);
    expect(c.origen, Origen.real);
    expect(c.dispositivoId, 'd1');
    expect(c.bootId, 3);
    expect(c.tMsInicio, 604800000);
  });

  test('Crisis terminada, simulada y confirmada', () {
    final c = Crisis.fromJson(filaCrisis(cambios: {
      'fin': '2026-11-23T13:13:38+00:00',
      'confianza': 87,
      'origen': 'simulada',
      'revision': 'confirmada',
      'revisada_por': 'u2',
      'revisada_en': '2026-11-23T14:00:00+00:00',
      'nota': 'Inicio algo antes',
    }));
    expect(c.fin!.difference(c.inicio).inSeconds, 95);
    expect(c.confianza, 87);
    expect(c.origen, Origen.simulada);
    expect(c.revision, EstadoRevision.confirmada);
    expect(c.revisadaPor, 'u2');
    expect(c.nota, 'Inicio algo antes');
  });

  test('Crisis: toJson conserva todos los campos', () {
    final fila = filaCrisis(cambios: {
      'fin': '2026-11-23T13:13:38.000Z',
      'confianza': 87,
      'inicio': '2026-11-23T13:12:03.000Z',
    });
    final json = Crisis.fromJson(fila).toJson();
    expect(json['dispositivo_id'], 'd1');
    expect(json['boot_id'], 3);
    expect(json['t_ms_inicio'], 604800000);
    expect(json['origen'], 'real');
    expect(json['inicio'], '2026-11-23T13:12:03.000Z');
    expect(json['fin'], '2026-11-23T13:13:38.000Z');
  });

  test('Crisis: toJsonInsertar cumple la política crisis_insertar', () {
    // Aunque el objeto venga con una revisión, al insertar se fuerza el estado inicial.
    final c = Crisis.fromJson(filaCrisis(cambios: {
      'revision': 'confirmada',
      'revisada_por': 'u2',
    }));
    final json = c.toJsonInsertar();
    expect(json['revision'], 'sin_revisar');
    expect(json['revisada_por'], isNull);
    expect(json.containsKey('revisada_por'), isTrue);
    expect(json['dispositivo_id'], 'd1');
    expect(json['boot_id'], 3);
    expect(json['t_ms_inicio'], 604800000);
    expect(json['origen'], 'real');
    expect(json.containsKey('inicio_corregido'), isFalse);
    expect(json.containsKey('nota'), isFalse);
  });

  test('Crisis: sin id no manda la clave id al insertar', () {
    final c = Crisis(
      pacienteId: 'p1',
      dispositivoId: 'd1',
      bootId: 1,
      tMsInicio: 1000,
      inicio: DateTime.utc(2026, 11, 23, 13),
    );
    expect(c.toJsonInsertar().containsKey('id'), isFalse);
    expect(c.toJsonInsertar()['revision'], 'sin_revisar');
  });

  test('Crisis: un JSON incompleto falla', () {
    expect(() => Crisis.fromJson({'id': 'c1'}), throwsA(isA<TypeError>()));
  });

  test('Crisis: un origen desconocido falla', () {
    expect(
      () => Crisis.fromJson(filaCrisis(cambios: {'origen': 'otro'})),
      throwsFormatException,
    );
  });
}
