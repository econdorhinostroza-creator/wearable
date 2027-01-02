import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

/// Adaptador de autenticación y perfil, inyectable para las pruebas.
abstract class FuenteSesion {
  String? get usuarioId;
  Stream<AuthChangeEvent> get cambios;
  Future<String?> autenticar(String correo, String clave);
  Future<Perfil?> leerPerfil(String id);
  Future<void> cerrarSesion();
}

class FuenteSesionSupabase implements FuenteSesion {
  FuenteSesionSupabase(this.acceso);

  final AccesoSupabase acceso;

  @override
  String? get usuarioId => acceso.cliente.auth.currentUser?.id;

  @override
  Stream<AuthChangeEvent> get cambios =>
      acceso.cliente.auth.onAuthStateChange.map((estado) => estado.event);

  @override
  Future<String?> autenticar(String correo, String clave) async {
    final respuesta = await acceso.cliente.auth.signInWithPassword(
      email: correo,
      password: clave,
    );
    return respuesta.user?.id;
  }

  @override
  Future<Perfil?> leerPerfil(String id) => acceso.leerPerfil(id);

  @override
  Future<void> cerrarSesion() =>
      acceso.cliente.auth.signOut(scope: SignOutScope.local);
}

/// Conserva el perfil de la sesión actual y avisa al router cuando cambia.
class Sesion extends ChangeNotifier {
  Sesion({FuenteSesion? fuente})
    : _fuente =
          fuente ??
          FuenteSesionSupabase(AccesoSupabase(Supabase.instance.client));

  final FuenteSesion _fuente;
  Perfil? _perfil;
  Perfil? get perfil => _perfil?.id == _fuente.usuarioId ? _perfil : null;

  bool get tieneSesion => _fuente.usuarioId != null;
  bool get operacionEnCurso => _iniciando || _cerrando;

  String? _aviso;
  String? get aviso => _aviso;
  bool _reintentable = false;
  bool get avisoReintentable => _reintentable;
  bool _avisoAuth = false;

  StreamSubscription<AuthChangeEvent>? _suscripcion;
  Future<String?>? _carga;
  String? _idCarga;
  String? _bloqueadoId;
  int _generacion = 0;
  bool _iniciando = false;
  bool _cerrando = false;
  bool _eliminada = false;

  static const _sesionCambio =
      'La sesión cambió durante la consulta. Intenta nuevamente.';
  static const _sinConexion =
      'Sin conexión · Reintenta cuando se restablezca la conexión.';

  void _notificar() {
    if (!_eliminada) notifyListeners();
  }

  void _publicarPerfil(Perfil? nuevo) {
    if (_eliminada || identical(_perfil, nuevo)) return;
    _perfil = nuevo;
    _notificar();
  }

  void _publicarAviso(
    String? mensaje, {
    bool reintentar = false,
    bool auth = false,
  }) {
    if (_eliminada) return;
    if (_aviso == mensaje &&
        _reintentable == reintentar &&
        _avisoAuth == auth) {
      return;
    }
    _aviso = mensaje;
    _reintentable = reintentar;
    _avisoAuth = auth;
    _notificar();
  }

  void _invalidar() {
    _generacion++;
    _carga = null;
    _idCarga = null;
    _perfil = null;
    _notificar();
  }

  void _escucharAuth() {
    _suscripcion ??= _fuente.cambios.listen(
      (evento) {
        if (_eliminada) return;
        final id = _fuente.usuarioId;

        // Un error de red no equivale a signedOut. Solo se descarta el
        // perfil cuando desaparece la sesión o cambia el usuario.
        if (evento == AuthChangeEvent.signedOut && id != null) {
          // El stream puede entregar signedOut después de un nuevo login.
          // Invalidar igualmente cualquier consulta de la sesión anterior.
          _invalidar();
        }

        if (id == null) {
          _bloqueadoId = null;
          _invalidar();
          if (_reintentable) {
            _publicarAviso('Sesión finalizada. Inicia sesión nuevamente.');
          }
          return;
        }

        if (_iniciando || _cerrando || _bloqueadoId == id) return;

        if (perfil != null &&
            (evento == AuthChangeEvent.tokenRefreshed ||
                evento == AuthChangeEvent.initialSession ||
                evento == AuthChangeEvent.signedIn)) {
          // No repetir SELECT por cada renovación del token.
          if (_avisoAuth) _publicarAviso(null);
          return;
        }

        unawaited(_cargarPerfil(id).then<void>((_) {}));
      },
      onError: (Object error, StackTrace stack) {
        if (_eliminada || _cerrando || _iniciando) return;
        final id = _fuente.usuarioId;
        if (id != null && _bloqueadoId != id) {
          // No reemplazar un aviso de error de perfil que aún requiere retry.
          if (!_reintentable) {
            _publicarAviso(_sinConexion, reintentar: true, auth: true);
          }
        }
      },
    );
  }

  /// Recupera la sesión guardada al recargar la página.
  Future<void> restaurar() async {
    _escucharAuth();
    final id = _fuente.usuarioId;
    if (id != null) await _cargarPerfil(id);
  }

  bool _vigente(String id, int generacion) =>
      !_eliminada &&
      !_cerrando &&
      _generacion == generacion &&
      _fuente.usuarioId == id;

  Future<String?> _cargarPerfil(String id) {
    if (_eliminada ||
        _cerrando ||
        _bloqueadoId == id ||
        _fuente.usuarioId != id) {
      return Future.value(_sesionCambio);
    }
    if (_idCarga == id && _carga != null) return _carga!;

    final generacion = ++_generacion;
    if (_perfil?.id != id) {
      _publicarPerfil(null);
      _publicarAviso(null);
    }

    // Registrar la carga antes de ejecutar la consulta (incluido un fallo
    // síncrono del adaptador) para deduplicar eventos simultáneos.
    _idCarga = id;
    final carga = Future<String?>.microtask(() => _leerPerfil(id, generacion));
    _carga = carga;
    _notificar();
    return carga;
  }

  bool _errorTemporal(PostgrestException error) {
    final codigo = error.code ?? '';
    return codigo.startsWith('08') ||
        codigo == '57014' ||
        codigo == '429' ||
        (codigo.startsWith('5') && codigo.length == 3) ||
        const {
          'PGRST000',
          'PGRST001',
          'PGRST002',
          'PGRST003',
          'PGRST301',
          'PGRST302',
          'PGRST303',
        }.contains(codigo);
  }

  String _avisarConexion() {
    _publicarAviso(_sinConexion, reintentar: true);
    return _sinConexion;
  }

  Future<String?> _leerPerfil(String id, int generacion) async {
    try {
      if (!_vigente(id, generacion)) return _sesionCambio;
      Perfil? nuevo;
      try {
        nuevo = await _fuente.leerPerfil(id);
      } on PostgrestException catch (error) {
        if (!_vigente(id, generacion)) return _sesionCambio;
        if (_errorTemporal(error)) return _avisarConexion();
        await _cerrarInternamente(
          mensaje: 'No se pudo consultar tu perfil. Inicia sesión nuevamente.',
        );
        return aviso;
      } catch (_) {
        if (!_vigente(id, generacion)) return _sesionCambio;
        // Timeout, red, renovación de token u otro error no concluyente:
        // conservar la identidad actual y permitir reintentar.
        return _avisarConexion();
      }

      if (!_vigente(id, generacion)) return _sesionCambio;
      if (nuevo == null || nuevo.id != id) {
        await _cerrarInternamente(
          mensaje: nuevo == null
              ? 'Tu cuenta todavía no tiene perfil asignado. Pide ayuda al administrador.'
              : 'El perfil no corresponde a la sesión. Inicia sesión nuevamente.',
        );
        return aviso;
      }

      _publicarPerfil(nuevo);
      _publicarAviso(null);
      return null;
    } finally {
      if (generacion == _generacion) {
        _carga = null;
        _idCarga = null;
      }
    }
  }

  Future<void> reintentar() async {
    final id = _fuente.usuarioId;
    if (id != null && !_cerrando && !_iniciando) {
      await _cargarPerfil(id);
    }
  }

  /// Devuelve null si salió bien, o el mensaje de error.
  Future<String?> iniciarSesion(String correo, String clave) async {
    if (_eliminada || _iniciando || _cerrando) {
      return 'Espera a que termine la operación anterior.';
    }
    if (tieneSesion) {
      return 'Cierra la sesión actual antes de cambiar de cuenta.';
    }

    _escucharAuth();
    _iniciando = true;
    _bloqueadoId = null;
    _invalidar();
    _publicarAviso(null);

    try {
      final id = await _fuente.autenticar(correo, clave);
      if (id == null) return 'No se pudo iniciar sesión.';
      return await _cargarPerfil(id);
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return 'No se pudo iniciar sesión. Revisa los datos o la conexión.';
    } finally {
      _iniciando = false;
      _notificar();
    }
  }

  Future<void> _cerrarInternamente({String? mensaje}) async {
    if (_eliminada || _cerrando) return;
    _cerrando = true;
    _bloqueadoId = _fuente.usuarioId;
    _invalidar();
    _publicarAviso(mensaje);

    try {
      await _fuente.cerrarSesion();
    } catch (_) {
      // GoTrue puede haber eliminado la sesión local antes de fallar la
      // petición remota. La comprobación de abajo determina el resultado.
    } finally {
      _cerrando = false;
      if (_fuente.usuarioId == null) {
        _bloqueadoId = null;
      } else {
        _publicarAviso(
          '${mensaje == null ? '' : '$mensaje '}No se pudo completar el cierre local. Intenta cerrar sesión nuevamente.',
        );
      }
      _notificar();
    }
  }

  Future<void> cerrarSesion() => _cerrarInternamente();

  @override
  void dispose() {
    _eliminada = true;
    _generacion++;
    final suscripcion = _suscripcion;
    if (suscripcion != null) unawaited(suscripcion.cancel());
    super.dispose();
  }
}

final sesion = Sesion();
