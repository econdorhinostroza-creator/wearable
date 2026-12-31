import 'package:test/test.dart';
import 'package:wearable_core/wearable_core.dart';

void main() {
  group('formatoHoraLima', () {
    test('05:00 UTC corresponde a 00:00 en Lima', () {
      final fecha = DateTime.utc(2026, 12, 31, 5, 0);
      expect(formatoHoraLima(fecha), '00:00');
    });

    test('04:59 UTC corresponde a 23:59 en Lima', () {
      final fecha = DateTime.utc(2026, 12, 31, 4, 59);
      expect(formatoHoraLima(fecha), '23:59');
    });

    test('Completa horas y minutos con ceros', () {
      final fecha = DateTime.utc(2026, 12, 31, 6, 5);
      expect(formatoHoraLima(fecha), '01:05');
    });
  });
}
