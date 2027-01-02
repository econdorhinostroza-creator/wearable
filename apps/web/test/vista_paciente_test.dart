import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wearable_core/wearable_core.dart';
import 'package:wearable_web/paciente_datos.dart';
import 'package:wearable_web/vista_paciente.dart';

class FuenteFalsa implements FuentePaciente {
  @override
  String? usuarioActual = 'u1';
  final cambios = StreamController<String?>.broadcast();
  final cargas = <Completer<DatosPaciente?>>[];

  @override
  Stream<String?> get cambiosSesion => cambios.stream;

  @override
  Future<DatosPaciente?> cargar(PeriodoPaciente periodo) {
    final c = Completer<DatosPaciente?>();
    cargas.add(c);
    return c.future;
  }

  void cambiar(String? usuario) {
    usuarioActual = usuario;
    cambios.add(usuario);
  }
}

DatosPaciente datos(String usuario, String codigo) => DatosPaciente(
  usuarioId: usuario,
  paciente: Paciente(id: usuario, codigo: codigo),
  crisis: [],
  falsasAlarmas: [],
);

void main() {
  testWidgets(
    'Una carga antigua no vuelve a mostrar datos tras cambiar de cuenta',
    (tester) async {
      final fuente = FuenteFalsa();
      await tester.pumpWidget(MaterialApp(home: VistaPaciente(fuente: fuente)));
      expect(fuente.cargas.length, 1);
      fuente.cambiar('u2');
      await tester.pump();
      expect(fuente.cargas.length, 2);
      fuente.cargas[1].complete(datos('u2', 'P-008'));
      await tester.pumpAndSettle();
      expect(find.text('Mis registros · P-008'), findsOneWidget);
      fuente.cargas[0].complete(datos('u1', 'P-007'));
      await tester.pumpAndSettle();
      expect(find.text('Mis registros · P-007'), findsNothing);
      expect(find.text('Mis registros · P-008'), findsOneWidget);
      fuente.cambiar(null);
      await tester.pumpAndSettle();
      expect(find.text('Mis registros · P-008'), findsNothing);
      expect(find.text('Descargar PDF'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await fuente.cambios.close();
    },
  );

  testWidgets('Rechaza una respuesta de cuenta distinta', (tester) async {
    final fuente = FuenteFalsa();
    await tester.pumpWidget(MaterialApp(home: VistaPaciente(fuente: fuente)));
    fuente.cargas[0].complete(datos('u2', 'P-008'));
    await tester.pumpAndSettle();
    expect(find.text('Mis registros · P-008'), findsNothing);
    expect(find.text('Reintentar'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await fuente.cambios.close();
  });
}
