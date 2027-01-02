import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

import 'paciente_datos.dart';
import 'reporte_paciente.dart';
import 'sesion.dart';

class VistaPaciente extends StatefulWidget {
  const VistaPaciente({super.key, this.fuente, this.descargar, this.salir});

  final FuentePaciente? fuente;
  final Future<bool> Function(Uint8List, String)? descargar;
  final Future<void> Function()? salir;

  @override
  State<VistaPaciente> createState() => _VistaPacienteState();
}

class _VistaPacienteState extends State<VistaPaciente> {
  late final FuentePaciente _fuente;
  late final StreamSubscription<String?> _suscripcion;
  late PeriodoPaciente _periodo;
  DatosPaciente? _datos;
  String? _usuario;
  String? _error;
  bool _cargando = true;
  bool _exportando = false;
  bool _simuladas = false;
  int _generacion = 0;

  @override
  void initState() {
    super.initState();
    final hoy = diaLima(DateTime.now());
    _periodo = PeriodoPaciente(
      DateTime(hoy.year, hoy.month, hoy.day - 29),
      hoy,
    );
    _fuente = widget.fuente ?? PacienteDatos(Supabase.instance.client);
    _usuario = _fuente.usuarioActual;
    _suscripcion = _fuente.cambiosSesion.listen(
      (identidad) {
        if (!mounted) return;
        if (identidad != _usuario || _usuario != _fuente.usuarioActual) {
          _usuario = _fuente.usuarioActual;
          unawaited(_cargar());
        }
      },
      onError: (Object _) {
        if (!mounted) return;
        _generacion++;
        setState(() {
          _datos = null;
          _cargando = false;
          _exportando = false;
          _error =
              'No se pudo verificar la sesión. Actualiza o vuelve a entrar.';
        });
      },
    );
    unawaited(_cargar());
  }

  bool _vigente(int g, String? usuario) =>
      mounted &&
      g == _generacion &&
      usuario != null &&
      usuario == _fuente.usuarioActual;

  Future<void> _cargar() async {
    final g = ++_generacion;
    final usuario = _fuente.usuarioActual;
    final periodo = _periodo;
    _usuario = usuario;
    setState(() {
      _datos = null;
      _error = null;
      _cargando = usuario != null;
      _exportando = false;
      if (usuario == null) _error = 'Inicia sesión con tu cuenta de paciente.';
    });
    if (usuario == null) return;
    try {
      final datos = await _fuente.cargar(periodo);
      if (!_vigente(g, usuario)) return;
      if (datos != null && datos.usuarioId != usuario) {
        throw StateError('Respuesta de otra cuenta.');
      }
      setState(() {
        _datos = datos;
        _cargando = false;
      });
    } catch (_) {
      if (!_vigente(g, usuario)) return;
      setState(() {
        _datos = null;
        _cargando = false;
        _error = 'No se pudieron cargar tus registros. Intenta de nuevo.';
      });
    }
  }

  Future<void> _elegirPeriodo() async {
    final g = _generacion;
    final usuario = _fuente.usuarioActual;
    final hoy = diaLima(DateTime.now());
    final rango = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: hoy,
      initialDateRange: DateTimeRange(
        start: _periodo.desde,
        end: _periodo.hasta,
      ),
      helpText: 'Seleccionar periodo (Lima)',
      saveText: 'Aplicar',
      cancelText: 'Cancelar',
    );
    if (rango == null || !_vigente(g, usuario)) return;
    _periodo = PeriodoPaciente(rango.start, rango.end);
    await _cargar();
  }

  Future<void> _exportar() async {
    final datos = _datos;
    final g = _generacion;
    final usuario = _fuente.usuarioActual;
    if (datos == null ||
        datos.usuarioId != usuario ||
        !_vigente(g, usuario) ||
        _cargando ||
        _exportando) {
      return;
    }
    final periodo = _periodo;
    final simuladas = _simuladas;
    if (datos.filtrar(periodo, simuladas: simuladas).length >
        maximoFilasReporte) {
      _mensaje('Elige un periodo con hasta $maximoFilasReporte registros.');
      return;
    }
    setState(() => _exportando = true);
    try {
      final bytes = await generarReportePaciente(
        datos,
        periodo,
        incluirSimuladas: simuladas,
        generadoEn: DateTime.now(),
      );
      if (!_vigente(g, usuario)) return;
      final fecha = fechaPaciente(periodo.hasta).replaceAll('/', '-');
      final nombre = 'reporte-wearable-$fecha.pdf';
      final descargar =
          widget.descargar ??
          (Uint8List b, String n) => Printing.sharePdf(bytes: b, filename: n);
      final ok = await descargar(bytes, nombre);
      if (_vigente(g, usuario) && !ok) {
        _mensaje('No se completó la descarga del PDF.');
      }
    } catch (_) {
      if (_vigente(g, usuario)) _mensaje('No se pudo generar el PDF.');
    } finally {
      if (_vigente(g, usuario)) setState(() => _exportando = false);
    }
  }

  void _mensaje(String texto) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  Future<void> _salir() async {
    _generacion++;
    setState(() {
      _datos = null;
      _exportando = false;
      _cargando = false;
      _error = 'Cerrando sesión...';
    });
    try {
      await (widget.salir ?? sesion.cerrarSesion)();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'No se pudo cerrar sesión. Intenta nuevamente.',
        );
      }
    }
  }

  @override
  void dispose() {
    _generacion++;
    unawaited(_suscripcion.cancel());
    super.dispose();
  }

  Widget _indicador(String titulo, int total) => SizedBox(
    width: 170,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$total', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 4),
            Text(titulo),
          ],
        ),
      ),
    ),
  );

  Widget _fila(DatosPaciente datos, Crisis c) {
    final simulada = c.origen == Origen.simulada;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  fechaHoraPaciente(c.inicioCorregido ?? c.inicio),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Chip(label: Text(simulada ? 'Simulada' : 'Real')),
              ],
            ),
            Text('Duración: ${duracionPaciente(c)}'),
            Text(
              'Confianza del algoritmo: ${c.confianza == null ? "No disponible" : "${c.confianza} %"}',
            ),
            Text('Revisión: ${datos.revision(c)}'),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final datos = _datos;
    if (datos == null || datos.usuarioId != _fuente.usuarioActual) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Vista del paciente'),
          actions: [TextButton(onPressed: _salir, child: const Text('Salir'))],
        ),
        body: Center(
          child: _cargando
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _error ?? 'No hay un paciente vinculado a tu cuenta.',
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _cargar,
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }
    final propias = datos.filtrar(_periodo, simuladas: _simuladas);
    final resumen = ResumenPaciente(propias);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Vista del paciente'),
        actions: [
          IconButton(
            onPressed: _exportando ? null : _cargar,
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh),
          ),
          TextButton(onPressed: _salir, child: const Text('Salir')),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'Mis registros · ${datos.paciente.codigo}',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _exportando ? null : _elegirPeriodo,
                    icon: const Icon(Icons.date_range),
                    label: Text(_periodo.etiqueta),
                  ),
                  FilledButton.icon(
                    onPressed: _exportando ? null : _exportar,
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: Text(_exportando ? 'Generando...' : 'Descargar PDF'),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Incluir simulaciones'),
                subtitle: const Text(
                  'Las simulaciones no son eventos clínicos.',
                ),
                value: _simuladas,
                onChanged: _exportando
                    ? null
                    : (valor) => setState(() => _simuladas = valor),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _indicador('Reales confirmados', resumen.confirmadas),
                  _indicador('Reales sin revisar', resumen.sinRevisar),
                  _indicador(
                    'Reales falsos positivos',
                    resumen.falsosPositivos,
                  ),
                  if (_simuladas) _indicador('Simulaciones', resumen.simuladas),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                'Historial (${propias.length}) · hora de Lima',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const Text(
                'Los registros del dispositivo no sustituyen una evaluación clínica.',
              ),
              const SizedBox(height: 8),
              if (propias.isEmpty)
                const Text('No hay registros en el periodo seleccionado.'),
              ...propias.map((c) => _fila(datos, c)),
            ],
          ),
        ),
      ),
    );
  }
}
