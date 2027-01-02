import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wearable_core/wearable_core.dart';

import 'estado_paciente.dart';
import 'patrones.dart';
import 'registro_datos.dart';
import 'sesion.dart';
import 'senal_en_vivo.dart';
import 'vista_crisis.dart';

class RegistroEpileptologo extends StatefulWidget {
  const RegistroEpileptologo({super.key});

  @override
  State<RegistroEpileptologo> createState() => _RegistroEpileptologoState();
}

class _RegistroEpileptologoState extends State<RegistroEpileptologo> {
  late final RegistroDatos _datos;
  List<Paciente> _pacientes = const [];
  String? _pacienteId;
  List<Crisis> _crisis = const [];
  Set<String> _falsasAlarmas = const {};
  bool _cargando = true;
  String? _error;
  int _generacionCarga = 0;

  @override
  void initState() {
    super.initState();
    _datos = RegistroDatos(Supabase.instance.client);
    _cargarPacientes();
  }

  Future<void> _cargarPacientes() async {
    final generacion = ++_generacionCarga;

    setState(() {
      _cargando = true;
      _error = null;
      _pacientes = const [];
      _pacienteId = null;
      _crisis = const [];
      _falsasAlarmas = const {};
    });

    try {
      final pacientes = await _datos.pacientes();

      if (!mounted || generacion != _generacionCarga) return;

      setState(() {
        _pacientes = pacientes;
        _pacienteId = pacientes.isEmpty ? null : pacientes.first.id;
      });

      await _cargarCrisis();
    } catch (_) {
      if (!mounted || generacion != _generacionCarga) return;

      setState(() {
        _cargando = false;
        _error = 'No se pudieron cargar los pacientes.';
      });
    }
  }

  Future<void> _cargarCrisis() async {
    final id = _pacienteId;
    final generacion = ++_generacionCarga;

    setState(() {
      _crisis = const [];
      _falsasAlarmas = const {};
      _error = null;
      _cargando = id != null;
    });

    if (id == null) return;

    bool vigente() =>
        mounted &&
        respuestaRegistroVigente(generacion, _generacionCarga, id, _pacienteId);

    try {
      final crisis = await _datos.crisis(id);

      if (!vigente()) return;

      if (crisis.any((c) => c.pacienteId != id)) {
        throw StateError('Respuesta de un paciente diferente.');
      }

      final falsasAlarmas = await _datos.falsasAlarmas(crisis);

      if (!vigente()) return;

      setState(() {
        _crisis = crisis;
        _falsasAlarmas = falsasAlarmas;
        _cargando = false;
        _error = null;
      });
    } catch (_) {
      if (!vigente()) return;

      setState(() {
        _crisis = const [];
        _falsasAlarmas = const {};
        _cargando = false;
        _error = 'No se pudieron cargar las crisis y alertas.';
      });
    }
  }

  Future<void> _abrirCrisis(Crisis c) async {
    if (_cargando || _error != null || c.id == null) return;

    if (c.pacienteId != _pacienteId) return;

    String? codigo;

    for (final p in _pacientes) {
      if (p.id == c.pacienteId) {
        codigo = p.codigo;
        break;
      }
    }

    final codigoPaciente = codigo;

    if (codigoPaciente == null || codigoPaciente.isEmpty) return;

    final act = await Navigator.of(context).push<Crisis>(
      MaterialPageRoute(
        builder: (_) => VistaCrisis(crisis: c, pacienteCodigo: codigoPaciente),
      ),
    );

    if (act != null && mounted && _pacienteId == c.pacienteId) {
      await _cargarCrisis();
    }
  }

  Widget _tablaCrisis() {
    if (_crisis.isEmpty) {
      return const Text('Este paciente no tiene crisis registradas.');
    }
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
            DataRow(
              onSelectChanged: (_) => _abrirCrisis(c),
              cells: [
                DataCell(Text(fechaHoraCompleta(utcALima(inicioEfectivo(c))))),
                DataCell(
                  Text(duracionTexto(inicioEfectivo(c), finEfectivo(c))),
                ),
                DataCell(Text(c.confianza == null ? '—' : '${c.confianza} %')),
                DataCell(Text(c.origen.valor)),
                DataCell(
                  Text(
                    textoRevisionRegistro(
                      c,
                      falsaAlarmaPaciente: _falsasAlarmas.contains(c.id),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final titulo = Theme.of(context).textTheme.titleLarge;
    final paraPatrones = _crisis
        .where(cuentaParaPatrones)
        .map(inicioEfectivo)
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Registro y patrones'),
        actions: [
          Center(child: Text(sesion.perfil?.nombre ?? '')),
          TextButton(
            onPressed: sesion.cerrarSesion,
            child: const Text('Salir'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) ...[
            Text(
              _error!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontWeight: FontWeight.bold,
              ),
            ),
            TextButton(
              onPressed: _pacienteId == null ? _cargarPacientes : _cargarCrisis,
              child: const Text('Reintentar'),
            ),
          ],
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
                    if (v == null || v == _pacienteId) return;

                    setState(() {
                      _pacienteId = v;
                      _crisis = const [];
                      _falsasAlarmas = const {};
                      _error = null;
                      _cargando = true;
                    });

                    _cargarCrisis();
                  },
                ),
              ],
            ),
          if (!_cargando && _error == null && _pacienteId != null)
            for (final p in _pacientes.where((p) => p.id == _pacienteId))
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) =>
                          VistaSenalEnVivo(codigoPaciente: p.codigo),
                    ),
                  ),
                  icon: const Icon(Icons.show_chart),
                  label: Text('Ver senal · ${p.codigo}'),
                ),
              ),
          if (_cargando)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            const SizedBox.shrink()
          else if (_pacientes.isEmpty)
            const Text('No tienes pacientes asignados.')
          else if (_crisis.isEmpty)
            const Text('Este paciente no tiene crisis registradas.')
          else ...[
            const SizedBox(height: 16),
            Text('Registro de crisis (las 50 más recientes)', style: titulo),
            const SizedBox(height: 8),
            const Text('Toca una fila para abrir y revisar la crisis.'),
            _tablaCrisis(),
            const SizedBox(height: 24),
            Text(
              'Cuándo ocurren: día de la semana y hora (Lima)',
              style: titulo,
            ),
            const SizedBox(height: 4),
            const Text('Solo crisis reales; se excluyen los falsos positivos.'),
            const SizedBox(height: 8),
            _MapaCalor(mapaCalor(paraPatrones)),
            const SizedBox(height: 24),
            Text('Crisis por mes (últimos 12 meses)', style: titulo),
            const SizedBox(height: 8),
            _BarrasPorMes(
              crisisPorMes(paraPatrones, ahora: DateTime.now().toUtc()),
            ),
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
                  child: Center(
                    child: Text('$h', style: const TextStyle(fontSize: 10)),
                  ),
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
                          : Color.lerp(
                              Colors.red.shade100,
                              Colors.red.shade900,
                              mapa[d][h] / maximo,
                            ),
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
                  Container(
                    height: 4 + 100 * m.cantidad / maximo,
                    color: Colors.indigo,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    m.etiqueta.substring(2),
                    style: const TextStyle(fontSize: 10),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
