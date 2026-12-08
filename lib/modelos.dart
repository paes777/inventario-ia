enum Estado { bueno, regular, malo }

extension EstadoInfo on Estado {
  String get etiqueta => switch (this) {
        Estado.bueno => 'Bueno',
        Estado.regular => 'Regular',
        Estado.malo => 'Malo',
      };

  /// Color ARGB del estado.
  int get color => switch (this) {
        Estado.bueno => 0xFF2E7D32,
        Estado.regular => 0xFFEF8F00,
        Estado.malo => 0xFFC62828,
      };
}

Estado? estadoDesdeTexto(String? valor) {
  for (final e in Estado.values) {
    if (e.name == valor) return e;
  }
  return null;
}

class Lugar {
  Lugar({this.id, required this.nombre, this.descripcion = '', DateTime? creado})
      : creado = creado ?? DateTime.now();

  int? id;
  String nombre;
  String descripcion;
  final DateTime creado;

  Map<String, Object?> aMapa() => {
        'id': id,
        'nombre': nombre,
        'descripcion': descripcion,
        'creado': creado.millisecondsSinceEpoch,
      };

  factory Lugar.desdeMapa(Map<String, Object?> m) => Lugar(
        id: m['id'] as int?,
        nombre: m['nombre'] as String,
        descripcion: (m['descripcion'] as String?) ?? '',
        creado: DateTime.fromMillisecondsSinceEpoch(m['creado'] as int),
      );
}

class Inventario {
  Inventario({
    this.id,
    required this.lugarId,
    DateTime? fecha,
    this.responsable = '',
    this.notas = '',
    this.finalizado = false,
  }) : fecha = fecha ?? DateTime.now();

  int? id;
  final int lugarId;
  DateTime fecha;
  String responsable;
  String notas;
  bool finalizado;

  Map<String, Object?> aMapa() => {
        'id': id,
        'lugar_id': lugarId,
        'fecha': fecha.millisecondsSinceEpoch,
        'responsable': responsable,
        'notas': notas,
        'finalizado': finalizado ? 1 : 0,
      };

  factory Inventario.desdeMapa(Map<String, Object?> m) => Inventario(
        id: m['id'] as int?,
        lugarId: m['lugar_id'] as int,
        fecha: DateTime.fromMillisecondsSinceEpoch(m['fecha'] as int),
        responsable: (m['responsable'] as String?) ?? '',
        notas: (m['notas'] as String?) ?? '',
        finalizado: (m['finalizado'] as int? ?? 0) == 1,
      );
}

class Item {
  Item({
    this.id,
    required this.inventarioId,
    required this.nombre,
    this.categoria = '',
    this.cantidad = 1,
    this.descripcion = '',
    this.estado,
    this.sugerenciaIa,
    this.observacion = '',
    this.fotoPath,
    this.orden = 0,
  });

  int? id;
  int inventarioId;
  String nombre;
  String categoria;
  int cantidad;
  String descripcion;
  Estado? estado;

  /// Estado que sugirió la IA al ver el video (solo como ayuda).
  Estado? sugerenciaIa;
  String observacion;
  String? fotoPath;
  int orden;

  Map<String, Object?> aMapa() => {
        'id': id,
        'inventario_id': inventarioId,
        'nombre': nombre,
        'categoria': categoria,
        'cantidad': cantidad,
        'descripcion': descripcion,
        'estado': estado?.name,
        'sugerencia_ia': sugerenciaIa?.name,
        'observacion': observacion,
        'foto': fotoPath,
        'orden': orden,
      };

  factory Item.desdeMapa(Map<String, Object?> m) => Item(
        id: m['id'] as int?,
        inventarioId: m['inventario_id'] as int,
        nombre: m['nombre'] as String,
        categoria: (m['categoria'] as String?) ?? '',
        cantidad: (m['cantidad'] as int?) ?? 1,
        descripcion: (m['descripcion'] as String?) ?? '',
        estado: estadoDesdeTexto(m['estado'] as String?),
        sugerenciaIa: estadoDesdeTexto(m['sugerencia_ia'] as String?),
        observacion: (m['observacion'] as String?) ?? '',
        fotoPath: m['foto'] as String?,
        orden: (m['orden'] as int?) ?? 0,
      );
}

/// Conteo rápido de un inventario.
class Resumen {
  Resumen(this.lineas, this.unidades, this.bueno, this.regular, this.malo);

  final int lineas;
  final int unidades;
  final int bueno;
  final int regular;
  final int malo;

  int get revisados => bueno + regular + malo;
  int get pendientes => lineas - revisados;

  factory Resumen.de(List<Item> items) {
    var b = 0, r = 0, m = 0, u = 0;
    for (final i in items) {
      u += i.cantidad;
      switch (i.estado) {
        case Estado.bueno:
          b++;
        case Estado.regular:
          r++;
        case Estado.malo:
          m++;
        case null:
          break;
      }
    }
    return Resumen(items.length, u, b, r, m);
  }
}
