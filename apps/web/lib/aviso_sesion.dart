import 'package:material_ui/material_ui.dart';

import 'sesion.dart';

/// Avisos visibles también si el router devuelve al usuario al login.
class AvisoSesion extends StatelessWidget {
  const AvisoSesion({super.key, required this.sesion, required this.child});

  final Sesion sesion;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sesion,
    builder: (context, _) {
      final aviso = sesion.aviso;
      final colores = Theme.of(context).colorScheme;
      return Column(
        children: [
          if (aviso == null)
            const SizedBox.shrink()
          else
            Material(
              color: colores.errorContainer,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          aviso,
                          style: TextStyle(color: colores.onErrorContainer),
                        ),
                      ),
                      if (sesion.avisoReintentable && sesion.tieneSesion)
                        TextButton(
                          onPressed: sesion.operacionEnCurso
                              ? null
                              : sesion.reintentar,
                          child: const Text('Reintentar'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(child: child),
        ],
      );
    },
  );
}
