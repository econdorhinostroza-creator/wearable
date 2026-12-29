import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

import 'estado_paciente.dart';
import 'patrones.dart';
import 'registro_datos.dart';
import 'sesion.dart';
import 'vista_crisis.dart';

class RegistroEpileptologo extends StatefulWidget {
  const RegistroEpileptologo({super.key});

  @override
  State<RegistroEpileptologo> createState() => _RegistroEpileptologoState();
}

class _RegistroEpileptologoState extends State<RegistroEpileptologo> {
  late final RegistroDatos _datos;
  List<PacienteOpcion> _pacientes = const [];
  String? _pacienteId;
  List<Crisis> _crisis = const [];
  bool _cargando = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _datos = RegistroDatos(Supabase.instance.client);
    _cargarPacientes();
  }

  Future<void> _cargarPacientes() async {
    try {
      final pacientes = await _datos.pacientes();
      if (!mounted) return;
      setState(() {
        _pacientes = pacientes;
        _pacienteId = pacientes.isEmpty ? null : pacientes.first.id;
      });
      await _cargarCrisis();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudieron cargar los pacientes.';
      });
    }
  }

  Future<void> _cargarCrisis() async {
    final id = _pacienteId;
    if (id == null) {
      setState(() => _cargando = false);
      return;
    }
    setState(() => _cargando = true);
    try {
      final crisis = await _datos.crisis(id);
      if (!mounted) return;
      setState(() {
        _crisis = crisis;
        _cargando = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudieron cargar las crisis.';
      });
    }
  }

  Future<void> _abrirCrisis(Crisis c) async {
    var codigo = '';
    for (final p in _pacientes) {
      if (p.id == _pacienteId) {
        codigo = p.codigo;
        break;
      }
    }
    final act = await Navigator.of(context).push<Crisis>(
      MaterialPageRoute(builder: (_) => VistaCrisis(crisis: c, pacienteCodigo: codigo)),
    );
    if (act != null && mounted) await _cargarCrisis();
  }

  Widget _tablaCrisis() {
    if (_crisis.isEmpty) return const Text('Este paciente todavía no tiene crisis registradas.');
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        columns: const [
          DataColumn(label: Text('Inicio (Lima)')),
          DataColumn(label: Text('Duración')),
          DataColumn(label: Text('Confianza')),
          DataColumn(label: Text('Origen')),
          DataColumn(label: Text('Revisión')),
        ],
        rows: [
          for (final c in _crisis.take(50))
            DataRow(onSelectChanged: (_) => _abrirCrisis(c), cells: [
              DataCell(Text(fechaHoraCorta(utcALima(inicioEfectivo(c))))),
              DataCell(Text(duracionTexto(c.inicio, c.fin))),
              DataCell(Text(c.confianza == null ? '—' : '${c.confianza} %')),
              DataCell(Text(c.origen.valor)),
              DataCell(Text(textoRevision(c.revision))),
            ]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final titulo = Theme.of(context).textTheme.titleLarge;
    final paraPatrones = _crisis.where(cuentaParaPatrones).map(inicioEfectivo).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registro y patrones'),
        actions: [
          Center(child: Text(sesion.perfil?.nombre ?? '')),
          TextButton(onPressed: sesion.cerrarSesion, child: const Text('Salir')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (_pacientes.isNotEmpty)
            Row(
              children: [
                const Text('Paciente: '),
                const SizedBox(width: 8),
                DropdownButton<String>(
                  value: _pacienteId,
                  items: [
                    for (final p in _pacientes)
                      DropdownMenuItem(value: p.id, child: Text(p.codigo)),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _pacienteId = v);
                    _cargarCrisis();
                  },
                ),
              ],
            ),
          if (_cargando)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            const SizedBox(height: 16),
            Text('Registro de crisis (las 50 más recientes)', style: titulo),
            const SizedBox(height: 8),
            const Text('Toca una fila para abrir la vista en 3 fases y revisarla.'),
            const SizedBox(height: 4),
            _tablaCrisis(),
            const SizedBox(height: 24),
            Text('Cuándo ocurren: día de la semana y hora (Lima)', style: titulo),
            const SizedBox(height: 4),
            const Text('No cuenta lo marcado como falso positivo.'),
            const SizedBox(height: 8),
            _MapaCalor(mapaCalor(paraPatrones)),
            const SizedBox(height: 24),
            Text('Crisis por mes (últimos 12 meses)', style: titulo),
            const SizedBox(height: 8),
            _BarrasPorMes(crisisPorMes(paraPatrones, ahora: DateTime.now().toUtc())),
          ],
        ],
      ),
    );
  }
}

class _MapaCalor extends StatelessWidget {
  const _MapaCalor(this.mapa);

  final List<List<int>> mapa;

  static const _dias = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

  @override
  Widget build(BuildContext context) {
    var maximo = 0;
    for (final fila in mapa) {
      for (final n in fila) {
        if (n > maximo) maximo = n;
      }
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(width: 40),
              for (var h = 0; h < 24; h++)
                SizedBox(
                  width: 24,
                  child: Center(child: Text('$h', style: const TextStyle(fontSize: 10))),
                ),
            ],
          ),
          for (var d = 0; d < 7; d++)
            Row(
              children: [
                SizedBox(width: 40, child: Text(_dias[d])),
                for (var h = 0; h < 24; h++)
                  Tooltip(
                    message: '${_dias[d]} $h:00 · ${mapa[d][h]} crisis',
                    child: Container(
                      width: 22,
                      height: 22,
                      margin: const EdgeInsets.all(1),
                      color: mapa[d][h] == 0
                          ? Colors.grey.shade200
                          : Color.lerp(Colors.red.shade100, Colors.red.shade900, mapa[d][h] / maximo),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _BarrasPorMes extends StatelessWidget {
  const _BarrasPorMes(this.meses);

  final List<MesConteo> meses;

  @override
  Widget build(BuildContext context) {
    var maximo = 1;
    for (final m in meses) {
      if (m.cantidad > maximo) maximo = m.cantidad;
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final m in meses)
            Container(
              width: 52,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text('${m.cantidad}'),
                  const SizedBox(height: 2),
                  Container(height: 4 + 100 * m.cantidad / maximo, color: Colors.indigo),
                  const SizedBox(height: 4),
                  Text(m.etiqueta.substring(2), style: const TextStyle(fontSize: 10)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
