import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

import 'estado_paciente.dart';
import 'panel_datos.dart';
import 'sesion.dart';
import 'senal_en_vivo.dart';

String _fechaHora(DateTime? t) => t == null ? '—' : fechaHoraCorta(utcALima(t));

class PanelEnfermero extends StatefulWidget {
  const PanelEnfermero({super.key});

  @override
  State<PanelEnfermero> createState() => _PanelEnfermeroState();
}

class _PanelEnfermeroState extends State<PanelEnfermero> {
  late final PanelDatos _datos;
  RealtimeChannel? _canal;
  Timer? _temporizador;
  DatosPanel? _panel;
  String? _error;
  int _secuenciaCarga = 0;
  DateTime? _ultimaActualizacion;
  bool _cargaFallida = false;
  bool _realtimeConectado = false;
  bool _saliendo = false;

  @override
  void initState() {
    super.initState();
    _datos = PanelDatos(Supabase.instance.client, sesion.perfil!.id);
    _recargar();
    _canal = _datos.suscribir(
      _recargar,
      alEstado: (conectado) {
        if (!mounted || _saliendo) return;

        setState(() => _realtimeConectado = conectado);

        if (conectado) {
          _recargar();
        }
      },
    );
    // Refresca cada 30 s para que SIN DATOS aparezca aunque no llegue nada nuevo.
    _temporizador = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _recargar(),
    );
  }

  @override
  void dispose() {
    _saliendo = true;
    _secuenciaCarga++;
    _temporizador?.cancel();
    final canal = _canal;
    if (canal != null) Supabase.instance.client.removeChannel(canal);
    super.dispose();
  }

  Future<void> _recargar() async {
    final secuencia = ++_secuenciaCarga;

    try {
      final panel = await _datos.cargar();

      if (!mounted || secuencia != _secuenciaCarga) return;

      setState(() {
        _panel = panel;
        _ultimaActualizacion = DateTime.now().toUtc();
        _cargaFallida = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted || secuencia != _secuenciaCarga) return;

      setState(() {
        _cargaFallida = true;
        _error = 'No se pudieron actualizar los datos.';
      });
    }
  }

  Future<void> _marcarVisto(AlertaPendiente a) async {
    try {
      final marcada = await _datos.marcarVisto(a.alerta.id);
      await _recargar();
      if (!marcada && mounted) {
        setState(() => _error = 'Esa alerta ya estaba vista o no es tuya.');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'No se pudo marcar la alerta como vista.');
    }
  }

  String _detalleCrisis(String codigo, Crisis c) {
    final inicio = c.inicioCorregido ?? c.inicio;
    final fin = c.finCorregido ?? c.fin;

    final confianza = c.confianza == null
        ? ''
        : ' - confianza ${c.confianza} %';

    final antigua =
        fin == null &&
        DateTime.now().toUtc().difference(inicio) > const Duration(minutes: 10);

    final aviso = antigua
        ? ' - Registro abierto hace mas de 10 minutos: verificar cierre.'
        : '';

    return '$codigo - inicio ${_fechaHora(inicio)} (Lima) - Origen: ${c.origen.valor}$confianza$aviso';
  }

  List<Widget> _banners(DatosPanel panel) {
    final conAlerta = panel.alertasPendientes.map((a) => a.crisis.id).toSet();
    final widgets = <Widget>[];
    for (final a in panel.alertasPendientes) {
      final falsaAlarma = a.alerta.falsaAlarmaEn != null;
      final falsoPositivo = a.crisis.revision == EstadoRevision.falsoPositivo;
      final enCurso = (a.crisis.finCorregido ?? a.crisis.fin) == null;

      final titulo = falsaAlarma
          ? 'Alerta cancelada por el paciente'
          : falsoPositivo
          ? 'Crisis revisada como falso positivo'
          : enCurso
          ? 'ALERTA: crisis en curso'
          : 'Crisis terminada, alerta sin confirmar';

      widgets.add(
        _Banner(
          color: enCurso && !falsaAlarma && !falsoPositivo
              ? Colors.red.shade700
              : Colors.orange.shade800,
          titulo: titulo,
          detalle:
              '${_detalleCrisis(a.codigoPaciente, a.crisis)}${falsoPositivo ? " - Falso positivo" : ""}',
          alVisto: () => _marcarVisto(a),
        ),
      );
    }
    for (final p in panel.pacientes) {
      final c = p.crisisActiva;
      if (c != null && !conAlerta.contains(c.id)) {
        widgets.add(
          _Banner(
            color: Colors.red.shade400,
            titulo: 'Crisis en curso',
            detalle: _detalleCrisis(p.codigo, c),
          ),
        );
      }
    }
    return widgets;
  }

  Widget _chipEstado(EstadoPaciente estado) {
    final color = switch (estado) {
      EstadoPaciente.enCrisis => Colors.red.shade700,
      EstadoPaciente.normal => Colors.green.shade700,
      EstadoPaciente.sinDatos => Colors.grey.shade600,
    };
    return Chip(
      label: Text(
        _cargaFallida ? 'SIN ACTUALIZAR' : textoEstado(estado),
        style: const TextStyle(color: Colors.white),
      ),
      backgroundColor: _cargaFallida ? Colors.grey.shade600 : color,
    );
  }

  Widget _tabla(DatosPanel panel) {
    if (panel.pacientes.isEmpty) {
      return const Text('No tienes pacientes asignados.');
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: const [
          DataColumn(label: Text('Paciente')),
          DataColumn(label: Text('Estado')),
          DataColumn(label: Text('FC (lpm)')),
          DataColumn(label: Text('Batería')),
          DataColumn(label: Text('Último dato (Lima)')),
          DataColumn(label: Text('Crisis hoy')),
        ],
        rows: [
          for (final p in panel.pacientes)
            DataRow(
              cells: [
                DataCell(Text(p.codigo)),
                DataCell(_chipEstado(p.estado)),
                DataCell(Text(p.fcLpm?.toString() ?? '—')),
                DataCell(Text(p.bateria == null ? '—' : '${p.bateria} %')),
                DataCell(Text(_fechaHora(p.ultimoDato))),
                DataCell(Text('${p.crisisHoy}')),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final panel = _panel;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Panel del enfermero'),
        actions: [
          Center(child: Text(sesion.perfil?.nombre ?? '')),
          TextButton(
            onPressed: sesion.cerrarSesion,
            child: const Text('Salir'),
          ),
        ],
      ),
      body: panel == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Text(_error!),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                if (_ultimaActualizacion != null)
                  Text(
                    'Actualizado a las ${horaCorta(utcALima(_ultimaActualizacion!))} (Lima)',
                  ),
                if (_cargaFallida)
                  Text(
                    'DATOS DESACTUALIZADOS: no representan el estado actual.',
                    style: TextStyle(
                      color: Colors.red.shade700,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                const SizedBox(height: 12),
                if (!_realtimeConectado)
                  Text(
                    'Tiempo real no conectado. Actualizacion periodica cada 30 segundos.',
                    style: TextStyle(
                      color: Colors.orange.shade900,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ..._banners(panel),
                Text(
                  'Pacientes',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                _tabla(panel),
                if (panel.pacientes.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text(
                    'Señal en vivo',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in panel.pacientes)
                        OutlinedButton.icon(
                          onPressed: _cargaFallida
                              ? null
                              : () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => VistaSenalEnVivo(
                                        codigoPaciente: p.codigo,
                                      ),
                                    ),
                                  );
                                },
                          icon: const Icon(Icons.show_chart),
                          label: Text('Ver senal · ${p.codigo}'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.color,
    required this.titulo,
    required this.detalle,
    this.alVisto,
  });

  final Color color;
  final String titulo;
  final String detalle;
  final VoidCallback? alVisto;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titulo,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 4),
              Text(detalle, style: const TextStyle(color: Colors.white)),
            ],
          ),
        ),
        if (alVisto != null)
          FilledButton(
            onPressed: alVisto,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: color,
            ),
            child: const Text('Visto'),
          ),
      ],
    ),
  );
}
