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

  Map<String, dynamic> toJson() => {
    'id': id,
    'rol': rol.valor,
    'nombre': nombre,
  };
}

class Paciente {
  const Paciente({required this.id, required this.codigo});

  final String id;
  final String codigo; // ej. P-007

  factory Paciente.fromJson(Map<String, dynamic> json) =>
      Paciente(id: json['id'] as String, codigo: json['codigo'] as String);

  Map<String, dynamic> toJson() => {'id': id, 'codigo': codigo};
}

class Crisis {
  const Crisis({
    required this.id,
    required this.pacienteId,
    required this.inicio,
    this.fin,
    this.confianza,
    this.revision = EstadoRevision.sinRevisar,
  });

  final String id;
  final String pacienteId;
  final DateTime inicio;
  final DateTime? fin; // vacío mientras la crisis sigue en curso
  final int? confianza; // 0 a 100
  final EstadoRevision revision;

  factory Crisis.fromJson(Map<String, dynamic> json) => Crisis(
    id: json['id'] as String,
    pacienteId: json['paciente_id'] as String,
    inicio: DateTime.parse(json['inicio'] as String),
    fin: json['fin'] == null ? null : DateTime.parse(json['fin'] as String),
    confianza: json['confianza'] as int?,
    revision: EstadoRevision.desdeTexto(json['revision'] as String),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'paciente_id': pacienteId,
    'inicio': inicio.toUtc().toIso8601String(),
    'fin': fin?.toUtc().toIso8601String(),
    'confianza': confianza,
    'revision': revision.valor,
  };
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

  static DateTime? _fecha(Object? valor) =>
      valor == null ? null : DateTime.parse(valor as String);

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
}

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
}
