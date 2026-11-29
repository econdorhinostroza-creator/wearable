import 'package:test/test.dart';
import 'package:wearable_core/wearable_core.dart';

void main() {
  group('EDA', () {
    test('750 mV son 10 µS', () {
      expect(edaMvAMicroSiemens(750), closeTo(10, 0.01));
    });
    test('545,5 mV son 1 µS', () {
      expect(edaMvAMicroSiemens(545.5), closeTo(1, 0.01));
    });
    test('500 mV (sin contacto) son 0 µS', () {
      expect(edaMvAMicroSiemens(500), 0.0);
    });
    test('1000 mV o más es un valor inválido', () {
      expect(() => edaMvAMicroSiemens(1000), throwsArgumentError);
    });
    test('ida y vuelta mV <-> µS', () {
      for (final us in [0.5, 1.0, 10.0, 50.0]) {
        expect(edaMvAMicroSiemens(microSiemensAEdaMv(us)), closeTo(us, 1e-6));
      }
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
  });
}
