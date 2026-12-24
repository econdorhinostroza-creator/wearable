import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

import 'estado_paciente.dart';

DateTime? _fecha(Object? valor) =>
    valor == null ? null : DateTime.parse(valor as String);

/// Una fila de la tabla de pacientes del panel.
class FilaPaciente {
  const FilaPaciente({
    required this.pacienteId,
    required this.codigo,
    required this.estado,
    this.fcLpm,
    this.bateria,
    this.ultimoDato,
    this.crisisHoy = 0,
    this.crisisActiva,
  });

  final String pacienteId;
  final String codigo;
  final EstadoPaciente estado;
  final int? fcLpm;
  final int? bateria;
  final DateTime? ultimoDato;
  final int crisisHoy;
  final Crisis? crisisActiva;
}

/// Una alerta dirigida al enfermero que todavía no marcó como vista.
class AlertaPendiente {
  const AlertaPendiente({
    required this.alerta,
    required this.crisis,
    required this.codigoPaciente,
  });

  final Alerta alerta;
  final Crisis crisis;
  final String codigoPaciente;
}

class DatosPanel {
  const DatosPanel({required this.pacientes, required this.alertasPendientes});

  final List<FilaPaciente> pacientes;
  final List<AlertaPendiente> alertasPendientes;
}

/// Lee de Supabase lo que muestra el panel y avisa cuando algo cambia.
/// Las políticas RLS ya limitan todo a los pacientes asignados al enfermero.
class PanelDatos {
  PanelDatos(this._cliente, this._usuarioId);

  final SupabaseClient _cliente;
  final String _usuarioId;

  Future<DatosPanel> cargar() async {
    final ahora = DateTime.now().toUtc();
    final ahoraLima = utcALima(ahora);
    // Medianoche de Lima expresada en UTC (Lima es UTC-5).
    final inicioDia = DateTime.utc(ahoraLima.year, ahoraLima.month, ahoraLima.day, 5);

    final pacientes = await _cliente
        .from('pacientes')
        .select('id, codigo, dispositivos(id, tipo, bateria, ultimo_dato)')
        .order('codigo');
    final hoy = (await _cliente
            .from('crisis')
            .select()
            .gte('inicio', inicioDia.toIso8601String()))
        .map(Crisis.fromJson)
        .toList();
    final activas =
        (await _cliente.from('crisis').select().isFilter('fin', null))
            .map(Crisis.fromJson)
            .toList();
    final alertas = (await _cliente
            .from('alertas')
            .select()
            .isFilter('visto_en', null)
            .eq('destinatario_id', _usuarioId))
        .map(Alerta.fromJson)
        .toList();

    final filas = <FilaPaciente>[];
    for (final fila in pacientes) {
      final id = fila['id'] as String;
      final dispositivos =
          (fila['dispositivos'] as List? ?? const []).cast<Map<String, dynamic>>();
      Map<String, dynamic>? disp;
      for (final d in dispositivos) {
        if (d['tipo'] == 'pulsera') {
          disp = d;
          break;
        }
        disp ??= d;
      }

      int? fc;
      DateTime? ultimoDato = _fecha(disp?['ultimo_dato']);
      if (disp != null) {
        final r = await _cliente
            .from('resumenes')
            .select('momento, fc_lpm')
            .eq('dispositivo_id', disp['id'] as String)
            .order('momento', ascending: false)
            .limit(1);
        if (r.isNotEmpty) {
          fc = r.first['fc_lpm'] as int?;
          ultimoDato = _fecha(r.first['momento']);
        }
      }

      final activa = activas.where((c) => c.pacienteId == id).firstOrNull;
      filas.add(FilaPaciente(
        pacienteId: id,
        codigo: fila['codigo'] as String,
        estado: calcularEstado(
          ahora: ahora,
          ultimoDato: ultimoDato,
          crisisActiva: activa != null,
        ),
        fcLpm: fc,
        bateria: disp?['bateria'] as int?,
        ultimoDato: ultimoDato,
        crisisHoy: hoy.where((c) => c.pacienteId == id).length,
        crisisActiva: activa,
      ));
    }
    // Primero los pacientes en crisis, luego por código.
    filas.sort((a, b) {
      final pa = a.estado == EstadoPaciente.enCrisis ? 0 : 1;
      final pb = b.estado == EstadoPaciente.enCrisis ? 0 : 1;
      return pa != pb ? pa - pb : a.codigo.compareTo(b.codigo);
    });

    final idsCrisis = alertas.map((a) => a.crisisId).toSet().toList();
    final crisisDeAlertas = idsCrisis.isEmpty
        ? <Crisis>[]
        : (await _cliente.from('crisis').select().inFilter('id', idsCrisis))
            .map(Crisis.fromJson)
            .toList();
    final codigos = {
      for (final f in pacientes) f['id'] as String: f['codigo'] as String,
    };
    final pendientes = <AlertaPendiente>[];
    for (final a in alertas) {
      final crisis = crisisDeAlertas.where((c) => c.id == a.crisisId).firstOrNull;
      if (crisis == null) continue;
      pendientes.add(AlertaPendiente(
        alerta: a,
        crisis: crisis,
        codigoPaciente: codigos[crisis.pacienteId] ?? '?',
      ));
    }
    return DatosPanel(pacientes: filas, alertasPendientes: pendientes);
  }

  /// Se suscribe a los cambios de crisis y alertas (Realtime de Supabase).
  /// Necesita que ambas tablas estén en la publicación supabase_realtime.
  RealtimeChannel suscribir(void Function() alCambiar) {
    return _cliente
        .channel('panel-enfermero')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'crisis',
          callback: (payload) => alCambiar(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'alertas',
          callback: (payload) => alCambiar(),
        )
        .subscribe();
  }

  /// Marca la alerta como vista llamando a la función marcar_visto de la base.
  /// Devuelve false si la alerta no era del usuario, no existe o ya estaba vista.
  Future<bool> marcarVisto(String alertaId) async {
    final respuesta = await _cliente.rpc('marcar_visto', params: {'p_alerta': alertaId});
    return respuesta == true;
  }
}
