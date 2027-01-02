import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wearable_web/senal_en_vivo.dart';
import 'package:wearable_web/senal_en_vivo_conexion.dart';

class ConexionFalsa implements ConexionSenalEnVivo {
  late void Function(Map<String, dynamic>) recibir;
  late void Function(EstadoCanalSenal) estado;
  String? paciente;
  bool cerrada = false;

  @override
  Future<void> conectar({
    required String codigoPaciente,
    required void Function(Map<String, dynamic>) recibir,
    required void Function(EstadoCanalSenal) estado,
  }) async {
    paciente = codigoPaciente;
    this.recibir = recibir;
    this.estado = estado;
  }

  @override
  Future<void> cerrar() async {
    cerrada = true;
  }
}

Map<String, dynamic> paquete({int inicio = 0, int boot = 1, int v = 1}) => {
  'v': v,
  'boot_id': boot,
  't_ms': List.generate(50, (i) => inicio + i * 20),
  'acc_x_g': List.filled(50, 3.0),
  'acc_y_g': List.filled(50, 4.0),
  'acc_z_g': List.filled(50, 0.0),
  'ppg_ir': List.generate(50, (i) => 100000 + i),
  'eda_us': List.filled(50, 2.0),
};

void main() {
  test('La configuracion real exige canal privado y Presence', () {
    expect(configuracionCanalSenal.private, isTrue);
    expect(configuracionCanalSenal.enabled, isTrue);
  });

  testWidgets('DEMO no tiene codigo del paciente ni estado En vivo', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: VistaSenalEnVivo(
          codigoPaciente: 'P-007',
          conectarAlIniciar: false,
        ),
      ),
    );
    expect(find.text('Senal del paciente · P-007'), findsOneWidget);
    expect(find.text('Esperando senal'), findsOneWidget);

    await tester.tap(find.text('Iniciar demo'));
    await tester.pump();
    expect(find.text('DEMO'), findsOneWidget);
    expect(find.text('DEMO - Senales simuladas'), findsOneWidget);
    expect(find.textContaining('P-007'), findsNothing);
    expect(find.text('En vivo'), findsNothing);

    await tester.tap(find.text('Simular sin EDA'));
    await tester.pump();
    expect(find.text('Sin canal EDA en los datos recibidos.'), findsOneWidget);
    await tester.tap(find.text('Detener demo'));
    await tester.pump();
    expect(find.text('Esperando senal'), findsOneWidget);
    expect(find.text('DEMO'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Fallo de canal o Presence se muestra sin datos falsos', (
    tester,
  ) async {
    final canal = ConexionFalsa();
    await tester.pumpWidget(
      MaterialApp(
        home: VistaSenalEnVivo(
          codigoPaciente: 'P-007',
          crearConexion: () => canal,
        ),
      ),
    );
    await tester.pump();
    expect(canal.paciente, 'P-007');
    canal.recibir(paquete());
    await tester.pump();
    expect(find.text('En vivo'), findsNothing);

    canal.estado(EstadoCanalSenal.error);
    await tester.pump();
    expect(
      find.text('Error de conexion o permiso del canal privado'),
      findsOneWidget,
    );
    expect(find.text('Reintentar conexion'), findsOneWidget);
    expect(find.text('En vivo'), findsNothing);

    canal.estado(EstadoCanalSenal.falloPresence);
    await tester.pump();
    expect(find.text('No se pudo anunciar Presence'), findsOneWidget);
    expect(find.text('En vivo'), findsNothing);

    canal.estado(EstadoCanalSenal.sinSesion);
    await tester.pump();
    expect(find.text('Sesion no autorizada'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(canal.cerrada, isTrue);
  });

  testWidgets('Duplicados y versiones ajenas no prolongan En vivo', (
    tester,
  ) async {
    final canal = ConexionFalsa();
    var ahora = DateTime.utc(2027, 1, 1);
    await tester.pumpWidget(
      MaterialApp(
        home: VistaSenalEnVivo(
          codigoPaciente: 'P-007',
          crearConexion: () => canal,
          reloj: () => ahora,
        ),
      ),
    );
    await tester.pump();
    canal.estado(EstadoCanalSenal.conectado);
    canal.recibir(paquete());
    await tester.pump();
    expect(find.text('En vivo'), findsOneWidget);
    ahora = ahora.add(const Duration(seconds: 6));
    canal.recibir(paquete());
    canal.recibir(paquete(inicio: 1000, v: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Sin senal (>5 s)'), findsOneWidget);
    canal.recibir(paquete(inicio: 2000));
    await tester.pump();
    expect(find.text('En vivo'), findsOneWidget);
    canal.estado(EstadoCanalSenal.cerrado);
    await tester.pump();
    expect(find.text('En vivo'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('Demo limpia muestras reales e ignora callbacks anteriores', (
    tester,
  ) async {
    final canales = <ConexionFalsa>[];
    await tester.pumpWidget(
      MaterialApp(
        home: VistaSenalEnVivo(
          codigoPaciente: 'P-007',
          crearConexion: () {
            final canal = ConexionFalsa();
            canales.add(canal);
            return canal;
          },
        ),
      ),
    );
    await tester.pump();
    final primero = canales.single;
    primero.estado(EstadoCanalSenal.conectado);
    primero.recibir(paquete(boot: 99));
    primero.recibir(paquete(boot: 99, inicio: 1000));
    await tester.pump();
    expect(find.textContaining('muestras: 100'), findsOneWidget);
    await tester.tap(find.text('Iniciar demo'));
    await tester.pump();
    expect(primero.cerrada, isTrue);
    expect(find.textContaining('muestras: 50'), findsOneWidget);
    expect(find.textContaining('boot_id: 99'), findsNothing);

    primero.estado(EstadoCanalSenal.conectado);
    primero.recibir(paquete(boot: 99, inicio: 2000));
    await tester.pump();
    expect(find.text('DEMO'), findsOneWidget);
    expect(find.text('En vivo'), findsNothing);
    expect(find.textContaining('muestras: 50'), findsOneWidget);

    await tester.tap(find.text('Detener demo'));
    await tester.pump();
    await tester.pump();
    expect(canales.length, 2);
    expect(find.textContaining('muestras: 0'), findsOneWidget);
    expect(find.text('En vivo'), findsNothing);
    canales.last.estado(EstadoCanalSenal.conectado);
    await tester.pump();
    expect(find.text('Esperando senal'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
