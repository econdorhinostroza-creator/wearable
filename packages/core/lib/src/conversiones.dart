import 'dart:math';

/// Gramos por cuenta del acelerómetro ADXL345 (≈3,9 mg). A confirmar con firmware.
const double gPorCuenta = 0.0039;

/// Resistencias R4 y R13 del circuito de EDA, en ohmios (valores del plan).
const double r4Defecto = 100000;
const double r13Defecto = 100000;

/// Convierte la lectura de EDA en mV a microsiemens (µS).
///
/// Invierte la fórmula del plan: V = 0,5 + 0,5·R4 / (10⁶/G + R13), con V en
/// voltios y G en µS. Con R4 = R13 = 100 kΩ, 545,5 mV son 1 µS y 750 mV son 10 µS.
///
/// Devuelve `null` (sin lanzar error) si no hay contacto (500 mV o menos), si la
/// lectura satura (el denominador se anula, 1000 mV con R4 = R13) o si no es un
/// número finito.
double? edaMicrosiemens(
  double mv, {
  double r4 = r4Defecto,
  double r13 = r13Defecto,
}) {
  if (r4 <= 0 || r13 < 0) {
    throw ArgumentError('r4 debe ser positiva y r13 no negativa');
  }
  if (!mv.isFinite) return null;
  final y = (mv - 500) / 500; // y = R4 / (10⁶/G + R13)
  if (y <= 0) return null;
  final unoSobreG = r4 / y - r13; // = 10⁶ / G
  if (unoSobreG <= 0) return null;
  return 1e6 / unoSobreG;
}

/// Operación inversa: de µS a mV. Sin contacto (µS ≤ 0 o no finito) da 500 mV.
double edaMilivoltios(
  double us, {
  double r4 = r4Defecto,
  double r13 = r13Defecto,
}) {
  if (!us.isFinite || us <= 0) return 500.0;
  return 500 + 500 * r4 / (1e6 / us + r13);
}

/// Cuentas del ADXL345 a g.
double accCuentasAG(int cuentas) => cuentas * gPorCuenta;

/// Magnitud del vector de aceleración.
double magnitudAcc(double x, double y, double z) => sqrt(x * x + y * y + z * z);

/// Hora UTC a hora de Lima (UTC-5, sin horario de verano).
/// Devuelve un DateTime con isUtc == true y las componentes de hora de Lima.
/// Solo sirve para presentación: no representa el instante original y no debe
/// serializarse a ISO ni usarse para almacenar o comparar instantes UTC.
DateTime utcALima(DateTime t) => t.toUtc().subtract(const Duration(hours: 5));

/// Milisegundos desde la época (UTC) a hora de Lima.
DateTime horaLima(int epochMsUtc) =>
    utcALima(DateTime.fromMillisecondsSinceEpoch(epochMsUtc, isUtc: true));

/// Formatea un instante como HH:mm en la hora de Lima.
String formatoHoraLima(DateTime instante) {
  final hora = utcALima(instante);
  final hh = hora.hour.toString().padLeft(2, '0');
  final mm = hora.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}
