import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

bool respuestaRegistroVigente(
  int generacion,
  int generacionActual,
  String pacienteId,
  String? pacienteSeleccionado,
) => generacion == generacionActual && pacienteId == pacienteSeleccionado;

/// Lee lo que muestra el registro del epileptólogo. Las políticas RLS ya limitan
/// todo a los pacientes que tiene asignados.
class RegistroDatos {
  RegistroDatos(this._cliente);

  final SupabaseClient _cliente;

  Future<List<Paciente>> pacientes() async {
    final filas = await _cliente
        .from('pacientes')
        .select('id, codigo')
        .order('codigo');

    return filas.map(Paciente.fromJson).toList();
  }

  Future<Set<String>> falsasAlarmas(List<Crisis> crisis) async {
    final ids = crisis.map((c) => c.id).whereType<String>().toSet().toList();
    final resultado = <String>{};

    const tamanoLote = 50;
    const tamanoPagina = 200;

    for (var i = 0; i < ids.length; i += tamanoLote) {
      final bloque = ids.skip(i).take(tamanoLote).toList();
      var desde = 0;

      while (true) {
        final filas = await _cliente
            .from('alertas')
            .select('id, crisis_id')
            .inFilter('crisis_id', bloque)
            .not('falsa_alarma_en', 'is', null)
            .order('id')
            .range(desde, desde + tamanoPagina - 1);

        if (filas.isEmpty) break;

        resultado.addAll(filas.map((fila) => fila['crisis_id'] as String));

        desde += filas.length;
      }
    }

    return resultado;
  }

  Future<List<Crisis>> crisis(String pacienteId) async {
    final resultado = <Crisis>[];
    const tamanoPagina = 200;
    var desde = 0;

    while (true) {
      final filas = await _cliente
          .from('crisis')
          .select()
          .eq('paciente_id', pacienteId)
          .order('inicio', ascending: false)
          .order('id', ascending: false)
          .range(desde, desde + tamanoPagina - 1);

      if (filas.isEmpty) break;

      resultado.addAll(filas.map(Crisis.fromJson));
      desde += filas.length;
    }

    resultado.sort((a, b) {
      final inicioA = a.inicioCorregido ?? a.inicio;
      final inicioB = b.inicioCorregido ?? b.inicio;
      final orden = inicioB.compareTo(inicioA);

      return orden != 0 ? orden : (a.id ?? '').compareTo(b.id ?? '');
    });

    return resultado;
  }
}
