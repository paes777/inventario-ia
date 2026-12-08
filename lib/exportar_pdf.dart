import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'modelos.dart';
import 'util.dart';

/// La fuente estándar del PDF solo tiene caracteres latinos (incluye tildes y ñ).
/// Reemplazamos comillas tipográficas, guiones largos, emojis, etc.
String _t(String s) {
  final base = unaLinea(s)
      .replaceAll(RegExp('[‘’‚‛]'), "'")
      .replaceAll(RegExp('[“”„‟]'), '"')
      .replaceAll(RegExp('[–—―]'), '-')
      .replaceAll('…', '...')
      .replaceAll('•', '-');
  return String.fromCharCodes(base.runes.map((c) => c <= 0xFF ? c : 0x3F));
}

Future<File> exportarPdf(Lugar lugar, Inventario inv, List<Item> items) async {
  final doc = pw.Document(title: _t('Inventario ${lugar.nombre}'), author: _t(inv.responsable));
  final r = Resumen.de(items);

  pw.Widget texto(String s, {double size = 9, bool negrita = false, PdfColor? color}) => pw.Text(
        _t(s),
        style: pw.TextStyle(
          fontSize: size,
          fontWeight: negrita ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color,
        ),
      );

  pw.Widget celda(pw.Widget hijo, {pw.Alignment alineacion = pw.Alignment.centerLeft}) =>
      pw.Container(padding: const pw.EdgeInsets.all(4), alignment: alineacion, child: hijo);

  final filas = <pw.TableRow>[
    pw.TableRow(
      repeat: true,
      decoration: const pw.BoxDecoration(color: PdfColors.grey300),
      children: [
        celda(texto('N°', negrita: true)),
        celda(texto('Foto', negrita: true)),
        celda(texto('Objeto', negrita: true)),
        celda(texto('Cant.', negrita: true), alineacion: pw.Alignment.center),
        celda(texto('Estado', negrita: true)),
        celda(texto('Observación', negrita: true)),
      ],
    ),
  ];

  for (var n = 0; n < items.length; n++) {
    final item = items[n];
    pw.Widget foto = pw.SizedBox(width: 56, height: 20);
    final ruta = item.fotoPath;
    if (ruta != null) {
      final archivo = File(ruta);
      if (archivo.existsSync()) {
        foto = pw.Image(pw.MemoryImage(archivo.readAsBytesSync()),
            width: 56, height: 56, fit: pw.BoxFit.contain);
      }
    }
    final estado = item.estado;
    final detalle = [item.categoria, item.descripcion].where((s) => s.trim().isNotEmpty).join(' · ');
    filas.add(pw.TableRow(
      verticalAlignment: pw.TableCellVerticalAlignment.middle,
      children: [
        celda(texto('${n + 1}')),
        celda(foto, alineacion: pw.Alignment.center),
        celda(pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            texto(item.nombre, negrita: true),
            if (detalle.isNotEmpty) texto(detalle, size: 7.5, color: PdfColors.grey700),
          ],
        )),
        celda(texto('${item.cantidad}'), alineacion: pw.Alignment.center),
        celda(estado == null
            ? texto('Sin revisar', color: PdfColors.grey600)
            : texto(estado.etiqueta, negrita: true, color: PdfColor.fromInt(estado.color))),
        celda(texto(item.observacion, size: 8)),
      ],
    ));
  }

  pw.Widget dato(String etiqueta, String valor) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.RichText(
          text: pw.TextSpan(children: [
            pw.TextSpan(text: _t('$etiqueta: '), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
            pw.TextSpan(text: _t(valor), style: const pw.TextStyle(fontSize: 10)),
          ]),
        ),
      );

  pw.Widget caja(String etiqueta, int valor, PdfColor color) => pw.Container(
        width: 90,
        padding: const pw.EdgeInsets.symmetric(vertical: 6),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: color, width: 1.2),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        ),
        child: pw.Column(children: [
          texto('$valor', size: 14, negrita: true, color: color),
          texto(etiqueta, size: 8, color: color),
        ]),
      );

  pw.Widget firma(String etiqueta) => pw.Column(children: [
        pw.SizedBox(height: 40),
        pw.Container(width: 180, height: 0.8, color: PdfColors.black),
        pw.SizedBox(height: 4),
        texto(etiqueta, size: 9),
      ]);

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    footer: (ctx) => pw.Container(
      alignment: pw.Alignment.centerRight,
      margin: const pw.EdgeInsets.only(top: 8),
      child: texto('Página ${ctx.pageNumber} de ${ctx.pagesCount}', size: 8, color: PdfColors.grey600),
    ),
    build: (ctx) => [
      texto('Inventario: ${lugar.nombre}', size: 20, negrita: true),
      pw.SizedBox(height: 8),
      if (lugar.descripcion.trim().isNotEmpty) dato('Lugar', lugar.descripcion),
      dato('Fecha', fechaHoraTexto(inv.fecha)),
      if (inv.responsable.trim().isNotEmpty) dato('Responsable', inv.responsable),
      dato('Total', '${r.lineas} ítems (${r.unidades} unidades)'),
      if (inv.notas.trim().isNotEmpty) dato('Notas', inv.notas),
      pw.SizedBox(height: 10),
      pw.Row(children: [
        caja('Bueno', r.bueno, PdfColor.fromInt(Estado.bueno.color)),
        pw.SizedBox(width: 8),
        caja('Regular', r.regular, PdfColor.fromInt(Estado.regular.color)),
        pw.SizedBox(width: 8),
        caja('Malo', r.malo, PdfColor.fromInt(Estado.malo.color)),
        if (r.pendientes > 0) ...[
          pw.SizedBox(width: 8),
          caja('Sin revisar', r.pendientes, PdfColors.grey600),
        ],
      ]),
      pw.SizedBox(height: 14),
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
        columnWidths: const {
          0: pw.FixedColumnWidth(22),
          1: pw.FixedColumnWidth(64),
          2: pw.FlexColumnWidth(3),
          3: pw.FixedColumnWidth(34),
          4: pw.FixedColumnWidth(54),
          5: pw.FlexColumnWidth(2),
        },
        children: filas,
      ),
      pw.SizedBox(height: 30),
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
        children: [firma('Firma responsable'), firma('Firma recepción / revisión')],
      ),
    ],
  ));

  final dir = await getTemporaryDirectory();
  final archivo = File(p.join(dir.path, nombreArchivo(lugar, inv, 'pdf')));
  await archivo.writeAsBytes(await doc.save());
  return archivo;
}
