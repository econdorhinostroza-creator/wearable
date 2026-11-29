import 'package:test/test.dart';
import 'package:wearable_core/wearable_core.dart';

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
    final c = Crisis.fromJson({
      'id': 'c1',
      'paciente_id': 'p1',
      'inicio': '2026-11-23T13:12:03+00:00',
      'fin': null,
      'confianza': null,
      'revision': 'sin_revisar',
    });
    expect(c.fin, isNull);
    expect(c.confianza, isNull);
    expect(c.revision, EstadoRevision.sinRevisar);
  });

  test('Crisis terminada y confirmada', () {
    final c = Crisis.fromJson({
      'id': 'c1',
      'paciente_id': 'p1',
      'inicio': '2026-11-23T13:12:03+00:00',
      'fin': '2026-11-23T13:13:38+00:00',
      'confianza': 87,
      'revision': 'confirmada',
    });
    expect(c.fin!.difference(c.inicio).inSeconds, 95);
    expect(c.confianza, 87);
    expect(c.revision, EstadoRevision.confirmada);
  });

  test('Crisis: un JSON incompleto falla', () {
    expect(() => Crisis.fromJson({'id': 'c1'}), throwsA(isA<TypeError>()));
  });
}
