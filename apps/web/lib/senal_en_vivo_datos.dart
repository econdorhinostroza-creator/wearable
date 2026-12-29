import 'dart:math' as math;

enum EstadoEnVivo { esperando, enVivo, sinSenal }

/// Trozo de senal (~1 s) recibido por Realtime broadcast.
/// Nombres de campos provisionales alineados con el contrato .sub.json
/// hasta confirmar el payload final con la app.
class TrozoEnVivo {
  const TrozoEnVivo({
    required this.bootId,
    required this.tMs,
    required this.accXG,
    required this.accYG,
    required this.accZG,
    required this.ppgIr,
    required this.edaUs,
  });

  final int bootId;
  final List<int> tMs;
  final List<double?> accXG;
  final List<double?> accYG;
  final List<double?> accZG;
  final List<double?> ppgIr;
  final List<double?> edaUs;

  static TrozoEnVivo desdeJson(Map<String, dynamic> json) {
    final bootId = json['boot_id'];
    if (bootId is! num) {
      throw const FormatException('Falta boot_id numerico');
    }
    final rawT = json['t_ms'];
    if (rawT is! List || rawT.isEmpty) {
      throw const FormatException('Falta lista t_ms no vacia');
    }
    final tMs = <int>[
      for (final v in rawT)
        if (v is num) v.round() else throw const FormatException('t_ms invalido'),
    ];

    List<double?> leerCanal(String clave) {
      final raw = json[clave];
      if (raw == null) {
        return List<double?>.filled(tMs.length, null);
      }
      if (raw is! List || raw.length != tMs.length) {
        throw FormatException('Canal $clave no coincide con t_ms');
      }
      return <double?>[
        for (final v in raw) v is num ? v.toDouble() : null,
      ];
    }

    return TrozoEnVivo(
      bootId: bootId.round(),
      tMs: tMs,
      accXG: leerCanal('acc_x_g'),
      accYG: leerCanal('acc_y_g'),
      accZG: leerCanal('acc_z_g'),
      ppgIr: leerCanal('ppg_ir'),
      edaUs: leerCanal('eda_us'),
    );
  }
}

/// Ventana deslizante en memoria para graficar senal en vivo sin crecer sin limite.
class BufferEnVivo {
  BufferEnVivo({this.ventanaMs = 30000});

  final int ventanaMs;

  int? _bootId;
  final List<int> _tMs = <int>[];
  final List<double?> _accXG = <double?>[];
  final List<double?> _accYG = <double?>[];
  final List<double?> _accZG = <double?>[];
  final List<double?> _ppgIr = <double?>[];
  final List<double?> _edaUs = <double?>[];

  int? get bootId => _bootId;
  int get longitud => _tMs.length;
  bool get estaVacio => _tMs.isEmpty;
  List<int> get tMs => List<int>.unmodifiable(_tMs);
  List<double?> get accXG => List<double?>.unmodifiable(_accXG);
  List<double?> get accYG => List<double?>.unmodifiable(_accYG);
  List<double?> get accZG => List<double?>.unmodifiable(_accZG);
  List<double?> get ppgIr => List<double?>.unmodifiable(_ppgIr);
  List<double?> get edaUs => List<double?>.unmodifiable(_edaUs);

  bool get tieneEda => _edaUs.any((v) => v != null);

  /// Agrega un trozo; si cambia boot_id, reinicia el bufer porque el reloj vuelve a 0.
  /// Ignora muestras duplicadas o fuera de orden (t_ms <= ultimo).
  bool agregar(TrozoEnVivo trozo) {
    if (trozo.tMs.isEmpty) return false;

    if (_bootId != null && trozo.bootId != _bootId) {
      limpiar();
    }
    _bootId = trozo.bootId;

    var ultimo = _tMs.isEmpty ? null : _tMs.last;
    var agregadas = 0;
    for (var i = 0; i < trozo.tMs.length; i++) {
      final t = trozo.tMs[i];
      if (ultimo != null && t <= ultimo) continue;
      ultimo = t;
      _tMs.add(t);
      _accXG.add(trozo.accXG[i]);
      _accYG.add(trozo.accYG[i]);
      _accZG.add(trozo.accZG[i]);
      _ppgIr.add(trozo.ppgIr[i]);
      _edaUs.add(trozo.edaUs[i]);
      agregadas++;
    }

    if (agregadas > 0) {
      _recortar();
    }
    return agregadas > 0;
  }

  void _recortar() {
    final limite = _tMs.last - ventanaMs;
    var quitar = 0;
    while (quitar < _tMs.length && _tMs[quitar] < limite) {
      quitar++;
    }
    if (quitar == 0) return;
    _tMs.removeRange(0, quitar);
    _accXG.removeRange(0, quitar);
    _accYG.removeRange(0, quitar);
    _accZG.removeRange(0, quitar);
    _ppgIr.removeRange(0, quitar);
    _edaUs.removeRange(0, quitar);
  }

  void limpiar() {
    _bootId = null;
    _tMs.clear();
    _accXG.clear();
    _accYG.clear();
    _accZG.clear();
    _ppgIr.clear();
    _edaUs.clear();
  }

  /// Magnitud de aceleracion (g) para grafico compacto en vivo.
  List<double?> accMagnitudG() {
    final out = <double?>[];
    for (var i = 0; i < _tMs.length; i++) {
      final x = _accXG[i];
      final y = _accYG[i];
      final z = _accZG[i];
      if (x == null || y == null || z == null) {
        out.add(null);
      } else {
        out.add(math.sqrt(x * x + y * y + z * z));
      }
    }
    return out;
  }

  /// PPG con media restada para no depender del offset (MAX30102 18 bits vs Mayo).
  List<double?> ppgSinMedia() {
    var suma = 0.0;
    var n = 0;
    for (final v in _ppgIr) {
      if (v != null) {
        suma += v;
        n++;
      }
    }
    if (n == 0) {
      return List<double?>.filled(_ppgIr.length, null);
    }
    final media = suma / n;
    return <double?>[
      for (final v in _ppgIr) v == null ? null : v - media,
    ];
  }
}

EstadoEnVivo calcularEstadoEnVivo({
  required DateTime? ultimoRecibido,
  required DateTime ahora,
  Duration limiteSinSenal = const Duration(seconds: 5),
}) {
  if (ultimoRecibido == null) return EstadoEnVivo.esperando;
  return ahora.difference(ultimoRecibido) > limiteSinSenal
      ? EstadoEnVivo.sinSenal
      : EstadoEnVivo.enVivo;
}