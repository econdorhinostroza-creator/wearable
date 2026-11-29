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
