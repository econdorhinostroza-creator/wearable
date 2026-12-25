import 'package:test/test.dart';
import 'package:wearable_core/wearable_core.dart';

void main() {
  group('EDA', () {
    test('750 mV son 10 µS', () {
      expect(edaMicrosiemens(750), closeTo(10, 0.01));
    });
    test('545,5 mV son 1 µS', () {
      expect(edaMicrosiemens(545.5), closeTo(1, 0.01));
    });
    test('sin contacto (500 mV o menos) da null', () {
      expect(edaMicrosiemens(500), isNull);
      expect(edaMicrosiemens(300), isNull);
    });
    test('saturación (1000 mV o más) da null y no lanza error', () {
      expect(edaMicrosiemens(1000), isNull);
      expect(edaMicrosiemens(1200), isNull);
    });
    test('valores no numéricos dan null', () {
      expect(edaMicrosiemens(double.nan), isNull);
      expect(edaMicrosiemens(double.infinity), isNull);
    });
    test('ida y vuelta con las resistencias por defecto', () {
      for (final us in [0.5, 1.0, 10.0, 50.0]) {
        expect(edaMicrosiemens(edaMilivoltios(us))!, closeTo(us, 1e-6));
      }
    });
    test('con otras resistencias R4 y R13', () {
      for (final us in [0.5, 2.0, 8.0]) {
        final mv = edaMilivoltios(us, r4: 47000, r13: 220000);
        expect(edaMicrosiemens(mv, r4: 47000, r13: 220000)!, closeTo(us, 1e-6));
      }
    });
    test('resistencias inválidas lanzan error', () {
      expect(() => edaMicrosiemens(750, r4: 0), throwsArgumentError);
      expect(() => edaMicrosiemens(750, r13: -1), throwsArgumentError);
    });
  });

  group('Aceleración', () {
    test('magnitud de (3, 4, 0) es 5', () {
      expect(magnitudAcc(3, 4, 0), closeTo(5, 1e-9));
    });
    test('256 cuentas son cerca de 1 g', () {
      expect(accCuentasAG(256), closeTo(0.9984, 1e-4));
    });
  });

  group('Hora de Lima', () {
    test('13:12:03 UTC es 08:12:03 en Lima', () {
      final lima = utcALima(DateTime.utc(2026, 11, 23, 13, 12, 3));
      expect([lima.hour, lima.minute, lima.second], [8, 12, 3]);
    });
    test('03:00 UTC cruza al día anterior en Lima', () {
      final lima = utcALima(DateTime.utc(2026, 11, 23, 3, 0));
      expect([lima.day, lima.hour], [22, 22]);
    });
    test('horaLima recibe milisegundos desde la época', () {
      final ms = DateTime.utc(2026, 11, 23, 13, 12, 3).millisecondsSinceEpoch;
      final lima = horaLima(ms);
      expect([lima.hour, lima.minute, lima.second], [8, 12, 3]);
    });
  });
}
