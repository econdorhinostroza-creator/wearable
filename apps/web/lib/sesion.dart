import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

/// Guarda quién inició sesión y avisa al router cuando cambia.
class Sesion extends ChangeNotifier {
  final AccesoSupabase acceso = AccesoSupabase(Supabase.instance.client);
  Perfil? perfil;

  /// Al recargar la página, recupera la sesión que Supabase guardó.
  Future<void> restaurar() async {
    final usuario = Supabase.instance.client.auth.currentUser;
    if (usuario == null) return;
    try {
      perfil = await acceso.leerPerfil(usuario.id);
    } catch (_) {
      perfil = null;
    }
    notifyListeners();
  }

  /// Devuelve null si salió bien, o el mensaje de error.
  Future<String?> iniciarSesion(String correo, String clave) async {
    try {
      perfil = await acceso.iniciarSesion(correo, clave);
      if (perfil == null) {
        await acceso.cerrarSesion();
        return 'Tu cuenta todavía no tiene un perfil asignado. Pide ayuda al administrador.';
      }
      notifyListeners();
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return 'No se pudo iniciar sesión. Revisa los datos.';
    }
  }

  Future<void> cerrarSesion() async {
    await acceso.cerrarSesion();
    perfil = null;
    notifyListeners();
  }
}

final sesion = Sesion();
