/// Fecha opcional de una fila JSON (null si viene vacía).
DateTime? _fecha(Object? valor) =>
    valor == null ? null : DateTime.parse(valor as String);

/// Fecha opcional a texto ISO en UTC (null si no hay fecha).
String? _iso(DateTime? fecha) => fecha?.toUtc().toIso8601String();

enum Rol {
  paciente('paciente'),
  enfermero('enfermero'),
  epileptologo('epileptologo'),
  admin('admin');

  const Rol(this.valor);
  final String valor;

  static Rol desdeTexto(String texto) => Rol.values.firstWhere(
        (r) => r.valor == texto,
        orElse: () => throw FormatException('Rol desconocido: $texto'),
      );
}

enum EstadoRevision {
  sinRevisar('sin_revisar'),
  confirmada('confirmada'),
  falsoPositivo('falso_positivo');

  const EstadoRevision(this.valor);
  final String valor;

  static EstadoRevision desdeTexto(String texto) =>
      EstadoRevision.values.firstWhere(
        (e) => e.valor == texto,
        orElse: () => throw FormatException('Revisión desconocida: $texto'),
      );
}

enum Origen {
  real('real'),
  simulada('simulada');

  const Origen(this.valor);
  final String valor;

  static Origen desdeTexto(String texto) => Origen.values.firstWhere(
        (o) => o.valor == texto,
        orElse: () => throw FormatException('Origen desconocido: $texto'),
      );
}

enum Canal {
  push('push'),
  sms('sms');

  const Canal(this.valor);
  final String valor;

  static Canal desdeTexto(String texto) => Canal.values.firstWhere(
        (c) => c.valor == texto,
        orElse: () => throw FormatException('Canal desconocido: $texto'),
      );
}

class Perfil {
  const Perfil({required this.id, required this.rol, required this.nombre});

  final String id;
  final Rol rol;
  final String nombre;

  factory Perfil.fromJson(Map<String, dynamic> json) => Perfil(
        id: json['id'] as String,
        rol: Rol.desdeTexto(json['rol'] as String),
        nombre: json['nombre'] as String,
      );

  Map<String, dynamic> toJson() => {'id': id, 'rol': rol.valor, 'nombre': nombre};
}

class Paciente {
  const Paciente({required this.id, required this.codigo});

  final String id;
  final String codigo; // ej. P-007

  factory Paciente.fromJson(Map<String, dynamic> json) => Paciente(
        id: json['id'] as String,
        codigo: json['codigo'] as String,
      );

  Map<String, dynamic> toJson() => {'id': id, 'codigo': codigo};
}

/// Fila de la tabla `crisis`.
///
/// La clave natural es (dispositivoId, bootId, tMsInicio): reenviar la misma
/// crisis no la duplica. La RPC sincronizar_lote identifica la crisis
/// por su clave natural y no utiliza el id enviado por la app.
class Crisis {
  const Crisis({
    this.id,
    required this.pacienteId,
    required this.dispositivoId,
    required this.bootId,
    required this.tMsInicio,
    required this.inicio,
    this.fin,
    this.confianza,
    this.origen = Origen.real,
    this.revision = EstadoRevision.sinRevisar,
    this.inicioCorregido,
    this.finCorregido,
    this.revisadaPor,
    this.revisadaEn,
    this.nota,
  });

  final String? id;
  final String pacienteId;
  final String dispositivoId;
  final int bootId;
  final int tMsInicio;
  final DateTime inicio;
  final DateTime? fin; // vacío mientras la crisis sigue en curso
  final int? confianza; // 0 a 100
  final Origen origen;
  final EstadoRevision revision;
  final DateTime? inicioCorregido;
  final DateTime? finCorregido;
  final String? revisadaPor;
  final DateTime? revisadaEn;
  final String? nota;

  factory Crisis.fromJson(Map<String, dynamic> json) => Crisis(
        id: json['id'] as String?,
        pacienteId: json['paciente_id'] as String,
        dispositivoId: json['dispositivo_id'] as String,
        bootId: json['boot_id'] as int,
        tMsInicio: json['t_ms_inicio'] as int,
        inicio: DateTime.parse(json['inicio'] as String),
        fin: _fecha(json['fin']),
        confianza: json['confianza'] as int?,
        origen: Origen.desdeTexto(json['origen'] as String),
        revision: EstadoRevision.desdeTexto(json['revision'] as String),
        inicioCorregido: _fecha(json['inicio_corregido']),
        finCorregido: _fecha(json['fin_corregido']),
        revisadaPor: json['revisada_por'] as String?,
        revisadaEn: _fecha(json['revisada_en']),
        nota: json['nota'] as String?,
      );

  /// Todos los campos tal como están en la tabla (para guardar o comparar).
  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'paciente_id': pacienteId,
        'dispositivo_id': dispositivoId,
        'boot_id': bootId,
        't_ms_inicio': tMsInicio,
        'inicio': _iso(inicio),
        'fin': _iso(fin),
        'confianza': confianza,
        'origen': origen.valor,
        'revision': revision.valor,
        'inicio_corregido': _iso(inicioCorregido),
        'fin_corregido': _iso(finCorregido),
        'revisada_por': revisadaPor,
        'revisada_en': _iso(revisadaEn),
        'nota': nota,
      };

  /// Fila para INSERTAR una crisis nueva. La política `crisis_insertar` exige
  /// revision = 'sin_revisar' y revisada_por nulo, así que se fijan aquí sin
  /// importar lo que tenga el objeto. No manda los campos de revisión.
  Map<String, dynamic> toJsonInsertar() => {
        if (id != null) 'id': id,
        'paciente_id': pacienteId,
        'dispositivo_id': dispositivoId,
        'boot_id': bootId,
        't_ms_inicio': tMsInicio,
        'inicio': _iso(inicio),
        'fin': _iso(fin),
        'confianza': confianza,
        'origen': origen.valor,
        'revision': EstadoRevision.sinRevisar.valor,
        'revisada_por': null,
      };
}

/// Fila de la tabla alertas. La base de datos crea las alertas mediante
/// crisis_crea_alertas y escalar_alertas.
/// Visto y falsa alarma se registran mediante marcar_visto
/// y marcar_falsa_alarma, respectivamente.
class Alerta {
  const Alerta({
    required this.id,
    required this.crisisId,
    required this.canal,
    required this.enviadaEn,
    this.destinatarioId,
    this.vistoEn,
    this.escaladaEn,
    this.falsaAlarmaEn,
  });

  final String id;
  final String crisisId;
  final Canal canal;
  final DateTime enviadaEn;
  final String? destinatarioId;
  final DateTime? vistoEn;
  final DateTime? escaladaEn;
  final DateTime? falsaAlarmaEn;

  factory Alerta.fromJson(Map<String, dynamic> json) => Alerta(
        id: json['id'] as String,
        crisisId: json['crisis_id'] as String,
        canal: Canal.desdeTexto(json['canal'] as String),
        enviadaEn: DateTime.parse(json['enviada_en'] as String),
        destinatarioId: json['destinatario_id'] as String?,
        vistoEn: _fecha(json['visto_en']),
        escaladaEn: _fecha(json['escalada_en']),
        falsaAlarmaEn: _fecha(json['falsa_alarma_en']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'crisis_id': crisisId,
        'destinatario_id': destinatarioId,
        'canal': canal.valor,
        'enviada_en': _iso(enviadaEn),
        'visto_en': _iso(vistoEn),
        'escalada_en': _iso(escaladaEn),
        'falsa_alarma_en': _iso(falsaAlarmaEn),
      };
}

/// Fila de la tabla `resumenes`. Su clave natural es
/// (dispositivoId, bootId, tMs): reenviar un lote no duplica filas.
class Resumen {
  const Resumen({
    required this.dispositivoId,
    required this.bootId,
    required this.tMs,
    required this.momento,
    this.fcLpm,
    this.edaUs,
    this.actividad,
    this.calidadPpg,
    this.calidadEda,
    this.calidadAcc,
  });

  final String dispositivoId;
  final int bootId;
  final int tMs;
  final DateTime momento;
  final int? fcLpm;
  final double? edaUs;
  final double? actividad;
  final bool? calidadPpg;
  final bool? calidadEda;
  final bool? calidadAcc;

  factory Resumen.fromJson(Map<String, dynamic> json) => Resumen(
        dispositivoId: json['dispositivo_id'] as String,
        bootId: json['boot_id'] as int,
        tMs: json['t_ms'] as int,
        momento: DateTime.parse(json['momento'] as String),
        fcLpm: json['fc_lpm'] as int?,
        edaUs: (json['eda_us'] as num?)?.toDouble(),
        actividad: (json['actividad'] as num?)?.toDouble(),
        calidadPpg: json['calidad_ppg'] as bool?,
        calidadEda: json['calidad_eda'] as bool?,
        calidadAcc: json['calidad_acc'] as bool?,
      );

  Map<String, dynamic> toJson() => {
        'dispositivo_id': dispositivoId,
        'boot_id': bootId,
        't_ms': tMs,
        'momento': _iso(momento),
        'fc_lpm': fcLpm,
        'eda_us': edaUs,
        'actividad': actividad,
        'calidad_ppg': calidadPpg,
        'calidad_eda': calidadEda,
        'calidad_acc': calidadAcc,
      };
}
