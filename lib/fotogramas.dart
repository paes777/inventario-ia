import 'package:flutter/services.dart';

/// Extrae fotos del video usando código nativo de Android (MainActivity.kt).
class Fotogramas {
  static const _canal = MethodChannel('inventario/fotogramas');

  /// Cada pedido: {'ms': int, 'salida': String, 'caja': List<double>?}.
  /// Devuelve, para cada pedido, si la foto se guardó.
  static Future<List<bool>> extraer(String video, List<Map<String, Object?>> pedidos) async {
    final r = await _canal.invokeListMethod<bool>('extraer', {
      'video': video,
      'pedidos': pedidos,
    });
    return r ?? const [];
  }
}
