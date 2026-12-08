import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'modelos.dart';

String dosDigitos(int n) => n.toString().padLeft(2, '0');

String fechaTexto(DateTime f) =>
    '${dosDigitos(f.day)}/${dosDigitos(f.month)}/${f.year}';

String fechaHoraTexto(DateTime f) =>
    '${fechaTexto(f)} ${dosDigitos(f.hour)}:${dosDigitos(f.minute)}';

/// Carpeta donde se guardan las fotos de un inventario.
Future<Directory> carpetaInventario(int inventarioId) async {
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(base.path, 'inventarios', '$inventarioId'));
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

Future<void> borrarCarpetaInventario(int inventarioId) async {
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(base.path, 'inventarios', '$inventarioId'));
  if (await dir.exists()) await dir.delete(recursive: true);
}

/// Nombre de archivo seguro para exportar.
String nombreArchivo(Lugar lugar, Inventario inv, String extension) {
  final f = inv.fecha;
  final limpio = lugar.nombre
      .replaceAll(RegExp(r'[^A-Za-z0-9áéíóúÁÉÍÓÚñÑüÜ _-]'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
  final nombre = limpio.isEmpty ? 'Lugar' : limpio;
  return 'Inventario $nombre ${f.year}-${dosDigitos(f.month)}-${dosDigitos(f.day)}.$extension';
}

/// Normaliza texto: sin saltos de línea ni caracteres de control.
String unaLinea(String s) =>
    s.replaceAll(RegExp(r'[\r\n\t]+'), ' ').replaceAll(RegExp(r'[\x00-\x1F]'), '').trim();
