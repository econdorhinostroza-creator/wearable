import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_web/senal_en_vivo_datos.dart';

void main() {
  test('desdeJson rellena EDA con null cuando no llega', () {
    final trozo = TrozoEnVivo.desdeJson({
      'boot_id': 3,
      't_ms': [1000, 1020],
      'acc_x_g': [0.0, 0.5],
      'acc_y_g': [0.0, 0.0],
      'acc_z_g': [1.0, 1.0],
      'ppg_ir': [100000, 100050],
    });
    expect(trozo.bootId, 3);
    expect(trozo.edaUs, [null, null]);
  });

  test('desdeJson rechaza canal con distinta longitud', () {
    expect(
      () => TrozoEnVivo.desdeJson({
        'boot_id': 1,
        't_ms': [0, 20],
        'ppg_ir': [10],
      }),
      throwsFormatException,
    );
  });

  test('BufferEnVivo recorta por ventana y descarta duplicados', () {
    final buf = BufferEnVivo(ventanaMs: 1000);
    expect(
      buf.agregar(TrozoEnVivo.desdeJson({
        'boot_id': 1,
        't_ms': [0, 500, 500, 1000],
        'ppg_ir': [1, 2, 99, 3],
      })),
      isTrue,
    );
    expect(buf.tMs, [0, 500, 1000]);
    expect(buf.ppgIr, [1.0, 2.0, 3.0]);

    // Trozo retrasado no borra ni agrega
    expect(
      buf.agregar(TrozoEnVivo.desdeJson({
        'boot_id': 1,
        't_ms': [200, 400],
        'ppg_ir': [7, 8],
      })),
      isFalse,
    );
    expect(
      buf.agregar(TrozoEnVivo.desdeJson({
        'boot_id': 1,
        't_ms': [1800],
        'ppg_ir': [4],
      })),
      isTrue,
    );
    expect(buf.tMs, [1000, 1800]);
  });

  test('BufferEnVivo reinicia al cambiar boot_id', () {
    final buf = BufferEnVivo();
    buf.agregar(TrozoEnVivo.desdeJson({
      'boot_id': 1,
      't_ms': [50000, 50020],
      'eda_us': [1.2, 1.3],
    }));
    buf.agregar(TrozoEnVivo.desdeJson({
      'boot_id': 2,
      't_ms': [0, 20],
      'eda_us': [0.5, 0.6],
    }));
    expect(buf.bootId, 2);
    expect(buf.tMs, [0, 20]);
    expect(buf.tieneEda, isTrue);
  });

  test('ppgSinMedia centra la senal sin depender del offset', () {
    final buf = BufferEnVivo();
    buf.agregar(TrozoEnVivo.desdeJson({
      'boot_id': 1,
      't_ms': [0, 20, 40],
      'ppg_ir': [8388608, 8388618, null],
    }));
    final centrada = buf.ppgSinMedia();
    expect(centrada[0], closeTo(-5.0, 1e-6));
    expect(centrada[1], closeTo(5.0, 1e-6));
    expect(centrada[2], isNull);
  });

  test('accMagnitudG calcula la norma y preserva huecos null', () {
    final buf = BufferEnVivo();
    buf.agregar(TrozoEnVivo.desdeJson({
      'boot_id': 1,
      't_ms': [0, 20],
      'acc_x_g': [3.0, null],
      'acc_y_g': [4.0, 1.0],
      'acc_z_g': [0.0, 1.0],
    }));
    final mag = buf.accMagnitudG();
    expect(mag[0], closeTo(5.0, 1e-6));
    expect(mag[1], isNull);
  });

  test('calcularEstadoEnVivo cubre esperando, enVivo y sinSenal', () {
    final ahora = DateTime.utc(2026, 12, 29, 17, 0, 10);
    expect(calcularEstadoEnVivo(ultimoRecibido: null, ahora: ahora), EstadoEnVivo.esperando);
    expect(
      calcularEstadoEnVivo(ultimoRecibido: ahora.subtract(const Duration(seconds: 3)), ahora: ahora),
      EstadoEnVivo.enVivo,
    );
    expect(
      calcularEstadoEnVivo(ultimoRecibido: ahora.subtract(const Duration(seconds: 6)), ahora: ahora),
      EstadoEnVivo.sinSenal,
    );
  });
}