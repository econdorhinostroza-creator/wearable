import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';
import 'package:wearable_web/sesion.dart';

Perfil perfilDe(String id) =>
    Perfil(id: id, rol: Rol.enfermero, nombre: 'Usuario $id');

class FuenteFalsa implements FuenteSesion {
  @override
  String? usuarioId = 'A';

  final eventos = StreamController<AuthChangeEvent>.broadcast(sync: true);
  final idsConsultados = <String>[];
  final cargas = <Completer<Perfil?>>[];
  int cierres = 0;
  bool fallaDespuesDeCerrar = false;
  bool fallaSinCerrar = false;

  @override
  Stream<AuthChangeEvent> get cambios => eventos.stream;

  void cambiar(String? id, AuthChangeEvent evento) {
    usuarioId = id;
    eventos.add(evento);
  }

  @override
  Future<String?> autenticar(String correo, String clave) async {
    cambiar(correo, AuthChangeEvent.signedIn);
    return usuarioId;
  }

  @override
  Future<Perfil?> leerPerfil(String id) {
    idsConsultados.add(id);
    final carga = Completer<Perfil?>();
    cargas.add(carga);
    return carga.future;
  }

  @override
  Future<void> cerrarSesion() async {
    cierres++;
    if (fallaSinCerrar) throw TimeoutException('sin conexión');
    cambiar(null, AuthChangeEvent.signedOut);
    if (fallaDespuesDeCerrar) throw TimeoutException('sin conexión');
  }
}

Future<void> avanzar() => Future<void>.delayed(Duration.zero);

void main() {
  late FuenteFalsa fuente;
  late Sesion sesion;

  setUp(() {
    fuente = FuenteFalsa();
    sesion = Sesion(fuente: fuente);
  });

  tearDown(() async {
    sesion.dispose();
    await fuente.eventos.close();
  });

  Future<void> cargarA() async {
    final restauracion = sesion.restaurar();
    await avanzar();
    fuente.cargas.single.complete(perfilDe('A'));
    await restauracion;
  }

  test('Restaurar y signedIn simultáneos comparten una consulta', () async {
    final restauracion = sesion.restaurar();
    fuente.cambiar('A', AuthChangeEvent.signedIn);
    final segunda = sesion.restaurar();
    await avanzar();
    expect(fuente.idsConsultados, ['A']);
    fuente.cargas.single.complete(perfilDe('A'));
    await Future.wait([restauracion, segunda]);
    expect(sesion.perfil?.id, 'A');
  });

  test('Al cambiar de cuenta no se conserva el perfil anterior', () async {
    await cargarA();
    fuente.cambiar('B', AuthChangeEvent.signedIn);
    await avanzar();
    expect(sesion.perfil, isNull);
    fuente.cargas.last.complete(perfilDe('B'));
    await avanzar();
    expect(sesion.perfil?.id, 'B');
  });

  test(
    'Fallo inicial temporal conserva la sesión y permite reintentar',
    () async {
      final restauracion = sesion.restaurar();
      await avanzar();
      fuente.cargas.single.completeError(TimeoutException('red'));
      await restauracion;

      expect(sesion.perfil, isNull);
      expect(sesion.tieneSesion, isTrue);
      expect(sesion.avisoReintentable, isTrue);
      expect(fuente.cierres, 0);

      final retry = sesion.reintentar();
      await avanzar();
      fuente.cargas.last.complete(perfilDe('A'));
      await retry;
      expect(sesion.perfil?.id, 'A');
      expect(sesion.aviso, isNull);
    },
  );

  test('Timeout del perfil conserva un perfil vigente', () async {
    await cargarA();
    final retry = sesion.reintentar();
    await avanzar();
    fuente.cargas.last.completeError(TimeoutException('red'));
    await retry;
    expect(sesion.perfil?.id, 'A');
    expect(sesion.avisoReintentable, isTrue);
    expect(fuente.cierres, 0);
  });

  test(
    'Error de auth no cierra sesión y tokenRefreshed no repite SELECT',
    () async {
      await cargarA();
      fuente.eventos.addError(TimeoutException('red'));
      expect(sesion.perfil?.id, 'A');
      expect(sesion.avisoReintentable, isTrue);
      fuente.cambiar('A', AuthChangeEvent.tokenRefreshed);
      await avanzar();
      expect(fuente.idsConsultados, ['A']);
      expect(fuente.cierres, 0);
      expect(sesion.aviso, isNull);
    },
  );

  test('JWT vencido en la consulta del perfil permite reintentar', () async {
    await cargarA();
    final retry = sesion.reintentar();
    await avanzar();
    fuente.cargas.last.completeError(
      PostgrestException(message: 'JWT expired', code: 'PGRST301'),
    );
    await retry;
    expect(sesion.perfil?.id, 'A');
    expect(fuente.cierres, 0);
    expect(sesion.avisoReintentable, isTrue);
  });

  test('Cuenta sin perfil cierra y muestra el motivo', () async {
    final restauracion = sesion.restaurar();
    await avanzar();
    fuente.cargas.single.complete(null);
    await restauracion;
    expect(sesion.perfil, isNull);
    expect(sesion.tieneSesion, isFalse);
    expect(fuente.cierres, 1);
    expect(sesion.aviso, contains('no tiene perfil'));
    expect(sesion.avisoReintentable, isFalse);
  });

  test('Permiso denegado definitivo cierra la sesión', () async {
    await cargarA();
    final retry = sesion.reintentar();
    await avanzar();
    fuente.cargas.last.completeError(
      PostgrestException(message: 'permission denied', code: '42501'),
    );
    await retry;
    expect(sesion.perfil, isNull);
    expect(sesion.tieneSesion, isFalse);
    expect(fuente.cierres, 1);
    expect(sesion.aviso, contains('consultar tu perfil'));
  });

  test('A → B → A descarta incluso respuestas viejas del mismo id', () async {
    final primera = sesion.restaurar();
    await avanzar();
    fuente.cambiar('B', AuthChangeEvent.signedIn);
    await avanzar();
    fuente.cambiar('A', AuthChangeEvent.signedIn);
    await avanzar();
    expect(fuente.idsConsultados, ['A', 'B', 'A']);

    final vigente = perfilDe('A');
    fuente.cargas[2].complete(vigente);
    await avanzar();
    fuente.cargas[1].completeError(TimeoutException('red anterior'));
    fuente.cargas[0].complete(
      const Perfil(id: 'A', rol: Rol.admin, nombre: 'Perfil antiguo'),
    );
    await primera;
    await avanzar();
    expect(sesion.perfil, same(vigente));
    expect(sesion.aviso, isNull);
    expect(fuente.cierres, 0);
  });

  test(
    'signedOut invalida una consulta pendiente sin recuperar el perfil',
    () async {
      final restauracion = sesion.restaurar();
      await avanzar();
      fuente.cambiar(null, AuthChangeEvent.signedOut);
      fuente.cargas.single.complete(perfilDe('A'));
      await restauracion;
      expect(sesion.perfil, isNull);
      expect(sesion.tieneSesion, isFalse);
    },
  );

  test('Fallo remoto tras cierre local no muestra error engañoso', () async {
    await cargarA();
    fuente.fallaDespuesDeCerrar = true;
    await sesion.cerrarSesion();
    expect(sesion.perfil, isNull);
    expect(sesion.tieneSesion, isFalse);
    expect(sesion.aviso, isNull);
  });

  test('Fallo sin cierre local mantiene bloqueada la sesión', () async {
    await cargarA();
    fuente.fallaSinCerrar = true;
    await sesion.cerrarSesion();
    expect(sesion.perfil, isNull);
    expect(sesion.tieneSesion, isTrue);
    expect(sesion.aviso, contains('cierre local'));
    fuente.cambiar('A', AuthChangeEvent.tokenRefreshed);
    await avanzar();
    expect(fuente.idsConsultados, ['A']);
    fuente.fallaSinCerrar = false;
    await sesion.cerrarSesion();
    expect(sesion.tieneSesion, isFalse);
  });

  test('La respuesta de otro usuario no se publica', () async {
    final restauracion = sesion.restaurar();
    await avanzar();
    fuente.cargas.single.complete(perfilDe('B'));
    await restauracion;
    expect(sesion.perfil, isNull);
    expect(fuente.cierres, 1);
    expect(sesion.aviso, contains('no corresponde'));
  });
}
