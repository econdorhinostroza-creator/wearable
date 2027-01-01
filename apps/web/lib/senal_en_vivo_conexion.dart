import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Nunca se usa un canal publico ni se publica una muestra desde la web.
const configuracionCanalSenal = RealtimeChannelConfig(
  private: true,
  enabled: true,
);

enum EstadoCanalSenal {
  inactivo,
  conectando,
  conectado,
  sinSesion,
  error,
  cerrado,
  tiempoAgotado,
  falloPresence,
}

abstract class ConexionSenalEnVivo {
  Future<void> conectar({
    required String codigoPaciente,
    required void Function(Map<String, dynamic>) recibir,
    required void Function(EstadoCanalSenal) estado,
  });

  Future<void> cerrar();
}

class ConexionSenalSupabase implements ConexionSenalEnVivo {
  ConexionSenalSupabase(this.cliente);

  final SupabaseClient cliente;
  RealtimeChannel? _canal;
  StreamSubscription<AuthState>? _auth;
  bool _cerrado = false;
  Future<void>? _cerrando;
  bool _listo = false;
  int _generacion = 0;

  @override
  Future<void> conectar({
    required String codigoPaciente,
    required void Function(Map<String, dynamic>) recibir,
    required void Function(EstadoCanalSenal) estado,
  }) async {
    if (_cerrado) return;
    final sesion = cliente.auth.currentSession;
    if (sesion == null || sesion.accessToken.isEmpty) {
      estado(EstadoCanalSenal.sinSesion);
      return;
    }
    if (!RegExp(r'^[A-Za-z0-9-]+$').hasMatch(codigoPaciente)) {
      estado(EstadoCanalSenal.error);
      return;
    }
    final usuario = sesion.user.id;
    bool mismaSesion() => cliente.auth.currentSession?.user.id == usuario;

    void sinSesion() {
      if (_cerrado) return;
      estado(EstadoCanalSenal.sinSesion);
      unawaited(cerrar());
    }

    // Supabase mantiene actualizado el JWT de Realtime con los cambios de
    // autenticacion. Una salida/cambio de usuario invalida esta vista.
    _auth = cliente.auth.onAuthStateChange.listen((_) {
      if (!mismaSesion()) sinSesion();
    }, onError: (Object _) => sinSesion());

    try {
      await cliente.realtime.setAuth(sesion.accessToken);
      if (_cerrado) return;
      if (!mismaSesion()) {
        sinSesion();
        return;
      }
      final canal = cliente.channel(
        'senales:$codigoPaciente',
        opts: configuracionCanalSenal,
      );
      _canal = canal;
      canal
          .onBroadcast(
            event: 'trozo',
            callback: (payload) {
              if (_cerrado || !_listo) return;
              if (!mismaSesion()) {
                sinSesion();
                return;
              }
              recibir(payload);
            },
          )
          .subscribe((status, _) {
            if (_cerrado) return;
            if (!mismaSesion()) {
              sinSesion();
              return;
            }
            final generacion = ++_generacion;
            _listo = false;
            switch (status) {
              case RealtimeSubscribeStatus.subscribed:
                estado(EstadoCanalSenal.conectando);
                unawaited(_anunciar(canal, generacion, estado));
                break;
              case RealtimeSubscribeStatus.channelError:
                estado(EstadoCanalSenal.error);
                break;
              case RealtimeSubscribeStatus.timedOut:
                estado(EstadoCanalSenal.tiempoAgotado);
                break;
              case RealtimeSubscribeStatus.closed:
                estado(EstadoCanalSenal.cerrado);
                break;
            }
          });
    } catch (_) {
      if (!_cerrado) {
        estado(EstadoCanalSenal.error);
        await cerrar();
      }
    }
  }

  Future<void> _anunciar(
    RealtimeChannel canal,
    int generacion,
    void Function(EstadoCanalSenal) estado,
  ) async {
    try {
      // Presence no contiene datos fisiologicos ni identificadores personales.
      final respuesta = await canal.track({'espectador': true});
      if (_cerrado || generacion != _generacion) return;
      if (respuesta != ChannelResponse.ok) {
        estado(EstadoCanalSenal.falloPresence);
        await cerrar();
        return;
      }
      _listo = true;
      estado(EstadoCanalSenal.conectado);
    } catch (_) {
      if (!_cerrado && generacion == _generacion) {
        estado(EstadoCanalSenal.falloPresence);
        await cerrar();
      }
    }
  }

  @override
  Future<void> cerrar() => _cerrando ??= _cerrarInternamente();

  Future<void> _cerrarInternamente() async {
    _cerrado = true;
    _listo = false;
    _generacion++;
    final auth = _auth;
    final canal = _canal;
    _auth = null;
    _canal = null;
    try {
      if (auth != null) await auth.cancel();
    } catch (_) {
      // La limpieza del canal debe continuar.
    }
    if (canal == null) return;
    try {
      await canal.untrack().timeout(const Duration(seconds: 2));
    } catch (_) {
      // La salida del canal tambien retira Presence.
    } finally {
      try {
        await cliente.removeChannel(canal);
      } catch (_) {
        // La vista ya descarta todos los callbacks de esta conexion.
      }
    }
  }
}
