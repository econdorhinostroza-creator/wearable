import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

/// Guarda quien inicio sesion y avisa al router cuando cambia.
class Sesion extends ChangeNotifier {
  final AccesoSupabase acceso = AccesoSupabase(Supabase.instance.client);

  Perfil? perfil;

  StreamSubscription<AuthState>? _suscripcion;
  Future<String?>? _carga;
  String? _idCarga;
  String? _bloqueadoId;

  int _generacion = 0;
  bool _iniciando = false;
  bool _cerrando = false;
  bool _eliminada = false;

  static const _sesionCambio =
      'La sesion cambio durante la consulta. Intenta nuevamente.';

  void _publicarPerfil(Perfil? nuevo) {
    if (_eliminada || identical(perfil, nuevo)) return;
    perfil = nuevo;
    notifyListeners();
  }

  void _invalidar() {
    _generacion++;
    _carga = null;
    _idCarga = null;
    _publicarPerfil(null);
  }

  void _escucharAuth() {
    _suscripcion ??= acceso.cliente.auth.onAuthStateChange.listen(
      (_) {
        if (_eliminada) return;

        final id = acceso.cliente.auth.currentUser?.id;

        if (id == null) {
          _bloqueadoId = null;
          _invalidar();
          return;
        }

        if (_iniciando || _cerrando || _bloqueadoId == id) {
          return;
        }

        unawaited(_cargarPerfil(id).then<void>((_) {}));
      },
      onError: (Object error, StackTrace stack) {
        _invalidar();
      },
    );
  }

  /// Recupera la sesion guardada al recargar la pagina.
  Future<void> restaurar() async {
    _escucharAuth();

    final id = acceso.cliente.auth.currentUser?.id;
    if (id != null) {
      await _cargarPerfil(id);
    }
  }

  bool _vigente(String id, int generacion) {
    return !_eliminada &&
        !_cerrando &&
        _generacion == generacion &&
        acceso.cliente.auth.currentUser?.id == id;
  }

  Future<String?> _cargarPerfil(String id) {
    if (_eliminada ||
        _cerrando ||
        _bloqueadoId == id ||
        acceso.cliente.auth.currentUser?.id != id) {
      return Future.value(_sesionCambio);
    }

    if (_idCarga == id && _carga != null) {
      return _carga!;
    }

    final generacion = ++_generacion;

    if (perfil?.id != id) {
      _publicarPerfil(null);
    }

    _idCarga = id;
    final carga = _leerPerfil(id, generacion);
    _carga = carga;

    return carga;
  }

  Future<String?> _leerPerfil(String id, int generacion) async {
    try {
      Perfil? nuevo;

      try {
        nuevo = await acceso.leerPerfil(id);
      } catch (_) {
        if (!_vigente(id, generacion)) {
          return _sesionCambio;
        }

        final cerrada = await _cerrarInternamente();

        return cerrada
            ? 'No se pudo consultar tu perfil. Inicia sesion nuevamente.'
            : 'No se pudo consultar ni cerrar la sesion. Intenta nuevamente.';
      }

      if (!_vigente(id, generacion)) {
        return _sesionCambio;
      }

      if (nuevo == null) {
        final cerrada = await _cerrarInternamente();

        return cerrada
            ? 'Tu cuenta todavia no tiene un perfil asignado. Pide ayuda al administrador.'
            : 'No hay perfil asignado y no se pudo cerrar la sesion.';
      }

      _publicarPerfil(nuevo);
      return null;
    } finally {
      if (generacion == _generacion) {
        _carga = null;
        _idCarga = null;
      }
    }
  }

  /// Devuelve null si salio bien, o el mensaje de error.
  Future<String?> iniciarSesion(String correo, String clave) async {
    if (_iniciando || _cerrando) {
      return 'Espera a que termine la operacion anterior.';
    }

    _escucharAuth();
    _iniciando = true;
    _bloqueadoId = null;
    _invalidar();

    try {
      final respuesta = await acceso.cliente.auth.signInWithPassword(
        email: correo,
        password: clave,
      );

      final id = respuesta.user?.id;

      if (id == null) {
        return 'No se pudo iniciar sesion.';
      }

      return await _cargarPerfil(id);
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return 'No se pudo iniciar sesion. Revisa los datos.';
    } finally {
      _iniciando = false;
    }
  }

  Future<bool> _cerrarInternamente() async {
    if (_cerrando) return false;

    _cerrando = true;
    _bloqueadoId = acceso.cliente.auth.currentUser?.id;

    _invalidar();

    try {
      await acceso.cerrarSesion();
      return true;
    } catch (_) {
      // La web permanece sin perfil aunque falle el cierre remoto.
      return false;
    } finally {
      _cerrando = false;
    }
  }

  Future<void> cerrarSesion() async {
    await _cerrarInternamente();
  }

  @override
  void dispose() {
    _eliminada = true;
    _generacion++;

    final suscripcion = _suscripcion;

    if (suscripcion != null) {
      unawaited(suscripcion.cancel());
    }

    super.dispose();
  }
}

final sesion = Sesion();
