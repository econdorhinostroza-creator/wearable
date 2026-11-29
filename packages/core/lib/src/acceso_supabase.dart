import 'package:supabase/supabase.dart';

import 'modelos.dart';

/// Acceso a Supabase: iniciar sesión y leer el perfil (con su rol).
class AccesoSupabase {
  AccesoSupabase(this.cliente);

  factory AccesoSupabase.conectar({
    required String url,
    required String anonKey,
  }) => AccesoSupabase(SupabaseClient(url, anonKey));

  final SupabaseClient cliente;

  /// Inicia sesión y devuelve el perfil del usuario.
  Future<Perfil> iniciarSesion(String correo, String clave) async {
    final respuesta = await cliente.auth.signInWithPassword(
      email: correo,
      password: clave,
    );
    final usuario = respuesta.user;
    if (usuario == null) {
      throw StateError('No se pudo iniciar sesión');
    }
    return leerPerfil(usuario.id);
  }

  Future<Perfil> leerPerfil(String usuarioId) async {
    final fila = await cliente
        .from('perfiles')
        .select()
        .eq('id', usuarioId)
        .single();
    return Perfil.fromJson(fila);
  }

  Future<void> cerrarSesion() => cliente.auth.signOut();
}
