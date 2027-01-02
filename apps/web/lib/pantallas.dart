import 'package:material_ui/material_ui.dart';

import 'sesion.dart';

class PantallaLogin extends StatefulWidget {
  const PantallaLogin({super.key});

  @override
  State<PantallaLogin> createState() => _PantallaLoginState();
}

class _PantallaLoginState extends State<PantallaLogin> {
  final _correo = TextEditingController();
  final _clave = TextEditingController();
  String? _error;
  bool _cargando = false;

  Future<void> _entrar() async {
    if (_cargando || sesion.tieneSesion) return;
    setState(() {
      _cargando = true;
      _error = null;
    });
    final error = await sesion.iniciarSesion(_correo.text.trim(), _clave.text);
    if (!mounted) return;
    setState(() {
      _cargando = false;
      _error = error;
    });
  }

  @override
  void dispose() {
    _correo.dispose();
    _clave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sesion,
    builder: (context, _) => Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Wearable FBTCS',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 24),
                if (sesion.tieneSesion && !_cargando) ...[
                  const Text(
                    'Tu sesión está guardada. Reintenta cargar el perfil '
                    'o cierra sesión para cambiar de cuenta.',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: sesion.operacionEnCurso
                        ? null
                        : () async {
                            setState(() => _error = null);
                            await sesion.cerrarSesion();
                          },
                    child: const Text('Cerrar sesión'),
                  ),
                ] else ...[
                  TextField(
                    controller: _correo,
                    decoration: const InputDecoration(labelText: 'Correo'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _clave,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Contraseña'),
                    onSubmitted: (_) => _entrar(),
                  ),
                  if (_error != null && _error != sesion.aviso) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _cargando || sesion.operacionEnCurso
                        ? null
                        : _entrar,
                    child: Text(_cargando ? 'Entrando...' : 'Entrar'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Pantalla provisional de cada rol (los paneles reales son del Sprint 2).
class PantallaRol extends StatelessWidget {
  const PantallaRol({super.key, required this.titulo});

  final String titulo;

  @override
  Widget build(BuildContext context) {
    final perfil = sesion.perfil;
    return Scaffold(
      appBar: AppBar(
        title: Text(titulo),
        actions: [
          TextButton(
            onPressed: sesion.cerrarSesion,
            child: const Text('Salir'),
          ),
        ],
      ),
      body: Center(
        child: Text(
          'Hola, ${perfil?.nombre ?? ''} (${perfil?.rol.valor ?? ''})',
        ),
      ),
    );
  }
}
