import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'modelos.dart';
import 'util.dart';

/// Genera un .docx (Word) a mano: es un zip con XML adentro.
Future<File> exportarWord(Lugar lugar, Inventario inv, List<Item> items) async {
  final r = Resumen.de(items);
  final imagenes = <String, Uint8List>{}; // nombre en word/media -> bytes
  final relaciones = StringBuffer();
  final cuerpo = StringBuffer();

  // ----- Encabezado -----
  cuerpo.write(_parrafo(_run('Inventario: ${lugar.nombre}', negrita: true, tam: 36), despues: 120));
  if (lugar.descripcion.trim().isNotEmpty) cuerpo.write(_dato('Lugar', lugar.descripcion));
  cuerpo.write(_dato('Fecha', fechaHoraTexto(inv.fecha)));
  if (inv.responsable.trim().isNotEmpty) cuerpo.write(_dato('Responsable', inv.responsable));
  cuerpo.write(_dato('Total', '${r.lineas} ítems (${r.unidades} unidades)'));
  if (inv.notas.trim().isNotEmpty) cuerpo.write(_dato('Notas', inv.notas));
  cuerpo.write(_parrafo(
    _run('Bueno: ${r.bueno}   ', negrita: true, color: _hex(Estado.bueno.color)) +
        _run('Regular: ${r.regular}   ', negrita: true, color: _hex(Estado.regular.color)) +
        _run('Malo: ${r.malo}   ', negrita: true, color: _hex(Estado.malo.color)) +
        (r.pendientes > 0 ? _run('Sin revisar: ${r.pendientes}', negrita: true, color: '757575') : ''),
    antes: 120,
    despues: 200,
  ));

  // ----- Tabla -----
  // Anchos en twips (A4 con márgenes de 2 cm = 9638 twips útiles).
  const anchos = [500, 1500, 3338, 800, 1300, 2200];
  final tabla = StringBuffer()
    ..write('<w:tbl><w:tblPr><w:tblW w:w="5000" w:type="pct"/><w:tblBorders>')
    ..write(['top', 'left', 'bottom', 'right', 'insideH', 'insideV']
        .map((b) => '<w:$b w:val="single" w:sz="4" w:space="0" w:color="999999"/>')
        .join())
    ..write('</w:tblBorders><w:tblLayout w:type="fixed"/>'
        '<w:tblCellMar><w:left w:w="70" w:type="dxa"/><w:right w:w="70" w:type="dxa"/></w:tblCellMar>'
        '</w:tblPr><w:tblGrid>')
    ..write(anchos.map((a) => '<w:gridCol w:w="$a"/>').join())
    ..write('</w:tblGrid>');

  // Fila de títulos (se repite en cada página).
  tabla.write('<w:tr><w:trPr><w:tblHeader/></w:trPr>');
  const titulos = ['N°', 'Foto', 'Objeto', 'Cant.', 'Estado', 'Observación'];
  for (var c = 0; c < titulos.length; c++) {
    tabla.write(_celda(anchos[c], _parrafo(_run(titulos[c], negrita: true, tam: 18)), fondo: 'D9D9D9'));
  }
  tabla.write('</w:tr>');

  var idImagen = 0;
  for (var n = 0; n < items.length; n++) {
    final item = items[n];

    // Foto
    var foto = _parrafo('');
    final ruta = item.fotoPath;
    if (ruta != null && await File(ruta).exists()) {
      final bytes = await File(ruta).readAsBytes();
      final tam = await _tamanoImagen(bytes);
      if (tam != null) {
        idImagen++;
        final nombre = 'foto$idImagen.jpg';
        imagenes[nombre] = bytes;
        relaciones.write('<Relationship Id="rIdFoto$idImagen" '
            'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" '
            'Target="media/$nombre"/>');
        // Caja máxima de 2,3 cm x 2,3 cm.
        const maxEmu = 828000;
        final escala = maxEmu / (tam.$1 > tam.$2 ? tam.$1 : tam.$2);
        final cx = (tam.$1 * escala).round();
        final cy = (tam.$2 * escala).round();
        foto = _parrafo(_imagen('rIdFoto$idImagen', idImagen, cx, cy), centrado: true);
      }
    }

    final detalle = [item.categoria, item.descripcion].where((s) => s.trim().isNotEmpty).join(' · ');
    final objeto = _parrafo(_run(item.nombre, negrita: true, tam: 20)) +
        (detalle.isEmpty ? '' : _parrafo(_run(detalle, tam: 16, color: '666666')));

    final estado = item.estado;
    final textoEstado = estado == null
        ? _run('Sin revisar', tam: 18, color: '757575')
        : _run(estado.etiqueta, negrita: true, tam: 18, color: _hex(estado.color));

    tabla
      ..write('<w:tr><w:trPr><w:cantSplit/></w:trPr>')
      ..write(_celda(anchos[0], _parrafo(_run('${n + 1}', tam: 18))))
      ..write(_celda(anchos[1], foto))
      ..write(_celda(anchos[2], objeto))
      ..write(_celda(anchos[3], _parrafo(_run('${item.cantidad}', tam: 18), centrado: true)))
      ..write(_celda(anchos[4], _parrafo(textoEstado)))
      ..write(_celda(anchos[5], _parrafo(_run(item.observacion, tam: 18))))
      ..write('</w:tr>');
  }
  tabla.write('</w:tbl>');
  cuerpo.write(tabla);

  // ----- Firmas -----
  cuerpo.write(_parrafo('', antes: 600));
  cuerpo.write(_parrafo(
    _run('______________________________') + _tab() + _run('______________________________'),
    tabs: true,
  ));
  cuerpo.write(_parrafo(
    _run('Firma responsable', tam: 18) + _tab() + _run('Firma recepción / revisión', tam: 18),
    tabs: true,
  ));

  final documento = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document '
      'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
      'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
      '<w:body>$cuerpo'
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" '
      'w:header="567" w:footer="567" w:gutter="0"/></w:sectPr>'
      '</w:body></w:document>';

  const tipos = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Default Extension="jpg" ContentType="image/jpeg"/>'
      '<Override PartName="/word/document.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '</Types>';

  const relsRaiz = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
      'Target="word/document.xml"/></Relationships>';

  final relsDocumento = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '$relaciones</Relationships>';

  final zip = Archive();
  void agregar(String nombre, List<int> datos) => zip.addFile(ArchiveFile(nombre, datos.length, datos));
  agregar('[Content_Types].xml', utf8.encode(tipos));
  agregar('_rels/.rels', utf8.encode(relsRaiz));
  agregar('word/document.xml', utf8.encode(documento));
  agregar('word/_rels/document.xml.rels', utf8.encode(relsDocumento));
  imagenes.forEach((nombre, bytes) => agregar('word/media/$nombre', bytes));

  final datos = ZipEncoder().encode(zip);
  if (datos == null) throw Exception('No se pudo crear el archivo Word');

  final dir = await getTemporaryDirectory();
  final archivo = File(p.join(dir.path, nombreArchivo(lugar, inv, 'docx')));
  await archivo.writeAsBytes(datos);
  return archivo;
}

// ---------------------------------------------------------------------------

String _xml(String s) => unaLinea(s)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _hex(int argb) => (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

/// Texto con formato. tam en medios puntos (22 = 11 pt).
String _run(String texto, {bool negrita = false, int tam = 22, String? color}) {
  if (texto.isEmpty) return '';
  return '<w:r><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri"/>'
      '${negrita ? '<w:b/>' : ''}'
      '${color != null ? '<w:color w:val="$color"/>' : ''}'
      '<w:sz w:val="$tam"/><w:szCs w:val="$tam"/></w:rPr>'
      '<w:t xml:space="preserve">${_xml(texto)}</w:t></w:r>';
}

String _tab() => '<w:r><w:tab/></w:r>';

String _parrafo(String runs, {int antes = 0, int despues = 0, bool centrado = false, bool tabs = false}) =>
    '<w:p><w:pPr>'
    '${tabs ? '<w:tabs><w:tab w:val="left" w:pos="5200"/></w:tabs>' : ''}'
    '<w:spacing w:before="$antes" w:after="$despues"/>'
    '${centrado ? '<w:jc w:val="center"/>' : ''}'
    '</w:pPr>$runs</w:p>';

String _dato(String etiqueta, String valor) =>
    _parrafo(_run('$etiqueta: ', negrita: true) + _run(valor), despues: 40);

String _celda(int ancho, String contenido, {String? fondo}) => '<w:tc><w:tcPr>'
    '<w:tcW w:w="$ancho" w:type="dxa"/>'
    '${fondo != null ? '<w:shd w:val="clear" w:color="auto" w:fill="$fondo"/>' : ''}'
    '<w:vAlign w:val="center"/></w:tcPr>$contenido</w:tc>';

String _imagen(String relId, int id, int cx, int cy) => '<w:r><w:drawing>'
    '<wp:inline distT="0" distB="0" distL="0" distR="0">'
    '<wp:extent cx="$cx" cy="$cy"/>'
    '<wp:docPr id="$id" name="Foto $id"/>'
    '<wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect="1"/></wp:cNvGraphicFramePr>'
    '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
    '<pic:pic><pic:nvPicPr><pic:cNvPr id="$id" name="foto$id.jpg"/><pic:cNvPicPr/></pic:nvPicPr>'
    '<pic:blipFill><a:blip r:embed="$relId"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
    '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
    '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic>'
    '</a:graphicData></a:graphic></wp:inline></w:drawing></w:r>';

Future<(int, int)?> _tamanoImagen(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final cuadro = await codec.getNextFrame();
    final tam = (cuadro.image.width, cuadro.image.height);
    cuadro.image.dispose();
    codec.dispose();
    if (tam.$1 <= 0 || tam.$2 <= 0) return null;
    return tam;
  } catch (_) {
    return null;
  }
}
