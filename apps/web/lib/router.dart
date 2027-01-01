import 'package:go_router/go_router.dart';
import 'package:wearable_core/wearable_core.dart';

import 'pantallas.dart';
import 'sesion.dart';

String rutaDeRol(Rol rol) => switch (rol) {
  Rol.enfermero => '/enfermero',
  Rol.epileptologo => '/epileptologo',
  Rol.paciente => '/paciente',
  Rol.admin => '/admin',
};

final router = GoRouter(
  initialLocation: '/login',
  refreshListenable: sesion,
  redirect: (context, state) {
    final perfil = sesion.perfil;
    final ruta = state.matchedLocation;
    if (perfil == null) return ruta == '/login' ? null : '/login';
    final propia = rutaDeRol(perfil.rol);
    return ruta == propia ? null : propia;
  },
  routes: [
    GoRoute(path: '/login', builder: (context, state) => const PantallaLogin()),
    GoRoute(
      path: '/enfermero',
      builder: (context, state) =>
          const PantallaRol(titulo: 'Panel del enfermero'),
    ),
    GoRoute(
      path: '/epileptologo',
      builder: (context, state) =>
          const PantallaRol(titulo: 'Vista del epileptólogo'),
    ),
    GoRoute(
      path: '/paciente',
      builder: (context, state) =>
          const PantallaRol(titulo: 'Vista del paciente'),
    ),
    GoRoute(
      path: '/admin',
      builder: (context, state) => const PantallaRol(titulo: 'Administración'),
    ),
  ],
);
