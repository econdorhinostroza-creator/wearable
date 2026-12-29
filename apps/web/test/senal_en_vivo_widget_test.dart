import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wearable_web/senal_en_vivo.dart';

void main() {
  testWidgets('VistaSenalEnVivo inicia en espera y activa modo demo', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: VistaSenalEnVivo(
          codigoPaciente: 'P-007',
          conectarAlIniciar: false,
        ),
      ),
    );

    expect(find.text('Senal en vivo · P-007'), findsOneWidget);
    expect(find.text('Esperando senal'), findsOneWidget);
    expect(find.text('Iniciar demo'), findsOneWidget);

    await tester.tap(find.text('Iniciar demo'));
    await tester.pump();

    expect(find.text('En vivo'), findsOneWidget);
    expect(find.text('Detener demo'), findsOneWidget);

    await tester.tap(find.text('Simular sin EDA'));
    await tester.pump();

    expect(find.text('Sin canal EDA en los datos recibidos.'), findsOneWidget);

    await tester.tap(find.text('Detener demo'));
    await tester.pump();
    expect(find.text('Esperando senal'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}