import 'package:wearable_core/wearable_core.dart';

/// Las crisis marcadas como falso positivo no cuentan para los patrones.
bool cuentaParaPatrones(Crisis c) =>
    c.origen == Origen.real && c.revision != EstadoRevision.falsoPositivo;

/// Si el epileptólogo corrigió el inicio, se usa el corregido.
DateTime inicioEfectivo(Crisis c) => c.inicioCorregido ?? c.inicio;

/// Utiliza el fin corregido cuando existe.
DateTime? finEfectivo(Crisis c) => c.finCorregido ?? c.fin;

/// Cuenta de crisis por día de la semana (0 = lunes ... 6 = domingo) y hora (0 a 23),
/// en hora de Lima.
List<List<int>> mapaCalor(Iterable<DateTime> iniciosUtc) {
  final mapa = List.generate(7, (_) => List.filled(24, 0));
  for (final t in iniciosUtc) {
    final lima = utcALima(t);
    mapa[lima.weekday - 1][lima.hour]++;
  }
  return mapa;
}

class MesConteo {
  const MesConteo(this.anio, this.mes, this.cantidad);

  final int anio;
  final int mes;
  final int cantidad;

  String get etiqueta => '$anio-${mes.toString().padLeft(2, '0')}';
}

/// Crisis por mes (hora de Lima) de los últimos [meses] meses, el último es el mes actual.
List<MesConteo> crisisPorMes(
  Iterable<DateTime> iniciosUtc, {
  required DateTime ahora,
  int meses = 12,
}) {
  final hoy = utcALima(ahora);
  final cuentas = <int, int>{};
  for (final t in iniciosUtc) {
    final l = utcALima(t);
    final clave = l.year * 12 + (l.month - 1);
    cuentas[clave] = (cuentas[clave] ?? 0) + 1;
  }
  final lista = <MesConteo>[];
  for (var i = meses - 1; i >= 0; i--) {
    final f = DateTime.utc(
      hoy.year,
      hoy.month - i,
      1,
    ); // Dart normaliza los meses
    lista.add(
      MesConteo(f.year, f.month, cuentas[f.year * 12 + (f.month - 1)] ?? 0),
    );
  }
  return lista;
}

/// Duración de la crisis: mm:ss, h:mm:ss si pasa de una hora, o "en curso".
String duracionTexto(DateTime inicio, DateTime? fin) {
  if (fin == null) return 'en curso';
  if (fin.isBefore(inicio)) return 'Intervalo invalido';
  final s = fin.difference(inicio).inSeconds;
  String dos(int n) => n.toString().padLeft(2, '0');
  if (s >= 3600) return '${s ~/ 3600}:${dos((s % 3600) ~/ 60)}:${dos(s % 60)}';
  return '${dos(s ~/ 60)}:${dos(s % 60)}';
}

String textoRevision(EstadoRevision r) => switch (r) {
  EstadoRevision.sinRevisar => 'Sin revisar',
  EstadoRevision.confirmada => 'Confirmada',
  EstadoRevision.falsoPositivo => 'Falso positivo',
};

String textoRevisionRegistro(Crisis c, {required bool falsaAlarmaPaciente}) {
  final revision = textoRevision(c.revision);

  return falsaAlarmaPaciente
      ? '$revision - Falsa alarma indicada por el paciente'
      : revision;
}
