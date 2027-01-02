import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_web/senal_en_vivo_datos.dart';

Map<String, dynamic> mensaje({int boot = 1, int inicio = 0}) => {
  'v': 1,
  'boot_id': boot,
  't_ms': List.generate(50, (i) => inicio + i * 20),
  'acc_x_g': List.filled(50, 3.0),
  'acc_y_g': List.filled(50, 4.0),
  'acc_z_g': List.filled(50, 0.0),
  'ppg_ir': List.generate(50, (i) => 100000 + i),
  'eda_us': List<double?>.filled(50, null),
};

TrozoEnVivo pequeno(
  int boot,
  List<int> tiempos, {
  List<double?>? ppg,
  List<double?>? ejeX,
  List<double?>? eda,
}) => TrozoEnVivo(
  bootId: boot,
  tMs: tiempos,
  accXG: ejeX ?? List.filled(tiempos.length, 3.0),
  accYG: List.filled(tiempos.length, 4.0),
  accZG: List.filled(tiempos.length, 0.0),
  ppgIr: ppg ?? List.filled(tiempos.length, 100000.0),
  edaUs: eda ?? List.filled(tiempos.length, null),
);

void main() {
  test('Contrato v1 de 50 muestras conserva EDA null', () {
    final trozo = TrozoEnVivo.desdeJson(mensaje(boot: 3, inicio: 1000));
    expect(trozo.bootId, 3);
    expect(trozo.tMs.length, 50);
    expect(trozo.tMs.last, 1980);
    expect(trozo.edaUs, everyElement(isNull));
  });

  test('Rechaza version desconocida o ausente', () {
    expect(
      () => TrozoEnVivo.desdeJson(mensaje()..['v'] = 2),
      throwsFormatException,
    );
    expect(
      () => TrozoEnVivo.desdeJson(mensaje()..remove('v')),
      throwsFormatException,
    );
  });

  test('Rechaza trozos sin 50 muestras y canales de longitud incorrecta', () {
    expect(
      () => TrozoEnVivo.desdeJson(mensaje()..['t_ms'] = [0, 20]),
      throwsFormatException,
    );
    expect(
      () => TrozoEnVivo.desdeJson(mensaje()..['ppg_ir'] = [10]),
      throwsFormatException,
    );
    expect(
      () => TrozoEnVivo.desdeJson(mensaje()..remove('eda_us')),
      throwsFormatException,
    );
  });

  test('Rechaza valores no validos y PPG no entero', () {
    expect(
      () =>
          TrozoEnVivo.desdeJson(mensaje()..['ppg_ir'] = List.filled(50, 1.25)),
      throwsFormatException,
    );
    expect(
      () => TrozoEnVivo.desdeJson(
        mensaje()..['acc_x_g'] = List.filled(50, double.nan),
      ),
      throwsFormatException,
    );
    expect(
      () =>
          TrozoEnVivo.desdeJson(mensaje()..['acc_y_g'] = List.filled(50, null)),
      throwsFormatException,
    );
  });

  test('Rechaza reloj no creciente y boot_id no entero', () {
    expect(
      () => TrozoEnVivo.desdeJson(mensaje()..['t_ms'] = List.filled(50, 20)),
      throwsFormatException,
    );
    expect(
      () => TrozoEnVivo.desdeJson(mensaje()..['boot_id'] = 1.5),
      throwsFormatException,
    );
  });

  test('BufferEnVivo recorta por ventana y descarta duplicados', () {
    final buf = BufferEnVivo(ventanaMs: 1000);
    expect(
      buf.agregar(pequeno(1, [0, 500, 500, 1000], ppg: [1, 2, 99, 3])),
      isTrue,
    );
    expect(buf.tMs, [0, 500, 1000]);
    expect(buf.ppgIr, [1.0, 2.0, 3.0]);
    expect(buf.agregar(pequeno(1, [200, 400])), isFalse);
    expect(buf.agregar(pequeno(1, [1800])), isTrue);
    expect(buf.tMs, [1000, 1800]);
  });

  test('Reinicio conserva lista de boots previos y rechaza atrasados', () {
    final buf = BufferEnVivo();
    buf.agregar(pequeno(12, [50000, 50020]));
    buf.agregar(pequeno(3, [0, 20], eda: [0.5, 0.6]));
    expect(buf.bootId, 3);
    expect(buf.tMs, [0, 20]);
    expect(buf.tieneEda, isTrue);
    expect(buf.agregar(pequeno(12, [60000, 60020])), isFalse);
    expect(buf.bootId, 3);
    expect(buf.tMs, [0, 20]);
    buf.limpiar();
    expect(buf.agregar(pequeno(12, [0, 20])), isTrue);
  });

  test('ppgSinMedia centra la senal y conserva null', () {
    final buf = BufferEnVivo();
    buf.agregar(pequeno(1, [0, 20, 40], ppg: [8388608, 8388618, null]));
    final centrada = buf.ppgSinMedia();
    expect(centrada[0], closeTo(-5, 1e-6));
    expect(centrada[1], closeTo(5, 1e-6));
    expect(centrada[2], isNull);
  });

  test('accMagnitudG calcula la norma y preserva huecos null', () {
    final buf = BufferEnVivo();
    buf.agregar(pequeno(1, [0, 20], ejeX: [3.0, null]));
    expect(buf.accMagnitudG(), [5.0, null]);
  });

  test('El trazo se corta en saltos mayores que 40 ms', () {
    expect(haySaltoTiempo(0, 20), isFalse);
    expect(haySaltoTiempo(0, 40), isFalse);
    expect(haySaltoTiempo(0, 60), isTrue);
    expect(haySaltoTiempo(980, 2000), isTrue);
  });

  test('calcularEstadoEnVivo cubre esperando, enVivo y sinSenal', () {
    final ahora = DateTime.utc(2026, 12, 29, 17, 0, 10);
    expect(
      calcularEstadoEnVivo(ultimoRecibido: null, ahora: ahora),
      EstadoEnVivo.esperando,
    );
    expect(
      calcularEstadoEnVivo(
        ultimoRecibido: ahora.subtract(const Duration(seconds: 3)),
        ahora: ahora,
      ),
      EstadoEnVivo.enVivo,
    );
    expect(
      calcularEstadoEnVivo(
        ultimoRecibido: ahora.subtract(const Duration(seconds: 6)),
        ahora: ahora,
      ),
      EstadoEnVivo.sinSenal,
    );
  });
}
