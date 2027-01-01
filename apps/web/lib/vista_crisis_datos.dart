import 'dart:convert';
import 'dart:math' as math;

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

/// Ventana peri-ictal por defecto: -2 min a +15 min respecto al inicio detectado.
const double ventanaInicioSeg = -120.0;
const double ventanaFinSeg = 900.0;

/// Quita el prefijo del bucket ("senales/") que guarda `senales.ruta_storage`.
String objetoDesdeRutaStorage(String rutaStorage) {
  const prefijo = 'senales/';
  return rutaStorage.startsWith(prefijo)
      ? rutaStorage.substring(prefijo.length)
      : rutaStorage;
}

List<double?> _listaDoubles(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is num && item.isFinite) item.toDouble() else null,
  ];
}

/// Serie min–max por cubeta de un canal del archivo `.sub.json` v1.
class CanalMinMax {
  const CanalMinMax({required this.min, required this.max});

  static const vacio = CanalMinMax(min: [], max: []);

  final List<double?> min;
  final List<double?> max;

  int get largo => math.min(min.length, max.length);

  bool get tieneDatos {
    for (var i = 0; i < largo; i++) {
      if (min[i] != null || max[i] != null) return true;
    }
    return false;
  }

  /// Devuelve `(minimo, maximo)` de los valores no nulos, o `null` si todo está vacío.
  (double, double)? rango() {
    double? minimo;
    double? maximo;
    for (var i = 0; i < largo; i++) {
      for (final v in [min[i], max[i]]) {
        if (v == null) continue;
        minimo = minimo == null ? v : math.min(minimo, v);
        maximo = maximo == null ? v : math.max(maximo, v);
      }
    }
    if (minimo == null || maximo == null) return null;
    return (minimo, maximo);
  }

  /// Resta la media de las cubetas válidas para ver mejor la envolvente (ej. PPG IR).
  CanalMinMax centradoMedia() {
    var suma = 0.0;
    var n = 0;
    for (var i = 0; i < largo; i++) {
      final a = min[i];
      final b = max[i];
      if (a != null && b != null) {
        suma += (a + b) / 2.0;
        n++;
      } else if (a != null) {
        suma += a;
        n++;
      } else if (b != null) {
        suma += b;
        n++;
      }
    }
    if (n == 0) return this;
    final media = suma / n;
    return CanalMinMax(
      min: [for (final v in min) v == null ? null : v - media],
      max: [for (final v in max) v == null ? null : v - media],
    );
  }
}

/// Contenido reducido (`.sub.json` versión 1) de una crisis en Storage.
class SenalSub {
  const SenalSub({
    required this.version,
    required this.paciente,
    required this.idEvento,
    required this.tMsInicioCrisis,
    required this.tDesdeMs,
    required this.tHastaMs,
    required this.tMs,
    required this.unidades,
    required this.canales,
  });

  final int version;
  final String paciente;
  final String idEvento;
  final double tMsInicioCrisis;
  final double tDesdeMs;
  final double tHastaMs;
  final List<double?> tMs;
  final Map<String, String> unidades;
  final Map<String, CanalMinMax> canales;

  /// Tiempo relativo al inicio detectado de la crisis, en segundos.
  List<double?> get tiemposRelativosSeg => [
    for (final t in tMs) t == null ? null : (t - tMsInicioCrisis) / 1000.0,
  ];

  CanalMinMax canal(String nombre) => canales[nombre] ?? CanalMinMax.vacio;

  factory SenalSub.fromJson(Map<String, dynamic> json) {
    final versionRaw = json['version'];
    final version = versionRaw is num ? versionRaw.toInt() : -1;
    if (version != 1) {
      throw FormatException('Versión de .sub.json no soportada: $versionRaw');
    }
    final tMsInicio = json['t_ms_inicio_crisis'];
    final tDesde = json['t_desde_ms'];
    final tHasta = json['t_hasta_ms'];
    if (tMsInicio is! num || tDesde is! num || tHasta is! num) {
      throw const FormatException(
        'Faltan marcas de tiempo en el archivo .sub.json.',
      );
    }

    final unidades = <String, String>{};
    final uRaw = json['unidades'];
    if (uRaw is Map) {
      for (final entry in uRaw.entries) {
        unidades[entry.key.toString()] = entry.value.toString();
      }
    }

    final canales = <String, CanalMinMax>{};
    final cRaw = json['canales'];
    if (cRaw is Map) {
      for (final entry in cRaw.entries) {
        final val = entry.value;
        if (val is Map) {
          canales[entry.key.toString()] = CanalMinMax(
            min: _listaDoubles(val['min']),
            max: _listaDoubles(val['max']),
          );
        }
      }
    }

    return SenalSub(
      version: version,
      paciente: (json['paciente'] ?? '').toString(),
      idEvento: (json['id_evento'] ?? '').toString(),
      tMsInicioCrisis: tMsInicio.toDouble(),
      tDesdeMs: tDesde.toDouble(),
      tHastaMs: tHasta.toDouble(),
      tMs: _listaDoubles(json['t_ms']),
      unidades: unidades,
      canales: canales,
    );
  }
}

class IntervaloFase {
  const IntervaloFase(this.desdeSeg, this.hastaSeg);

  final double desdeSeg;
  final double hastaSeg;

  double get duracionSeg => math.max(0.0, hastaSeg - desdeSeg);
}

class FasesCrisis {
  const FasesCrisis({
    required this.preIctal,
    this.ictal,
    this.postIctal,
    required this.enCurso,
  });

  final IntervaloFase preIctal;
  final IntervaloFase? ictal;
  final IntervaloFase? postIctal;
  final bool enCurso;
}

/// Divide la ventana `[xMin, xMax]` en pre-ictal, ictal y post-ictal.
FasesCrisis calcularFases({
  required double xMin,
  required double xMax,
  required double inicioSeg,
  double? finSeg,
}) {
  final ini = inicioSeg.clamp(xMin, xMax);
  if (finSeg == null) {
    return FasesCrisis(
      preIctal: IntervaloFase(xMin, ini),
      ictal: null,
      postIctal: null,
      enCurso: true,
    );
  }
  final fin = finSeg.clamp(ini, xMax);
  return FasesCrisis(
    preIctal: IntervaloFase(xMin, ini),
    ictal: IntervaloFase(ini, fin),
    postIctal: IntervaloFase(fin, xMax),
    enCurso: false,
  );
}

/// Arma el cuerpo del UPDATE en `crisis` respetando la política `crisis_revisar`.
Map<String, dynamic> construirPayloadRevision({
  required EstadoRevision revision,
  required String revisadaPor,
  DateTime? revisadaEn,
  DateTime? inicioCorregido,
  DateTime? finCorregido,
  String? nota,
}) {
  if (inicioCorregido != null &&
      finCorregido != null &&
      !finCorregido.isAfter(inicioCorregido)) {
    throw ArgumentError('El fin debe ser posterior al inicio.');
  }
  final notaLimpia = nota?.trim();
  return {
    'revision': revision.valor,
    'inicio_corregido': inicioCorregido?.toUtc().toIso8601String(),
    'fin_corregido': finCorregido?.toUtc().toIso8601String(),
    'revisada_por': revisadaPor,
    'revisada_en': revisadaEn?.toUtc().toIso8601String() ?? 'now',
    'nota': (notaLimpia == null || notaLimpia.isEmpty) ? null : notaLimpia,
  };
}

/// Lectura de señales reducidas en Storage y guardado de revisión en `crisis`.
class VistaCrisisDatos {
  VistaCrisisDatos(this._cliente);

  final SupabaseClient _cliente;

  /// Busca la fila `submuestreada = true` en `senales` y descarga el `.sub.json`.
  /// Devuelve `null` si la crisis aún no tiene archivo reducido registrado.
  Future<SenalSub?> cargarSenalReducida(
    Crisis crisis,
    String pacienteCodigo,
  ) async {
    final crisisId = crisis.id;

    if (crisisId == null) {
      throw const FormatException('Crisis sin identificador.');
    }
    final filas = await _cliente
        .from('senales')
        .select(
          'ruta_storage, submuestreada, t_desde_ms, t_hasta_ms, frecuencia_hz',
        )
        .eq('crisis_id', crisisId)
        .eq('submuestreada', true)
        .order('t_desde_ms', ascending: true)
        .order('ruta_storage', ascending: true)
        .limit(1);
    if (filas.isEmpty) return null;

    final ruta = filas.first['ruta_storage'] as String;
    final objeto = objetoDesdeRutaStorage(ruta);
    final bytes = await _cliente.storage.from('senales').download(objeto);
    final mapa = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final sub = SenalSub.fromJson(mapa);
    validarSenalDeCrisis(sub, crisis, pacienteCodigo);
    return sub;
  }

  Future<Crisis> guardarRevision({
    required Crisis crisisOriginal,
    required EstadoRevision revision,
    required String revisadaPor,
    DateTime? inicioCorregido,
    DateTime? finCorregido,
    String? nota,
  }) async {
    validarCrisisCerrada(crisisOriginal);

    final crisisId = crisisOriginal.id;

    if (crisisId == null) {
      throw StateError('Crisis sin identificador.');
    }

    final inicio = inicioCorregido ?? crisisOriginal.inicio;
    final fin = finCorregido ?? crisisOriginal.fin!;

    if (!fin.isAfter(inicio)) {
      throw ArgumentError('El fin debe ser posterior al inicio.');
    }

    final actual = await _cliente
        .from('crisis')
        .select('revision, revisada_por, revisada_en')
        .eq('id', crisisId)
        .eq('paciente_id', crisisOriginal.pacienteId)
        .maybeSingle();

    if (actual == null || !revisionCoincide(crisisOriginal, actual)) {
      throw const ConflictoRevision();
    }

    final payload = construirPayloadRevision(
      revision: revision,
      revisadaPor: revisadaPor,
      inicioCorregido: inicioCorregido,
      finCorregido: finCorregido,
      nota: nota,
    );

    var consulta = _cliente
        .from('crisis')
        .update(payload)
        .eq('id', crisisId)
        .eq('paciente_id', crisisOriginal.pacienteId)
        .eq('revision', crisisOriginal.revision.valor)
        .not('fin', 'is', null);

    final marca = actual['revisada_en'] as String?;

    consulta = marca == null
        ? consulta.isFilter('revisada_en', null)
        : consulta.eq('revisada_en', marca);

    final fila = await consulta.select().maybeSingle();

    if (fila == null) {
      throw const ConflictoRevision();
    }

    return Crisis.fromJson(fila);
  }
}

/// Impide graficar archivos asociados a otro paciente o crisis.
void validarSenalDeCrisis(SenalSub sub, Crisis crisis, String pacienteCodigo) {
  if (pacienteCodigo.isEmpty || sub.paciente != pacienteCodigo) {
    throw const FormatException('La senal pertenece a otro paciente.');
  }

  if (sub.tMsInicioCrisis != crisis.tMsInicio) {
    throw const FormatException(
      'El inicio de la senal no corresponde a la crisis.',
    );
  }
}

double duracionIctalReal(double inicio, double fin) =>
    math.max(0.0, fin - inicio);

void validarCrisisCerrada(Crisis crisis) {
  if (crisis.fin == null) {
    throw StateError('La crisis todavia esta abierta.');
  }
}

class ConflictoRevision implements Exception {
  const ConflictoRevision();
}

bool revisionCoincide(Crisis original, Map<String, dynamic> fila) {
  if (fila['revision'] != original.revision.valor ||
      fila['revisada_por'] != original.revisadaPor) {
    return false;
  }

  final marca = fila['revisada_en'];

  if (marca == null) return original.revisadaEn == null;

  if (marca is! String) return false;

  final fecha = DateTime.tryParse(marca);

  return fecha != null && original.revisadaEn?.isAtSameMomentAs(fecha) == true;
}
