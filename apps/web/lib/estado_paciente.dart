/// Estado de un paciente en el panel del enfermero.
enum EstadoPaciente { enCrisis, normal, sinDatos }

/// Minutos sin datos a partir de los cuales el panel muestra SIN DATOS.
const int minutosSinDatos = 10;

/// Decide el estado: una crisis en curso manda; si no, depende de qué tan
/// reciente es el último dato recibido.
EstadoPaciente calcularEstado({
  required DateTime ahora,
  required DateTime? ultimoDato,
  required bool crisisActiva,
  int minutosLimite = minutosSinDatos,
}) {
  if (crisisActiva) return EstadoPaciente.enCrisis;
  if (ultimoDato == null) return EstadoPaciente.sinDatos;
  final antiguedad = ahora.difference(ultimoDato);
  return antiguedad > Duration(minutes: minutosLimite)
      ? EstadoPaciente.sinDatos
      : EstadoPaciente.normal;
}

String textoEstado(EstadoPaciente estado) => switch (estado) {
  EstadoPaciente.enCrisis => 'EN CRISIS',
  EstadoPaciente.normal => 'NORMAL',
  EstadoPaciente.sinDatos => 'SIN DATOS',
};

String _dos(int n) => n.toString().padLeft(2, '0');

/// Hora con formato HH:MM:SS. Recibe un DateTime cuyos campos ya son la hora de Lima.
String horaCorta(DateTime t) =>
    '${_dos(t.hour)}:${_dos(t.minute)}:${_dos(t.second)}';

/// Fecha y hora con formato DD/MM HH:MM:SS (hora de Lima).
String fechaHoraCorta(DateTime t) =>
    '${_dos(t.day)}/${_dos(t.month)} ${horaCorta(t)}';

/// Fecha completa en hora de Lima.
String fechaHoraCompleta(DateTime t) =>
    '${_dos(t.day)}/${_dos(t.month)}/${t.year} ${horaCorta(t)}';
