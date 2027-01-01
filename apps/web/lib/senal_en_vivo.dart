import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'senal_en_vivo_conexion.dart';
import 'senal_en_vivo_datos.dart';

/// Vista de senal fisiologica en vivo por Realtime broadcast (J4.2).
/// Canal privado `senales:<codigo>`; evento trozo, contrato v1.
class VistaSenalEnVivo extends StatefulWidget {
  const VistaSenalEnVivo({
    super.key,
    required this.codigoPaciente,
    this.nombrePaciente,
    this.ventanaSegundos = 30,
    this.cliente,
    this.conectarAlIniciar = true,
    this.modoDemoInicial = false,
    this.crearConexion,
    this.reloj,
  });

  final String codigoPaciente;
  final String? nombrePaciente;
  final int ventanaSegundos;
  final SupabaseClient? cliente;
  final bool conectarAlIniciar;
  final bool modoDemoInicial;
  final ConexionSenalEnVivo Function()? crearConexion;
  final DateTime Function()? reloj;

  @override
  State<VistaSenalEnVivo> createState() => _VistaSenalEnVivoState();
}

class _VistaSenalEnVivoState extends State<VistaSenalEnVivo> {
  late final BufferEnVivo _buffer;
  ConexionSenalEnVivo? _conexion;
  Future<void> _cierrePendiente = Future<void>.value();
  int _generacionConexion = 0;
  EstadoCanalSenal _estadoCanal = EstadoCanalSenal.inactivo;
  Timer? _timerEstado;
  Timer? _timerDemo;

  DateTime? _ultimoRecibido;
  EstadoEnVivo _estado = EstadoEnVivo.esperando;
  int _revision = 0;

  bool _modoDemo = false;
  bool _demoSinEda = false;
  int _demoBootId = 1;
  int _demoTMs = 0;

  String get _nombreCanal => 'senales:${widget.codigoPaciente}';
  DateTime _ahora() => (widget.reloj?.call() ?? DateTime.now()).toUtc();

  @override
  void initState() {
    super.initState();
    _buffer = BufferEnVivo(ventanaMs: widget.ventanaSegundos * 1000);
    _timerEstado = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _actualizarEstado(),
    );

    if (widget.modoDemoInicial) {
      _iniciarDemo(actualizarUi: false);
    } else if (widget.conectarAlIniciar) {
      unawaited(_suscribirCanal());
    }
  }

  @override
  void dispose() {
    _timerEstado?.cancel();
    _timerDemo?.cancel();
    unawaited(_desuscribirCanal());
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant VistaSenalEnVivo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.codigoPaciente != widget.codigoPaciente ||
        oldWidget.cliente != widget.cliente) {
      _timerDemo?.cancel();
      _timerDemo = null;
      _modoDemo = false;
      _buffer.limpiar();
      _ultimoRecibido = null;
      _estado = EstadoEnVivo.esperando;
      _estadoCanal = EstadoCanalSenal.inactivo;
      _revision++;
      if (widget.conectarAlIniciar) {
        unawaited(_suscribirCanal());
      } else {
        unawaited(_desuscribirCanal());
      }
    }
  }

  Future<void> _suscribirCanal() async {
    final cierre = _desuscribirCanal();
    final generacion = _generacionConexion;
    if (!mounted || _modoDemo) return;
    setState(() {
      _estadoCanal = EstadoCanalSenal.conectando;
      _ultimoRecibido = null;
      _estado = EstadoEnVivo.esperando;
    });

    bool vigente() =>
        mounted && !_modoDemo && generacion == _generacionConexion;

    await cierre;
    if (!vigente()) return;
    try {
      final conexion =
          widget.crearConexion?.call() ??
          ConexionSenalSupabase(widget.cliente ?? Supabase.instance.client);
      _conexion = conexion;
      await conexion.conectar(
        codigoPaciente: widget.codigoPaciente,
        recibir: (payload) {
          if (vigente() && _estadoCanal == EstadoCanalSenal.conectado) {
            _alRecibirBroadcast(payload);
          }
        },
        estado: (estado) {
          if (!vigente()) return;
          setState(() {
            _estadoCanal = estado;
            if (estado != EstadoCanalSenal.conectado) {
              _ultimoRecibido = null;
              _estado = EstadoEnVivo.esperando;
              if (estado == EstadoCanalSenal.sinSesion) {
                _buffer.limpiar();
                _revision++;
              }
            }
          });
        },
      );
    } catch (_) {
      if (vigente()) {
        setState(() => _estadoCanal = EstadoCanalSenal.error);
        unawaited(_desuscribirCanal());
      }
    }
  }

  Future<void> _desuscribirCanal() {
    _generacionConexion++;
    final conexion = _conexion;
    _conexion = null;
    if (conexion != null) {
      _cierrePendiente = _cierrePendiente.then((_) async {
        try {
          await conexion.cerrar();
        } catch (_) {
          // Los callbacks de la conexion anterior ya estan invalidados.
        }
      });
    }
    return _cierrePendiente;
  }

  void _alRecibirBroadcast(Map<String, dynamic> payload) {
    if (!mounted || _modoDemo) return;
    try {
      final interno = payload['payload'];
      final datos = interno is Map
          ? Map<String, dynamic>.from(interno)
          : payload;
      if (datos['v'] != 1) return;
      final trozo = TrozoEnVivo.desdeJson(datos);
      // Los duplicados, los paquetes antiguos y los invalidos no dan
      // apariencia de actividad ni prolongan el estado En vivo.
      if (!_buffer.agregar(trozo)) return;
      setState(() {
        _ultimoRecibido = _ahora();
        _estado = EstadoEnVivo.enVivo;
        _revision++;
      });
    } on FormatException {
      // Un paquete fuera del contrato no se dibuja.
    } on TypeError {
      // Un objeto con claves incompatibles tambien se descarta.
    }
  }

  void _actualizarEstado() {
    if (!mounted || _modoDemo || _estadoCanal != EstadoCanalSenal.conectado) {
      return;
    }
    final nuevo = calcularEstadoEnVivo(
      ultimoRecibido: _ultimoRecibido,
      ahora: _ahora(),
    );
    if (nuevo != _estado) {
      setState(() => _estado = nuevo);
    }
  }

  void _iniciarDemo({bool actualizarUi = true}) {
    unawaited(_desuscribirCanal());
    _timerDemo?.cancel();
    _modoDemo = true;
    _buffer.limpiar();
    _ultimoRecibido = null;
    _estado = EstadoEnVivo.esperando;
    _estadoCanal = EstadoCanalSenal.inactivo;
    _demoBootId = 1;
    _demoTMs = 0;
    _demoSinEda = false;
    _revision++;
    _emitirTrozoDemo(actualizarUi: actualizarUi);
    _timerDemo = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _emitirTrozoDemo(actualizarUi: true),
    );
  }

  void _detenerDemo() {
    _timerDemo?.cancel();
    _timerDemo = null;
    setState(() {
      _modoDemo = false;
      _buffer.limpiar();
      _ultimoRecibido = null;
      _estado = EstadoEnVivo.esperando;
      _revision++;
    });
    if (widget.conectarAlIniciar) {
      unawaited(_suscribirCanal());
    }
  }

  void _simularReinicio() {
    _demoBootId++;
    _demoTMs = 0;
    if (_modoDemo) {
      _emitirTrozoDemo(actualizarUi: true);
    }
  }

  void _emitirTrozoDemo({required bool actualizarUi}) {
    // 50 muestras por segundo (espaciado de 20 ms), estilo MAX30102 18 bits.
    const n = 50;
    const pasoMs = 20;
    final tMs = <int>[];
    final ax = <double>[];
    final ay = <double>[];
    final az = <double>[];
    final ppg = <double>[];
    final eda = <double?>[];

    for (var i = 0; i < n; i++) {
      final t = _demoTMs + i * pasoMs;
      final seg = t / 1000.0;
      tMs.add(t);
      ax.add(0.15 * math.sin(seg * 4.0));
      ay.add(0.12 * math.cos(seg * 3.1));
      az.add(1.0 + 0.08 * math.sin(seg * 6.5));
      ppg.add(
        (130000.0 + 420.0 * math.sin(seg * 2 * math.pi * 1.25)).roundToDouble(),
      );
      eda.add(_demoSinEda ? null : 2.1 + 0.25 * math.sin(seg * 0.2));
    }
    _demoTMs += n * pasoMs;

    final trozo = TrozoEnVivo(
      bootId: _demoBootId,
      tMs: tMs,
      accXG: ax,
      accYG: ay,
      accZG: az,
      ppgIr: ppg,
      edaUs: eda,
    );
    if (!_buffer.agregar(trozo)) return;
    _revision++;
    if (actualizarUi && mounted) {
      setState(() {});
    }
  }

  bool get _falloCanal =>
      _estadoCanal != EstadoCanalSenal.inactivo &&
      _estadoCanal != EstadoCanalSenal.conectando &&
      _estadoCanal != EstadoCanalSenal.conectado;

  Color _colorEstado() {
    if (_modoDemo) return Colors.indigo;
    if (_falloCanal) return const Color(0xFFC62828);
    if (_estadoCanal != EstadoCanalSenal.conectado) {
      return const Color(0xFFEF6C00);
    }
    switch (_estado) {
      case EstadoEnVivo.enVivo:
        return const Color(0xFF2E7D32);
      case EstadoEnVivo.sinSenal:
        return const Color(0xFFC62828);
      case EstadoEnVivo.esperando:
        return const Color(0xFFEF6C00);
    }
  }

  String _textoEstado() {
    if (_modoDemo) return 'DEMO';
    switch (_estadoCanal) {
      case EstadoCanalSenal.inactivo:
        return 'Esperando senal';
      case EstadoCanalSenal.conectando:
        return 'Autenticando canal y Presence...';
      case EstadoCanalSenal.sinSesion:
        return 'Sesion no autorizada';
      case EstadoCanalSenal.error:
        return 'Error de conexion o permiso del canal privado';
      case EstadoCanalSenal.cerrado:
        return 'Canal desconectado';
      case EstadoCanalSenal.tiempoAgotado:
        return 'Tiempo de conexion agotado';
      case EstadoCanalSenal.falloPresence:
        return 'No se pudo anunciar Presence';
      case EstadoCanalSenal.conectado:
        switch (_estado) {
          case EstadoEnVivo.enVivo:
            return 'En vivo';
          case EstadoEnVivo.sinSenal:
            return 'Sin senal (>5 s)';
          case EstadoEnVivo.esperando:
            return 'Esperando senal';
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final titulo = _modoDemo
        ? 'DEMO - Senales simuladas'
        : 'Senal del paciente · ${widget.codigoPaciente}';
    final colorEstado = _colorEstado();
    final mostrarDatos =
        _modoDemo ||
        (_estadoCanal == EstadoCanalSenal.conectado && _ultimoRecibido != null);
    final tMs = mostrarDatos ? _buffer.tMs : const <int>[];
    final accMag = mostrarDatos ? _buffer.accMagnitudG() : const <double?>[];
    final ppgCentrada = mostrarDatos
        ? _buffer.ppgSinMedia()
        : const <double?>[];
    final eda = mostrarDatos ? _buffer.edaUs : const <double?>[];

    return Scaffold(
      appBar: AppBar(title: Text(titulo)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(
                  avatar: Icon(Icons.circle, size: 12, color: colorEstado),
                  label: Text(_textoEstado()),
                ),
                if (_modoDemo)
                  FilledButton.tonalIcon(
                    onPressed: _detenerDemo,
                    icon: const Icon(Icons.stop),
                    label: const Text('Detener demo'),
                  )
                else
                  FilledButton.tonalIcon(
                    onPressed: () => _iniciarDemo(),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Iniciar demo'),
                  ),
                if (_modoDemo) ...[
                  FilterChip(
                    label: const Text('Simular sin EDA'),
                    selected: _demoSinEda,
                    onSelected: (v) {
                      setState(() {
                        _demoSinEda = v;
                        _buffer.limpiar();
                        _revision++;
                      });
                      _emitirTrozoDemo(actualizarUi: true);
                    },
                  ),
                  OutlinedButton.icon(
                    onPressed: _simularReinicio,
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('Simular reinicio'),
                  ),
                ],
              ],
            ),
            if (_modoDemo)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'DEMO: datos sinteticos, no corresponden al paciente.',
                ),
              ),
            if (!_modoDemo && _falloCanal && widget.conectarAlIniciar)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => unawaited(_suscribirCanal()),
                  child: const Text('Reintentar conexion'),
                ),
              ),
            if (!_modoDemo && _estado == EstadoEnVivo.sinSenal)
              const Text('Ultimas muestras recibidas; no son datos actuales.'),
            const SizedBox(height: 16),
            GraficoSenalEnVivo(
              titulo: 'ACC magnitud',
              unidad: 'g',
              color: const Color(0xFF1565C0),
              tMs: tMs,
              valores: accMag,
              ventanaMs: _buffer.ventanaMs,
              revision: _revision,
            ),
            const SizedBox(height: 12),
            GraficoSenalEnVivo(
              titulo: 'PPG IR (sin media)',
              unidad: 'cuentas',
              color: const Color(0xFFC62828),
              tMs: tMs,
              valores: ppgCentrada,
              ventanaMs: _buffer.ventanaMs,
              revision: _revision,
            ),
            const SizedBox(height: 12),
            GraficoSenalEnVivo(
              titulo: 'EDA',
              unidad: 'µS',
              color: const Color(0xFF6A1B9A),
              tMs: tMs,
              valores: eda,
              ventanaMs: _buffer.ventanaMs,
              revision: _revision,
              mensajeSinDatos: tMs.isEmpty
                  ? 'Sin muestras aun.'
                  : 'Sin canal EDA en los datos recibidos.',
            ),
            const SizedBox(height: 16),
            Text(
              '${_modoDemo ? 'Fuente: simulador local' : 'Canal privado: $_nombreCanal (evento: trozo)'} · '
              'boot_id: ${mostrarDatos ? _buffer.bootId ?? '-' : '-'} · '
              'muestras: ${tMs.length} · '
              'ventana: ${widget.ventanaSegundos} s',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class GraficoSenalEnVivo extends StatelessWidget {
  const GraficoSenalEnVivo({
    super.key,
    required this.titulo,
    required this.unidad,
    required this.color,
    required this.tMs,
    required this.valores,
    required this.ventanaMs,
    required this.revision,
    this.alto = 140,
    this.mensajeSinDatos = 'Sin muestras aun.',
  });

  final String titulo;
  final String unidad;
  final Color color;
  final List<int> tMs;
  final List<double?> valores;
  final int ventanaMs;
  final int revision;
  final double alto;
  final String mensajeSinDatos;

  @override
  Widget build(BuildContext context) {
    final hayValidos = valores.any((v) => v != null && v.isFinite);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  titulo,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 8),
                Text('($unidad)', style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: alto,
              width: double.infinity,
              child: hayValidos
                  ? CustomPaint(
                      painter: _PintorSerieEnVivo(
                        tMs: tMs,
                        valores: valores,
                        color: color,
                        ventanaMs: ventanaMs,
                        revision: revision,
                      ),
                    )
                  : Center(
                      child: Text(
                        mensajeSinDatos,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PintorSerieEnVivo extends CustomPainter {
  _PintorSerieEnVivo({
    required this.tMs,
    required this.valores,
    required this.color,
    required this.ventanaMs,
    required this.revision,
  });

  final List<int> tMs;
  final List<double?> valores;
  final Color color;
  final int ventanaMs;
  final int revision;

  @override
  void paint(Canvas canvas, Size size) {
    if (tMs.isEmpty || valores.isEmpty || size.width <= 0 || size.height <= 0) {
      return;
    }

    double? minV;
    double? maxV;
    for (final v in valores) {
      if (v == null || !v.isFinite) continue;
      if (minV == null || v < minV) minV = v;
      if (maxV == null || v > maxV) maxV = v;
    }
    if (minV == null || maxV == null) return;

    if ((maxV - minV).abs() < 1e-9) {
      minV -= 0.5;
      maxV += 0.5;
    } else {
      final margen = (maxV - minV) * 0.08;
      minV -= margen;
      maxV += margen;
    }

    const margenIzq = 52.0;
    const margenDer = 8.0;
    const margenSup = 8.0;
    const margenInf = 10.0;
    final anchoGraf = math.max(1.0, size.width - margenIzq - margenDer);
    final altoGraf = math.max(1.0, size.height - margenSup - margenInf);

    final pinturaRejilla = Paint()
      ..color = Colors.grey.withValues(alpha: 0.25)
      ..strokeWidth = 1;

    for (final f in [0.0, 0.5, 1.0]) {
      final y = margenSup + altoGraf * f;
      canvas.drawLine(
        Offset(margenIzq, y),
        Offset(margenIzq + anchoGraf, y),
        pinturaRejilla,
      );
    }

    _dibujarEtiqueta(canvas, _formatear(maxV), Offset(0, margenSup - 6));
    _dibujarEtiqueta(
      canvas,
      _formatear((minV + maxV) / 2),
      Offset(0, margenSup + altoGraf / 2 - 6),
    );
    _dibujarEtiqueta(
      canvas,
      _formatear(minV),
      Offset(0, margenSup + altoGraf - 6),
    );

    final tFin = tMs.last.toDouble();
    final tInicio = tFin - ventanaMs.toDouble();
    final rangoT = math.max(1.0, tFin - tInicio);
    final rangoV = maxV - minV;

    final pinturaLinea = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    var enTrazo = false;
    for (var i = 0; i < tMs.length; i++) {
      if (i > 0 && haySaltoTiempo(tMs[i - 1], tMs[i])) enTrazo = false;
      final v = valores[i];
      if (v == null || !v.isFinite) {
        enTrazo = false;
        continue;
      }
      final x =
          margenIzq + ((tMs[i] - tInicio) / rangoT).clamp(0.0, 1.0) * anchoGraf;
      final y = margenSup + (1.0 - (v - minV) / rangoV) * altoGraf;
      if (!enTrazo) {
        path.moveTo(x, y);
        enTrazo = true;
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, pinturaLinea);
  }

  void _dibujarEtiqueta(Canvas canvas, String texto, Offset origen) {
    final tp = TextPainter(
      text: TextSpan(
        text: texto,
        style: const TextStyle(color: Colors.grey, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 48);
    tp.paint(canvas, origen);
  }

  String _formatear(double v) {
    final abs = v.abs();
    if (abs >= 1000) return v.toStringAsFixed(0);
    if (abs >= 10) return v.toStringAsFixed(1);
    return v.toStringAsFixed(2);
  }

  @override
  bool shouldRepaint(covariant _PintorSerieEnVivo oldDelegate) {
    return oldDelegate.revision != revision ||
        oldDelegate.color != color ||
        oldDelegate.ventanaMs != ventanaMs;
  }
}
