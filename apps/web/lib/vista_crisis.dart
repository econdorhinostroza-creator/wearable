import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

import 'estado_paciente.dart';
import 'patrones.dart';
import 'sesion.dart';
import 'vista_crisis_datos.dart';

const _colPre = Color(0x1C1E88E5);
const _colIct = Color(0x2BE53935);
const _colPost = Color(0x1CFB8C00);
const _colIni = Color(0xFFC62828);
const _colFin = Color(0xFFEF6C00);

String _fmtSeg(double seg) {
  final a = seg.abs().round();
  final m = (a ~/ 60).toString().padLeft(2, '0');
  final s = (a % 60).toString().padLeft(2, '0');
  final signo = a == 0 ? '' : (seg < 0 ? '-' : '+');
  return '$signo$m:$s';
}

String _fmtDur(double seg) {
  final a = seg.round();
  return '${(a ~/ 60).toString().padLeft(2, '0')}:${(a % 60).toString().padLeft(2, '0')}';
}

String _numCorto(double v) {
  final a = v.abs();
  if (a >= 100) return v.toStringAsFixed(0);
  if (a >= 10) return v.toStringAsFixed(1);
  return v.toStringAsFixed(2);
}

class VistaCrisis extends StatefulWidget {
  const VistaCrisis({
    super.key,
    required this.crisis,
    required this.pacienteCodigo,
  });

  final Crisis crisis;
  final String pacienteCodigo;

  @override
  State<VistaCrisis> createState() => _VistaCrisisState();
}

class _VistaCrisisState extends State<VistaCrisis> {
  late final VistaCrisisDatos _datos;
  late final TextEditingController _notaCtrl;
  SenalSub? _senal;
  bool _cargando = true;
  bool _guardando = false;
  String? _errorSenal;
  String? _errorGuardar;

  late double _inicioSeg;
  double? _finOrigSeg;
  double? _finSeg;
  bool _inicioMod = false;
  bool _finMod = false;

  @override
  void initState() {
    super.initState();
    final c = widget.crisis;
    _datos = VistaCrisisDatos(Supabase.instance.client);
    _notaCtrl = TextEditingController(text: c.nota ?? '');
    _inicioSeg =
        (c.inicioCorregido ?? c.inicio).difference(c.inicio).inMilliseconds /
        1000.0;
    _finOrigSeg = c.fin == null
        ? null
        : c.fin!.difference(c.inicio).inMilliseconds / 1000.0;
    final finRef = c.finCorregido ?? c.fin;
    _finSeg = finRef == null
        ? null
        : finRef.difference(c.inicio).inMilliseconds / 1000.0;
    _inicioMod = c.inicioCorregido != null;
    _finMod = c.finCorregido != null;
    _cargarSenal();
  }

  @override
  void dispose() {
    _notaCtrl.dispose();
    super.dispose();
  }

  DateTime _aUtc(double seg) => widget.crisis.inicio.toUtc().add(
    Duration(milliseconds: (seg * 1000).round()),
  );

  Future<void> _cargarSenal() async {
    setState(() {
      _cargando = true;
      _errorSenal = null;
      _senal = null;
    });

    try {
      final sub = await _datos.cargarSenalReducida(
        widget.crisis,
        widget.pacienteCodigo,
      );

      if (!mounted) return;

      setState(() {
        _senal = sub;
        _cargando = false;
      });
    } on FormatException {
      if (!mounted) return;

      setState(() {
        _cargando = false;
        _errorSenal = 'El archivo no corresponde a esta crisis o tiene un formato invalido.';
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _cargando = false;
        _errorSenal = 'No se pudo descargar la senal.';
      });
    }
  }

  void _moverInicio(double v) => setState(() {
    _inicioSeg = v.clamp(ventanaInicioSeg, ventanaFinSeg).roundToDouble();
    _inicioMod = true;
    _errorGuardar = null;
  });

  void _moverFin(double v) => setState(() {
    _finSeg = v.clamp(ventanaInicioSeg, ventanaFinSeg).roundToDouble();
    _finMod = true;
    _errorGuardar = null;
  });

  Future<void> _guardar(EstadoRevision revision) async {
    if (_guardando || _cargando || _errorSenal != null) return;

    final revisadaPor = sesion.perfil?.id;

    if (widget.crisis.id == null || revisadaPor == null) {
      setState(() => _errorGuardar = 'Falta la crisis o la sesion.');
      return;
    }

    if (widget.crisis.fin == null) {
      setState(() => _errorGuardar = 'Espera a que se cierre la crisis.');
      return;
    }

    if (_finSeg == null || _finSeg! <= _inicioSeg) {
      setState(() => _errorGuardar = 'El fin debe ser posterior al inicio.');
      return;
    }

    setState(() {
      _guardando = true;
      _errorGuardar = null;
    });

    try {
      final actualizada = await _datos.guardarRevision(
        crisisOriginal: widget.crisis,
        revision: revision,
        revisadaPor: revisadaPor,
        inicioCorregido: _inicioMod ? _aUtc(_inicioSeg) : null,
        finCorregido: (_finMod && _finSeg != null) ? _aUtc(_finSeg!) : null,
        nota: _notaCtrl.text,
      );

      if (!mounted) return;

      Navigator.of(context).pop(actualizada);
    } on ConflictoRevision {
      if (!mounted) return;

      setState(() {
        _guardando = false;
        _errorGuardar = 'La crisis cambio desde que la abriste. Regresa al registro y vuelve a abrirla.';
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _guardando = false;
        _errorGuardar = 'No se pudo guardar la revision.';
      });
    }
  }

  Widget _chipFase(String nombre, String texto, Color fondo) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: fondo,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text('$nombre: $texto', style: const TextStyle(fontSize: 12)),
  );

  Widget _controlMarca({
    required String etiqueta,
    required double valor,
    required Color color,
    required ValueChanged<double> onChanged,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '$etiqueta: ${_fmtSeg(valor)} (${horaCorta(utcALima(_aUtc(valor)))})',
            style: TextStyle(fontWeight: FontWeight.w600, color: color),
          ),
          TextButton(
            onPressed: () => onChanged(valor - 10),
            child: const Text('-10 s'),
          ),
          TextButton(
            onPressed: () => onChanged(valor - 1),
            child: const Text('-1 s'),
          ),
          TextButton(
            onPressed: () => onChanged(valor + 1),
            child: const Text('+1 s'),
          ),
          TextButton(
            onPressed: () => onChanged(valor + 10),
            child: const Text('+10 s'),
          ),
        ],
      ),
      Slider(
        min: ventanaInicioSeg,
        max: ventanaFinSeg,
        divisions: (ventanaFinSeg - ventanaInicioSeg).round(),
        value: valor.clamp(ventanaInicioSeg, ventanaFinSeg),
        activeColor: color,
        onChanged: onChanged,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = widget.crisis;
    final fases = calcularFases(
      xMin: ventanaInicioSeg,
      xMax: ventanaFinSeg,
      inicioSeg: _inicioSeg,
      finSeg: _finSeg,
    );
    final tiempos = _senal?.tiemposRelativosSeg ?? const <double?>[];
    final acc = _senal?.canal('acc_mag_g') ?? CanalMinMax.vacio;
    final ppg = (_senal?.canal('ppg_ir') ?? CanalMinMax.vacio).centradoMedia();
    final eda = _senal?.canal('eda_us') ?? CanalMinMax.vacio;
    final tema = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Crisis ${widget.pacienteCodigo.isEmpty ? '' : '${widget.pacienteCodigo} · '}${fechaHoraCorta(utcALima(c.inicio))}',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Chip(label: Text('Revisión: ${textoRevision(c.revision)}')),
              Chip(label: Text('Origen: ${c.origen.valor}')),
              Chip(
                label: Text(
                  'Confianza: ${c.confianza == null ? '—' : '${c.confianza} %'}',
                ),
              ),
              Chip(
                label: Text(
                  'Duración detectada: ${duracionTexto(c.inicio, c.fin)}',
                ),
              ),
              if (_senal != null && _senal!.idEvento.isNotEmpty)
                Chip(label: Text('Evento: ${_senal!.idEvento}')),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _chipFase(
                'Pre-ictal',
                _fmtDur(fases.preIctal.duracionSeg),
                _colPre,
              ),
              _chipFase(
                'Ictal',
                fases.ictal == null
                    ? 'En curso'
                    : _fmtDur(duracionIctalReal(_inicioSeg, _finSeg!)),
                _colIct,
              ),
              _chipFase(
                'Post-ictal',
                fases.postIctal == null
                    ? '—'
                    : _fmtDur(fases.postIctal!.duracionSeg),
                _colPost,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_inicioSeg < ventanaInicioSeg ||
              _inicioSeg > ventanaFinSeg ||
              (_finSeg != null &&
                  (_finSeg! > ventanaFinSeg || _finSeg! < ventanaInicioSeg)))
            const Text(
              'Parte de la crisis queda fuera del grafico. La duracion mostrada es completa.',
            ),
          if (c.fin == null)
            const Text(
              'La crisis sigue abierta. La revision se habilitara cuando termine.',
            ),
          if (_cargando)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (_errorSenal != null || _senal == null)
              Card(
                color: const Color(0xFFFFF8E1),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _errorSenal ??
                            'La señal de esta crisis aún no está disponible',
                      ),
                      TextButton(
                        onPressed: _cargarSenal,
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
            GraficoSenal(
              titulo: 'ACC magnitud (g)',
              tiemposSeg: tiempos,
              canal: acc,
              fases: fases,
              inicioSeg: _inicioSeg,
              finSeg: _finSeg,
              color: const Color(0xFF1565C0),
            ),
            const SizedBox(height: 10),
            GraficoSenal(
              titulo: 'PPG IR centrado en media (envolvente ~1 s/cubeta; no muestra latidos)',
              tiemposSeg: tiempos,
              canal: ppg,
              fases: fases,
              inicioSeg: _inicioSeg,
              finSeg: _finSeg,
              color: const Color(0xFF2E7D32),
            ),
            const SizedBox(height: 10),
            GraficoSenal(
              titulo: 'EDA (µS)',
              tiemposSeg: tiempos,
              canal: eda,
              fases: fases,
              inicioSeg: _inicioSeg,
              finSeg: _finSeg,
              color: const Color(0xFF6A1B9A),
            ),
          ],
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Marcas y revisión',
                          style: tema.textTheme.titleMedium,
                        ),
                      ),
                      TextButton(
                        onPressed: _guardando
                            ? null
                            : () => setState(() {
                                _inicioSeg = 0;
                                _finSeg = _finOrigSeg;
                                _inicioMod = false;
                                _finMod = false;
                                _errorGuardar = null;
                              }),
                        child: const Text('Restablecer'),
                      ),
                    ],
                  ),
                  _controlMarca(
                    etiqueta: 'Inicio',
                    valor: _inicioSeg,
                    color: _colIni,
                    onChanged: _moverInicio,
                  ),
                  if (_finSeg != null)
                    _controlMarca(
                      etiqueta: 'Fin',
                      valor: _finSeg!,
                      color: _colFin,
                      onChanged: _moverFin,
                    )
                  else
                    OutlinedButton(
                      onPressed: () => _moverFin(_inicioSeg + 60),
                      child: const Text('Fijar fin corregido (+60 s)'),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _notaCtrl,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Nota clínica (opcional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_errorGuardar != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _errorGuardar!,
                        style: TextStyle(color: tema.colorScheme.error),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                        onPressed:
                            (_guardando ||
                                _cargando ||
                                _errorSenal != null ||
                                c.fin == null)
                            ? null
                            : () => _guardar(EstadoRevision.confirmada),
                        child: const Text('Confirmar'),
                      ),
                      OutlinedButton(
                        onPressed:
                            (_guardando ||
                                _cargando ||
                                _errorSenal != null ||
                                c.fin == null)
                            ? null
                            : () => _guardar(EstadoRevision.falsoPositivo),
                        child: const Text('Falso positivo'),
                      ),
                      if (_guardando)
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class GraficoSenal extends StatelessWidget {
  const GraficoSenal({
    super.key,
    required this.titulo,
    required this.tiemposSeg,
    required this.canal,
    required this.fases,
    required this.inicioSeg,
    required this.finSeg,
    required this.color,
  });

  final String titulo;
  final List<double?> tiemposSeg;
  final CanalMinMax canal;
  final FasesCrisis fases;
  final double inicioSeg;
  final double? finSeg;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFE0E0E0)),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          SizedBox(
            height: 135,
            width: double.infinity,
            child: CustomPaint(
              painter: _PintorSenal(
                tiemposSeg: tiemposSeg,
                canal: canal,
                fases: fases,
                inicioSeg: inicioSeg,
                finSeg: finSeg,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PintorSenal extends CustomPainter {
  const _PintorSenal({
    required this.tiemposSeg,
    required this.canal,
    required this.fases,
    required this.inicioSeg,
    required this.finSeg,
    required this.color,
  });

  final List<double?> tiemposSeg;
  final CanalMinMax canal;
  final FasesCrisis fases;
  final double inicioSeg;
  final double? finSeg;
  final Color color;

  void _texto(
    Canvas canvas,
    String s,
    Offset pos, {
    Color col = const Color(0xFF616161),
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontSize: 10, color: col),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  void _tramo(Canvas canvas, List<(double, double, double)> pts) {
    if (pts.isEmpty) return;
    final relleno = Paint()
      ..color = color.withAlpha(85)
      ..style = PaintingStyle.fill;
    final borde = Paint()
      ..color = color
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    if (pts.length == 1) {
      canvas.drawLine(
        Offset(pts[0].$1, pts[0].$2),
        Offset(pts[0].$1, pts[0].$3),
        borde,
      );
      return;
    }
    final path = Path()..moveTo(pts.first.$1, pts.first.$3);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].$1, pts[i].$3);
    }
    for (var i = pts.length - 1; i >= 0; i--) {
      path.lineTo(pts[i].$1, pts[i].$2);
    }
    path.close();
    canvas.drawPath(path, relleno);
    final lineaSup = Path()..moveTo(pts.first.$1, pts.first.$3);
    final lineaInf = Path()..moveTo(pts.first.$1, pts.first.$2);
    for (var i = 1; i < pts.length; i++) {
      lineaSup.lineTo(pts[i].$1, pts[i].$3);
      lineaInf.lineTo(pts[i].$1, pts[i].$2);
    }
    canvas.drawPath(lineaSup, borde);
    canvas.drawPath(lineaInf, borde);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 70 || size.height <= 40) return;
    const izq = 50.0, der = 10.0, arr = 8.0, abj = 20.0;
    final ancho = size.width - izq - der;
    final alto = size.height - arr - abj;
    const xMin = ventanaInicioSeg, xMax = ventanaFinSeg;
    double px(double s) => izq + ((s - xMin) / (xMax - xMin)) * ancho;

    final clip = Rect.fromLTWH(izq, arr, ancho, alto);
    canvas.save();
    canvas.clipRect(clip);

    canvas.drawRect(
      Rect.fromLTRB(
        px(fases.preIctal.desdeSeg),
        arr,
        px(fases.preIctal.hastaSeg),
        arr + alto,
      ),
      Paint()..color = _colPre,
    );
    if (fases.ictal != null) {
      canvas.drawRect(
        Rect.fromLTRB(
          px(fases.ictal!.desdeSeg),
          arr,
          px(fases.ictal!.hastaSeg),
          arr + alto,
        ),
        Paint()..color = _colIct,
      );
    }
    if (fases.postIctal != null) {
      canvas.drawRect(
        Rect.fromLTRB(
          px(fases.postIctal!.desdeSeg),
          arr,
          px(fases.postIctal!.hastaSeg),
          arr + alto,
        ),
        Paint()..color = _colPost,
      );
    }

    final grilla = Paint()
      ..color = const Color(0xFFE0E0E0)
      ..strokeWidth = 0.8;
    for (final y in [arr, arr + alto / 2, arr + alto]) {
      canvas.drawLine(Offset(izq, y), Offset(izq + ancho, y), grilla);
    }

    final rango = canal.rango();
    if (rango != null) {
      var yMin = rango.$1;
      var yMax = rango.$2;
      if ((yMax - yMin).abs() < 1e-9) {
        yMin -= 1;
        yMax += 1;
      } else {
        final pad = (yMax - yMin) * 0.08;
        yMin -= pad;
        yMax += pad;
      }
      double py(double v) => arr + alto - ((v - yMin) / (yMax - yMin)) * alto;
      final n = math.min(tiemposSeg.length, canal.largo);
      final pts = <(double, double, double)>[];
      for (var i = 0; i < n; i++) {
        final t = tiemposSeg[i];
        final lo = canal.min[i];
        final hi = canal.max[i];
        if (t == null || (lo == null && hi == null) || t < xMin || t > xMax) {
          _tramo(canvas, pts);
          pts.clear();
          continue;
        }
        pts.add((px(t), py(lo ?? hi!), py(hi ?? lo!)));
      }
      _tramo(canvas, pts);
      canvas.restore();
      _texto(canvas, _numCorto(yMax), const Offset(2, arr - 2));
      _texto(canvas, _numCorto(yMin), Offset(2, arr + alto - 10));
    } else {
      canvas.restore();
      _texto(
        canvas,
        'Sin datos en este canal',
        Offset(izq + 12, arr + alto / 2 - 6),
      );
    }

    if (inicioSeg.abs() > 0.001) {
      canvas.drawLine(
        Offset(px(0), arr),
        Offset(px(0), arr + alto),
        Paint()
          ..color = const Color(0xFF757575)
          ..strokeWidth = 1.0,
      );
    }
    canvas.drawLine(
      Offset(px(inicioSeg.clamp(xMin, xMax)), arr),
      Offset(px(inicioSeg.clamp(xMin, xMax)), arr + alto),
      Paint()
        ..color = _colIni
        ..strokeWidth = 2.0,
    );
    if (finSeg != null) {
      final xf = px(finSeg!.clamp(xMin, xMax));
      canvas.drawLine(
        Offset(xf, arr),
        Offset(xf, arr + alto),
        Paint()
          ..color = _colFin
          ..strokeWidth = 2.0,
      );
    }
    for (var s = -120; s <= 900; s += 120) {
      final x = px(s.toDouble());
      canvas.drawLine(Offset(x, arr + alto), Offset(x, arr + alto + 3), grilla);
      _texto(canvas, '${s ~/ 60}m', Offset(x - 8, arr + alto + 4));
    }
  }

  @override
  bool shouldRepaint(covariant _PintorSenal old) =>
      old.canal != canal ||
      old.tiemposSeg != tiemposSeg ||
      old.inicioSeg != inicioSeg ||
      old.finSeg != finSeg ||
      old.color != color;
}
