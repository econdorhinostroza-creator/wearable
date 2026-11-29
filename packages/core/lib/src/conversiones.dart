import 'dart:math';

/// Gramos por cuenta del acelerómetro ADXL345 (≈3,9 mg). A confirmar con Ariana.
const double gPorCuenta = 0.0039;

/// Convierte la lectura de EDA en mV a microsiemens (µS).
/// Deducida de la ficha: 545,5 mV = 1 µS y 750 mV = 10 µS (R = 100 kΩ).
double edaMvAMicroSiemens(double mv) {
  if (mv <= 500) return 0.0;
  if (mv >= 1000) {
    throw ArgumentError.value(mv, 'mv', 'Debe ser menor que 1000 mV');
  }
  final y = mv / 500 - 1;
  return 10 * y / (1 - y);
}

/// Operación inversa: de µS a mV.
double microSiemensAEdaMv(double us) {
  if (us <= 0) return 500.0;
  final x = us / 10;
  return 500 * (1 + x / (1 + x));
}

/// Cuentas del ADXL345 a g.
double accCuentasAG(int cuentas) => cuentas * gPorCuenta;

/// Magnitud del vector de aceleración.
double magnitudAcc(double x, double y, double z) => sqrt(x * x + y * y + z * z);

/// Hora UTC a hora de Lima (UTC-5, sin horario de verano).
/// Devuelve un DateTime cuyos campos (hour, minute...) son la hora de Lima.
DateTime utcALima(DateTime t) => t.toUtc().subtract(const Duration(hours: 5));
