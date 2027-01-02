import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:wearable_core/wearable_core.dart';

import 'paciente_datos.dart';

const maximoFilasReporte = 1000;

/// Generación local: no sube datos ni el archivo a ningún servidor.
Future<Uint8List> generarReportePaciente(
  DatosPaciente datos,
  PeriodoPaciente periodo, {
  required bool incluirSimuladas,
  required DateTime generadoEn,
}) async {
  final filas = datos.filtrar(periodo, simuladas: incluirSimuladas);
  if (filas.length > maximoFilasReporte) {
    throw StateError('Reduzca el periodo del reporte.');
  }
  final resumen = ResumenPaciente(filas);
  final pdf = pw.Document();
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      maxPages: 100,
      header: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'Wearable FBTCS',
            style: pw.TextStyle(fontSize: 11, color: PdfColors.blueGrey700),
          ),
          pw.Divider(color: PdfColors.blueGrey200),
        ],
      ),
      footer: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Información privada del paciente',
            style: const pw.TextStyle(fontSize: 8),
          ),
          pw.Text(
            'Página ${context.pageNumber} de ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8),
          ),
        ],
      ),
      build: (_) => [
        pw.Text(
          'Reporte de eventos registrados',
          style: pw.TextStyle(fontSize: 21, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 10),
        pw.Text('Paciente: ${datos.paciente.codigo}'),
        pw.Text('Periodo: ${periodo.etiqueta} (Lima)'),
        pw.Text('Generado: ${fechaHoraPaciente(generadoEn)} (Lima)'),
        pw.SizedBox(height: 12),
        pw.Text('Reales confirmados: ${resumen.confirmadas}'),
        pw.Text('Reales sin revisar: ${resumen.sinRevisar}'),
        pw.Text('Reales falsos positivos: ${resumen.falsosPositivos}'),
        pw.Text(
          incluirSimuladas
              ? 'Simulaciones: ${resumen.simuladas} (no son eventos clínicos)'
              : 'Simulaciones excluidas',
        ),
        pw.SizedBox(height: 10),
        pw.Text(
          'Las fechas y duraciones usan marcas corregidas cuando existen. '
          'La confianza corresponde al algoritmo, no a un diagnóstico. '
          'Este reporte no sustituye una evaluación clínica.',
          style: const pw.TextStyle(fontSize: 9),
        ),
        pw.SizedBox(height: 12),
        if (filas.isEmpty)
          pw.Text('No hay registros en el periodo seleccionado.')
        else
          pw.TableHelper.fromTextArray(
            headers: [
              'Inicio (Lima)',
              'Duración',
              'Origen',
              'Confianza',
              'Revisión',
            ],
            data: filas
                .map(
                  (c) => [
                    fechaHoraPaciente(c.inicioCorregido ?? c.inicio),
                    duracionPaciente(c),
                    c.origen == Origen.simulada ? 'Simulada' : 'Real',
                    c.confianza == null ? '-' : '${c.confianza} %',
                    datos.revision(c),
                  ],
                )
                .toList(),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColors.blueGrey800,
            ),
            headerStyle: pw.TextStyle(
              color: PdfColors.white,
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellPadding: const pw.EdgeInsets.all(5),
            oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
          ),
      ],
    ),
  );
  return pdf.save();
}
