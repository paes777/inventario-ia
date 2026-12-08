import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'modelos.dart';

class GeminiError implements Exception {
  GeminiError(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}

/// Un objeto que Gemini encontró en el video.
class ObjetoDetectado {
  ObjetoDetectado({
    required this.nombre,
    required this.categoria,
    required this.cantidad,
    required this.descripcion,
    this.estadoSugerido,
    this.ms,
    this.caja,
  });

  final String nombre;
  final String categoria;
  final int cantidad;
  final String descripcion;
  final Estado? estadoSugerido;

  /// Momento del video (milisegundos) donde mejor se ve.
  final int? ms;

  /// [ymin, xmin, ymax, xmax] normalizado 0-1000.
  final List<double>? caja;
}

class Gemini {
  Gemini(this.apiKey, this.modelo);

  final String apiKey;
  final String modelo;

  static const _base = 'https://generativelanguage.googleapis.com';

  Map<String, String> get _cabeceras => {'x-goog-api-key': apiKey};

  /// Lista los modelos Gemini disponibles para esta clave.
  static Future<List<String>> listarModelos(String apiKey) async {
    final nombres = <String>[];
    String? pagina;
    do {
      final url = Uri.parse('$_base/v1beta/models').replace(queryParameters: {
        'pageSize': '200',
        if (pagina != null) 'pageToken': pagina,
      });
      final r = await http.get(url, headers: {'x-goog-api-key': apiKey});
      _revisar(r, null);
      final data = jsonDecode(r.body) as Map<String, dynamic>;
      for (final m in (data['models'] as List? ?? const [])) {
        final mapa = m as Map<String, dynamic>;
        final metodos = (mapa['supportedGenerationMethods'] as List?) ?? const [];
        final nombre = (mapa['name'] as String).replaceFirst('models/', '');
        if (metodos.contains('generateContent') &&
            nombre.startsWith('gemini') &&
            !nombre.contains('tts') &&
            !nombre.contains('image') &&
            !nombre.contains('live') &&
            !nombre.contains('embedding')) {
          nombres.add(nombre);
        }
      }
      final siguiente = data['nextPageToken'] as String?;
      pagina = (siguiente == null || siguiente.isEmpty) ? null : siguiente;
    } while (pagina != null);
    nombres.sort();
    return nombres;
  }

  /// Sube el video, lo analiza y devuelve la lista de objetos.
  Future<List<ObjetoDetectado>> analizarVideo(
    File video, {
    String instrucciones = '',
    void Function(String paso)? progreso,
  }) async {
    final mime = _mimeVideo(video.path);
    progreso?.call('Subiendo video a Gemini…');
    final archivo = await _subir(video, mime);
    final nombreArchivo = archivo.$1;
    final uri = archivo.$2;
    try {
      progreso?.call('Gemini está procesando el video…');
      await _esperarActivo(nombreArchivo);

      progreso?.call('Reconociendo objetos (puede tardar 1 a 2 minutos)…');
      final cuerpo = {
        'contents': [
          {
            'role': 'user',
            'parts': [
              {
                'file_data': {'mime_type': mime, 'file_uri': uri}
              },
              {'text': _prompt(instrucciones)},
            ],
          }
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
          'responseSchema': _esquema,
        },
      };
      final r = await http.post(
        Uri.parse('$_base/v1beta/models/$modelo:generateContent'),
        headers: {..._cabeceras, 'Content-Type': 'application/json'},
        body: jsonEncode(cuerpo),
      );
      _revisar(r, modelo);
      return _leerRespuesta(r.body);
    } finally {
      // El archivo se borra solo a las 48 h, pero lo limpiamos ya.
      try {
        await http.delete(Uri.parse('$_base/v1beta/$nombreArchivo'), headers: _cabeceras);
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------------------

  Future<(String, String)> _subir(File video, String mime) async {
    final largo = await video.length();
    final inicio = await http.post(
      Uri.parse('$_base/upload/v1beta/files'),
      headers: {
        ..._cabeceras,
        'X-Goog-Upload-Protocol': 'resumable',
        'X-Goog-Upload-Command': 'start',
        'X-Goog-Upload-Header-Content-Length': '$largo',
        'X-Goog-Upload-Header-Content-Type': mime,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'file': {'display_name': 'inventario'}
      }),
    );
    _revisar(inicio, null);
    final urlSubida = inicio.headers['x-goog-upload-url'];
    if (urlSubida == null) {
      throw GeminiError('Gemini no entregó una dirección para subir el video.');
    }

    final pedido = http.StreamedRequest('POST', Uri.parse(urlSubida));
    pedido.headers.addAll({
      'X-Goog-Upload-Offset': '0',
      'X-Goog-Upload-Command': 'upload, finalize',
    });
    pedido.contentLength = largo;
    video.openRead().listen(
          pedido.sink.add,
          onDone: pedido.sink.close,
          onError: pedido.sink.addError,
          cancelOnError: true,
        );
    final respuesta = await http.Response.fromStream(await pedido.send());
    _revisar(respuesta, null);

    final datos = jsonDecode(respuesta.body) as Map<String, dynamic>;
    final file = datos['file'] as Map<String, dynamic>;
    return (file['name'] as String, file['uri'] as String);
  }

  Future<void> _esperarActivo(String nombreArchivo) async {
    final limite = DateTime.now().add(const Duration(minutes: 6));
    while (true) {
      final r = await http.get(Uri.parse('$_base/v1beta/$nombreArchivo'), headers: _cabeceras);
      _revisar(r, null);
      final estado = (jsonDecode(r.body) as Map<String, dynamic>)['state'] as String?;
      if (estado == 'ACTIVE') return;
      if (estado == 'FAILED') {
        throw GeminiError('Gemini no pudo procesar el video. Prueba con otro formato o un video más corto.');
      }
      if (DateTime.now().isAfter(limite)) {
        throw GeminiError('Gemini tardó demasiado en procesar el video. Intenta de nuevo.');
      }
      await Future<void>.delayed(const Duration(seconds: 3));
    }
  }

  List<ObjetoDetectado> _leerRespuesta(String cuerpo) {
    final datos = jsonDecode(cuerpo) as Map<String, dynamic>;
    final candidatos = (datos['candidates'] as List?) ?? const [];
    if (candidatos.isEmpty) {
      final bloqueo = (datos['promptFeedback'] as Map?)?['blockReason'];
      throw GeminiError(bloqueo != null
          ? 'Gemini rechazó el video ($bloqueo).'
          : 'Gemini no devolvió resultados. Intenta de nuevo.');
    }
    final partes =
        (((candidatos.first as Map)['content'] as Map?)?['parts'] as List?) ?? const [];
    final texto = StringBuffer();
    for (final parte in partes) {
      final mapa = parte as Map;
      if (mapa['thought'] == true) continue;
      final t = mapa['text'];
      if (t is String) texto.write(t);
    }
    var json = texto.toString().trim();
    if (json.startsWith('```')) {
      json = json.replaceFirst(RegExp(r'^```(json)?'), '').replaceFirst(RegExp(r'```$'), '').trim();
    }
    if (json.isEmpty) throw GeminiError('Gemini devolvió una respuesta vacía. Intenta de nuevo.');

    final Map<String, dynamic> resultado;
    try {
      resultado = jsonDecode(json) as Map<String, dynamic>;
    } catch (_) {
      throw GeminiError('No pude leer la respuesta de Gemini. Intenta de nuevo.');
    }

    final lista = <ObjetoDetectado>[];
    for (final o in (resultado['objetos'] as List?) ?? const []) {
      final m = o as Map<String, dynamic>;
      final nombre = (m['nombre'] as String? ?? '').trim();
      if (nombre.isEmpty) continue;
      final cantidad = (m['cantidad'] as num?)?.round() ?? 1;
      lista.add(ObjetoDetectado(
        nombre: nombre,
        categoria: (m['categoria'] as String? ?? '').trim(),
        cantidad: cantidad < 1 ? 1 : cantidad,
        descripcion: (m['descripcion'] as String? ?? '').trim(),
        estadoSugerido: estadoDesdeTexto(m['estado_sugerido'] as String?),
        ms: _aMilisegundos(m['momento']),
        caja: _leerCaja(m['caja']),
      ));
    }
    return lista;
  }

  static int? _aMilisegundos(Object? valor) {
    if (valor == null) return null;
    if (valor is num) return (valor * 1000).round();
    final partes = valor.toString().trim().split(':');
    try {
      double segundos = 0;
      for (final parte in partes) {
        segundos = segundos * 60 + double.parse(parte.trim());
      }
      return (segundos * 1000).round();
    } catch (_) {
      return null;
    }
  }

  static List<double>? _leerCaja(Object? valor) {
    if (valor is! List || valor.length != 4) return null;
    final numeros = <double>[];
    for (final v in valor) {
      if (v is! num) return null;
      numeros.add(v.toDouble().clamp(0, 1000).toDouble());
    }
    if (numeros[2] <= numeros[0] || numeros[3] <= numeros[1]) return null;
    return numeros;
  }

  static String _mimeVideo(String ruta) {
    final r = ruta.toLowerCase();
    if (r.endsWith('.3gp')) return 'video/3gpp';
    if (r.endsWith('.webm')) return 'video/webm';
    if (r.endsWith('.mov')) return 'video/quicktime';
    if (r.endsWith('.mkv')) return 'video/x-matroska';
    return 'video/mp4';
  }

  static void _revisar(http.Response r, String? modelo) {
    if (r.statusCode >= 200 && r.statusCode < 300) return;
    String detalle = '';
    try {
      detalle = ((jsonDecode(r.body) as Map)['error'] as Map)['message'] as String? ?? '';
    } catch (_) {}
    final bajo = detalle.toLowerCase();
    if (r.statusCode == 400 && (bajo.contains('api key') || bajo.contains('api_key'))) {
      throw GeminiError('La clave de Gemini no es válida. Revísala en Ajustes.');
    }
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw GeminiError('La clave de Gemini fue rechazada. Revísala en Ajustes.\n\n$detalle');
    }
    if (r.statusCode == 404 && modelo != null) {
      throw GeminiError('El modelo "$modelo" no está disponible. Elige otro en Ajustes.');
    }
    if (r.statusCode == 429) {
      throw GeminiError('Se alcanzó el límite de uso de Gemini. Espera un momento y vuelve a intentar.');
    }
    throw GeminiError('Error de Gemini (${r.statusCode}). $detalle'.trim());
  }

  static String _prompt(String extra) {
    final adicional = extra.trim().isEmpty
        ? ''
        : '\n\nInstrucciones adicionales del usuario (tienen prioridad):\n${extra.trim()}';
    return '''
Eres un asistente experto en inventarios. Este video es un recorrido por un lugar (habitación, oficina, sala de clases, bodega u otro espacio) grabado para hacer su inventario.

Tu tarea: listar TODOS los objetos inventariables que aparecen en el video: muebles, equipos electrónicos, electrodomésticos, herramientas, iluminación, decoración, equipamiento de seguridad (extintores, señalética, botiquines), cortinas, alfombras, etc.

Reglas:
1. La cámara puede pasar varias veces por el mismo objeto. Cada objeto físico se cuenta UNA sola vez. No dupliques.
2. Agrupa los objetos idénticos en una sola línea con su cantidad (ej.: "Silla de oficina negra con ruedas", cantidad 6). Si se parecen pero se distinguen (otro color, modelo o tamaño), usa líneas separadas.
3. Cuenta con cuidado. Si no estás seguro de la cantidad, da tu mejor estimación y menciónalo en la descripción.
4. Nombres en español, específicos: tipo + material o color + marca o modelo si se puede leer.
5. No incluyas partes fijas del edificio (paredes, piso, techo, puertas, ventanas, enchufes, interruptores), personas ni mascotas.
6. categoria: una de Mobiliario, Electrónica, Electrodomésticos, Iluminación, Decoración, Herramientas, Seguridad, Oficina y papelería, Textiles, Otros.
7. estado_sugerido: bueno, regular o malo según lo que se ve (daños, desgaste, roturas). Usa no_determinado si no se aprecia.
8. momento: instante del video en formato MM:SS donde el objeto se ve más claro y completo.
9. caja: rectángulo del objeto en el fotograma de ese momento, como [ymin, xmin, ymax, xmax] con valores de 0 a 1000. Si es un grupo, encuadra el ejemplar más visible.
10. descripcion: detalle breve y útil (máximo 15 palabras), como marca visible o daños.$adicional''';
  }

  static const Map<String, Object> _esquema = {
    'type': 'OBJECT',
    'properties': {
      'objetos': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'nombre': {'type': 'STRING'},
            'categoria': {'type': 'STRING'},
            'cantidad': {'type': 'INTEGER'},
            'descripcion': {'type': 'STRING'},
            'estado_sugerido': {
              'type': 'STRING',
              'enum': ['bueno', 'regular', 'malo', 'no_determinado'],
            },
            'momento': {'type': 'STRING'},
            'caja': {
              'type': 'ARRAY',
              'items': {'type': 'NUMBER'},
            },
          },
          'required': ['nombre', 'categoria', 'cantidad', 'momento'],
        },
      },
    },
    'required': ['objetos'],
  };
}
