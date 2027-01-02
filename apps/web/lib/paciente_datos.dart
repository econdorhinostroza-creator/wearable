import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

import 'sesion.dart';

/// Días de calendario de Lima, independientes de la zona del navegador.
DateTime diaLima(DateTime instante) {
  final lima = instante.toUtc().subtract(const Duration(hours: 5));
  return DateTime(lima.year, lima.month, lima.day);
}

String _dos(int n) => n.toString().padLeft(2, '0');

String fechaPaciente(DateTime dia) =>
    '${_dos(dia.day)}/${_dos(dia.month)}/${dia.year}';

String fechaHoraPaciente(DateTime instante) {
  final lima = instante.toUtc().subtract(const Duration(hours: 5));
  return '${fechaPaciente(lima)} ${_dos(lima.hour)}:${_dos(lima.minute)}:${_dos(lima.second)}';
}

class PeriodoPaciente {
  PeriodoPaciente(DateTime desde, DateTime hasta)
    : desde = DateTime(desde.year, desde.month, desde.day),
      hasta = DateTime(hasta.year, hasta.month, hasta.day) {
    if (this.hasta.isBefore(this.desde)) {
      throw ArgumentError('Periodo invertido.');
    }
  }

  final DateTime desde;
  final DateTime hasta;

  DateTime get inicioUtc => DateTime.utc(desde.year, desde.month, desde.day, 5);

  DateTime get finExclusivoUtc =>
      DateTime.utc(hasta.year, hasta.month, hasta.day + 1, 5);

  String get etiqueta => '${fechaPaciente(desde)} - ${fechaPaciente(hasta)}';

  bool contiene(Crisis crisis) {
    final inicio = crisis.inicioCorregido ?? crisis.inicio;
    return !inicio.isBefore(inicioUtc) && inicio.isBefore(finExclusivoUtc);
  }
}

String duracionPaciente(Crisis c) {
  final fin = c.finCorregido ?? c.fin;
  if (fin == null) return 'Sin cierre registrado';
  final segundos = fin.difference(c.inicioCorregido ?? c.inicio).inSeconds;
  if (segundos < 0) return 'No disponible';
  return '${segundos ~/ 60} min ${_dos(segundos % 60)} s';
}

String revisionPaciente(Crisis c) => switch (c.revision) {
  EstadoRevision.sinRevisar => 'Sin revisar',
  EstadoRevision.confirmada => 'Confirmada',
  EstadoRevision.falsoPositivo => 'Falso positivo',
};

class DatosPaciente {
  DatosPaciente({
    required this.usuarioId,
    required this.paciente,
    required Iterable<Crisis> crisis,
    required Iterable<String> falsasAlarmas,
  }) : crisis = List.unmodifiable(crisis),
       falsasAlarmas = Set.unmodifiable(falsasAlarmas) {
    if (this.crisis.any((c) => c.pacienteId != paciente.id)) {
      throw StateError('Respuesta de otro paciente.');
    }
  }

  final String usuarioId;
  final Paciente paciente;
  final List<Crisis> crisis;
  final Set<String> falsasAlarmas;

  List<Crisis> filtrar(PeriodoPaciente periodo, {required bool simuladas}) {
    final resultado = crisis
        .where(
          (c) => periodo.contiene(c) && (simuladas || c.origen == Origen.real),
        )
        .toList();
    resultado.sort((a, b) {
      final orden = (b.inicioCorregido ?? b.inicio).compareTo(
        a.inicioCorregido ?? a.inicio,
      );
      return orden != 0 ? orden : (a.id ?? '').compareTo(b.id ?? '');
    });
    return resultado;
  }

  String revision(Crisis c) => falsasAlarmas.contains(c.id)
      ? '${revisionPaciente(c)} - falsa alarma indicada por el paciente'
      : revisionPaciente(c);
}

class ResumenPaciente {
  ResumenPaciente(Iterable<Crisis> crisis)
    : confirmadas = crisis
          .where(
            (c) =>
                c.origen == Origen.real &&
                c.revision == EstadoRevision.confirmada,
          )
          .length,
      sinRevisar = crisis
          .where(
            (c) =>
                c.origen == Origen.real &&
                c.revision == EstadoRevision.sinRevisar,
          )
          .length,
      falsosPositivos = crisis
          .where(
            (c) =>
                c.origen == Origen.real &&
                c.revision == EstadoRevision.falsoPositivo,
          )
          .length,
      simuladas = crisis.where((c) => c.origen == Origen.simulada).length;

  final int confirmadas;
  final int sinRevisar;
  final int falsosPositivos;
  final int simuladas;
}

abstract class FuentePaciente {
  String? get usuarioActual;
  Stream<String?> get cambiosSesion;
  Future<DatosPaciente?> cargar(PeriodoPaciente periodo);
}

class PacienteDatos implements FuentePaciente {
  PacienteDatos(this._cliente);
  final SupabaseClient _cliente;

  @override
  String? get usuarioActual {
    final perfil = sesion.perfil;
    final usuario = _cliente.auth.currentUser;
    if (perfil == null ||
        perfil.rol != Rol.paciente ||
        perfil.id != usuario?.id ||
        _cliente.auth.currentSession == null) {
      return null;
    }
    return usuario?.id;
  }

  @override
  Stream<String?> get cambiosSesion =>
      _cliente.auth.onAuthStateChange.map((estado) => estado.session?.user.id);

  void _verificar(String usuarioId) {
    if (usuarioActual != usuarioId) {
      throw StateError('La sesión cambió.');
    }
  }

  @override
  Future<DatosPaciente?> cargar(PeriodoPaciente periodo) async {
    final usuarioId = usuarioActual;
    if (usuarioId == null) throw StateError('Sesión no autorizada.');

    // La RLS permanece activa. Nunca se acepta un ID de paciente de la URL.
    final fila = await _cliente
        .from('pacientes')
        .select('id,codigo,usuario_id')
        .eq('usuario_id', usuarioId)
        .maybeSingle();
    _verificar(usuarioId);
    if (fila == null) return null;
    if (fila['usuario_id'] != usuarioId) {
      throw StateError('Paciente no autorizado.');
    }
    final paciente = Paciente.fromJson(fila);

    const pagina = 200;
    final crisis = <Crisis>[];
    // Se consulta por inicio efectivo: los límites son de Lima y el inicio
    // corregido sustituye al original cuando existe.
    final desde = periodo.inicioUtc.toIso8601String();
    final hasta = periodo.finExclusivoUtc.toIso8601String();
    var offset = 0;
    while (true) {
      final filas = await _cliente
          .from('crisis')
          .select(
            'id,paciente_id,dispositivo_id,boot_id,t_ms_inicio,'
            'inicio,fin,confianza,origen,revision,inicio_corregido,fin_corregido',
          )
          .eq('paciente_id', paciente.id)
          .or(
            'and(inicio_corregido.is.null,inicio.gte.$desde,inicio.lt.$hasta),'
            'and(inicio_corregido.gte.$desde,inicio_corregido.lt.$hasta)',
          )
          .order('inicio', ascending: false)
          .order('id', ascending: false)
          .range(offset, offset + pagina - 1);
      _verificar(usuarioId);
      if (filas.isEmpty) break;
      final lote = filas.map(Crisis.fromJson).toList();
      if (lote.any((c) => c.pacienteId != paciente.id)) {
        throw StateError('Respuesta de otro paciente.');
      }
      crisis.addAll(lote);
      offset += filas.length;
    }

    final ids = crisis.map((c) => c.id).whereType<String>().toSet().toList();
    final alarmas = <String>{};
    for (var i = 0; i < ids.length; i += 50) {
      final bloque = ids.skip(i).take(50).toList();
      var desde = 0;
      while (true) {
        final filas = await _cliente
            .from('alertas')
            .select('id,crisis_id')
            .inFilter('crisis_id', bloque)
            .not('falsa_alarma_en', 'is', null)
            .order('id')
            .range(desde, desde + pagina - 1);
        _verificar(usuarioId);
        if (filas.isEmpty) break;
        for (final fila in filas) {
          final id = fila['crisis_id'] as String;
          if (!bloque.contains(id)) throw StateError('Alerta no autorizada.');
          alarmas.add(id);
        }
        desde += filas.length;
      }
    }
    _verificar(usuarioId);
    return DatosPaciente(
      usuarioId: usuarioId,
      paciente: paciente,
      crisis: crisis,
      falsasAlarmas: alarmas,
    );
  }
}
