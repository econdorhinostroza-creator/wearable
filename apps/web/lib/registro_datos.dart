import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

class PacienteOpcion {
  const PacienteOpcion(this.id, this.codigo);

  final String id;
  final String codigo;
}

/// Lee lo que muestra el registro del epileptólogo. Las políticas RLS ya limitan
/// todo a los pacientes que tiene asignados.
class RegistroDatos {
  RegistroDatos(this._cliente);

  final SupabaseClient _cliente;

  Future<List<PacienteOpcion>> pacientes() async {
    final filas = await _cliente.from('pacientes').select('id, codigo').order('codigo');
    return [for (final f in filas) PacienteOpcion(f['id'] as String, f['codigo'] as String)];
  }

  Future<List<Crisis>> crisis(String pacienteId) async {
    final filas = await _cliente
        .from('crisis')
        .select()
        .eq('paciente_id', pacienteId)
        .order('inicio', ascending: false)
        .limit(1000);
    return filas.map(Crisis.fromJson).toList();
  }
}
