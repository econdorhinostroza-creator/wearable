import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_core/wearable_core.dart';
import 'package:wearable_web/patrones.dart';

Crisis crisis({EstadoRevision revision = EstadoRevision.sinRevisar, DateTime? corregido}) => Crisis(
      pacienteId: 'p1',
      dispositivoId: 'd1',
      bootId: 1,
      tMsInicio: 1000,
      inicio: DateTime.utc(2026, 12, 14, 13, 12),
      revision: revision,
      inicioCorregido: corregido,
    );

void main() {
  test('mapa de calor: lunes 08:12 en Lima', () {
    final mapa = mapaCalor([DateTime.utc(2026, 12, 14, 13, 12)]);
    expect(mapa[0][8], 1);
  });

  test('mapa de calor: 03:00 UTC del lunes es domingo 22:00 en Lima', () {
    final mapa = mapaCalor([DateTime.utc(2026, 12, 14, 3, 0)]);
    expect(mapa[6][22], 1);
    expect(mapa[0][3], 0);
  });

  test('mapa de calor: suma varias crisis de la misma casilla', () {
    final mapa = mapaCalor([
      DateTime.utc(2026, 12, 14, 13, 0),
      DateTime.utc(2026, 12, 21, 13, 30),
    ]);
    expect(mapa[0][8], 2);
  });

  test('crisis por mes: últimos 3 meses y frontera en hora de Lima', () {
    final meses = crisisPorMes(
      [
        DateTime.utc(2026, 12, 5, 15),
        DateTime.utc(2026, 12, 10, 15),
        DateTime.utc(2026, 12, 1, 3), // 30 de noviembre, 22:00 en Lima
        DateTime.utc(2026, 11, 20, 15),
        DateTime.utc(2026, 8, 1, 15), // fuera de la ventana
      ],
      ahora: DateTime.utc(2026, 12, 19, 12),
      meses: 3,
    );
    expect(meses.map((m) => m.etiqueta).toList(), ['2026-10', '2026-11', '2026-12']);
    expect(meses.map((m) => m.cantidad).toList(), [0, 2, 2]);
  });

  test('crisis por mes: cruza el cambio de año', () {
    final meses = crisisPorMes([], ahora: DateTime.utc(2026, 2, 10), meses: 4);
    expect(meses.map((m) => m.etiqueta).toList(), ['2025-11', '2025-12', '2026-01', '2026-02']);
  });

  test('duración de la crisis', () {
    final inicio = DateTime.utc(2026, 12, 14, 13, 12, 3);
    expect(duracionTexto(inicio, null), 'en curso');
    expect(duracionTexto(inicio, inicio.add(const Duration(seconds: 95))), '01:35');
    expect(duracionTexto(inicio, inicio.add(const Duration(seconds: 3725))), '1:02:05');
  });

  test('el falso positivo no cuenta para los patrones', () {
    expect(cuentaParaPatrones(crisis()), true);
    expect(cuentaParaPatrones(crisis(revision: EstadoRevision.confirmada)), true);
    expect(cuentaParaPatrones(crisis(revision: EstadoRevision.falsoPositivo)), false);
  });

  test('si hay inicio corregido, se usa ese', () {
    final corregido = DateTime.utc(2026, 12, 14, 13, 10);
    expect(inicioEfectivo(crisis(corregido: corregido)), corregido);
    expect(inicioEfectivo(crisis()), DateTime.utc(2026, 12, 14, 13, 12));
  });

  test('textos de la revisión', () {
    expect(textoRevision(EstadoRevision.sinRevisar), 'Sin revisar');
    expect(textoRevision(EstadoRevision.falsoPositivo), 'Falso positivo');
  });
}
