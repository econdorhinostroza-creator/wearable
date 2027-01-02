import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'aviso_sesion.dart';
import 'router.dart';
import 'sesion.dart';

const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'http://127.0.0.1:54321',
);
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
  await sesion.restaurar();
  runApp(const AppWeb());
}

class AppWeb extends StatelessWidget {
  const AppWeb({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Wearable FBTCS',
    routerConfig: router,
    builder: (context, child) =>
        AvisoSesion(sesion: sesion, child: child ?? const SizedBox.shrink()),
    theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
  );
}
