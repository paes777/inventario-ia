import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../ajustes.dart';
import '../db.dart';
import '../exportar_pdf.dart';
import '../exportar_word.dart';
import '../fotogramas.dart';
import '../gemini.dart';
import '../modelos.dart';
import '../util.dart';
import 'ajustes_pantalla.dart';
import 'comun.dart';

class PantallaInventario extends StatefulWidget {
  const PantallaInventario({super.key, required this.lugar, required this.inventario});
  final Lugar lugar;
  final Inventario inventario;

  @override
  State<PantallaInventario> createState() => _PantallaInventarioState();
}

class _PantallaInventarioState extends State<PantallaInventario> {
  late final Inventario _inv = widget.inventario;
  List<Item> _items = [];
  bool _cargando = true;
  bool _soloPendientes = false;

  /// Texto del trabajo en curso (subiendo, analizando…). null = libre.
  String? _trabajo;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final items = await Db.i.items(_inv.id!);
    if (!mounted) return;
    setState(() {
      _items = items;
      _cargando = false;
    });
  }

  void _paso(String texto) {
    if (mounted) setState(() => _trabajo = texto);
  }

  // ---------------------------------------------------------------------------
  // Video + IA
  // ---------------------------------------------------------------------------

  Future<void> _analizarVideo(ImageSource fuente) async {
    final ajustes = await Ajustes.cargar();
    if (!mounted) return;
    if (ajustes.apiKey.isEmpty) {
      final ir = await confirmar(
        context,
        'Falta la clave de Gemini',
        'Para reconocer objetos necesitas configurar tu clave de Gemini en Ajustes.',
        accion: 'Ir a Ajustes',
      );
      if (ir && mounted) {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const PantallaAjustes()));
      }
      return;
    }

    final XFile? elegido;
    try {
      elegido = await ImagePicker().pickVideo(
        source: fuente,
        maxDuration: const Duration(minutes: 5),
      );
    } catch (e) {
      if (mounted) await avisar(context, 'No se pudo abrir la cámara', '$e');
      return;
    }
    if (elegido == null) return;

    final carpeta = await carpetaInventario(_inv.id!);
    final marca = DateTime.now().millisecondsSinceEpoch;
    final extension = p.extension(elegido.path).isEmpty ? '.mp4' : p.extension(elegido.path);
    final video = File(p.join(carpeta.path, 'video_$marca$extension'));

    try {
      _paso('Preparando video…');
      await File(elegido.path).copy(video.path);

      final objetos = await Gemini(ajustes.apiKey, ajustes.modelo).analizarVideo(
        video,
        instrucciones: ajustes.instrucciones,
        progreso: _paso,
      );

      if (objetos.isEmpty) {
        _paso('');
        if (mounted) {
          await avisar(context, 'Sin resultados',
              'Gemini no encontró objetos en el video. Prueba grabando más lento y con buena luz.');
        }
        return;
      }

      _paso('Guardando una foto de cada objeto…');
      var orden = _items.isEmpty ? 0 : _items.map((i) => i.orden).reduce((a, b) => a > b ? a : b) + 1;
      final nuevos = <Item>[];
      final pedidos = <Map<String, Object?>>[];
      final indicePedido = <int>[]; // pedido -> índice en nuevos
      for (var n = 0; n < objetos.length; n++) {
        final o = objetos[n];
        String? foto;
        if (o.ms != null) {
          foto = p.join(carpeta.path, 'foto_${marca}_$n.jpg');
          pedidos.add({
            'ms': o.ms,
            'salida': foto,
            'caja': ajustes.recortar ? o.caja : null,
          });
          indicePedido.add(n);
        }
        nuevos.add(Item(
          inventarioId: _inv.id!,
          nombre: o.nombre,
          categoria: o.categoria,
          cantidad: o.cantidad,
          descripcion: o.descripcion,
          sugerenciaIa: o.estadoSugerido,
          fotoPath: foto,
          orden: orden++,
        ));
      }

      if (pedidos.isNotEmpty) {
        try {
          final resultados = await Fotogramas.extraer(video.path, pedidos);
          for (var k = 0; k < indicePedido.length; k++) {
            final salio = k < resultados.length && resultados[k];
            if (!salio) nuevos[indicePedido[k]].fotoPath = null;
          }
        } catch (_) {
          for (final item in nuevos) {
            item.fotoPath = null;
          }
        }
      }

      await Db.i.guardarItems(nuevos);
      await _cargar();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Se agregaron ${nuevos.length} objetos. Revisa la lista y marca su estado.'),
        ));
      }
    } on GeminiError catch (e) {
      if (mounted) await avisar(context, 'No se pudo analizar el video', e.mensaje);
    } catch (e) {
      final texto = '$e';
      final sinRed = e is SocketException ||
          texto.contains('SocketException') ||
          texto.contains('Failed host lookup') ||
          texto.contains('Connection');
      if (mounted) {
        await avisar(
          context,
          sinRed ? 'Sin conexión' : 'Ocurrió un error',
          sinRed ? 'No hay internet o se cortó la conexión. Revisa tu señal e intenta de nuevo.' : texto,
        );
      }
    } finally {
      // Las fotos ya quedaron guardadas: el video ocupa mucho espacio.
      try {
        if (await video.exists()) await video.delete();
      } catch (_) {}
      if (mounted) setState(() => _trabajo = null);
    }
  }

  // ---------------------------------------------------------------------------
  // Edición
  // ---------------------------------------------------------------------------

  Future<void> _cambiarEstado(Item item, Estado estado) async {
    setState(() => item.estado = item.estado == estado ? null : estado);
    await Db.i.guardarItem(item);
  }

  Future<void> _editar(Item item) async {
    final r = await dialogoItem(context, item);
    if (r == 'guardar') {
      await Db.i.guardarItem(item);
      setState(() {});
    } else if (r == 'borrar') {
      await Db.i.borrarItem(item);
      setState(() => _items.remove(item));
    }
  }

  Future<void> _agregarAMano() async {
    final orden = _items.isEmpty ? 0 : _items.map((i) => i.orden).reduce((a, b) => a > b ? a : b) + 1;
    final item = Item(inventarioId: _inv.id!, nombre: '', orden: orden);
    final r = await dialogoItem(context, item, nuevo: true);
    if (r != 'guardar') return;
    await Db.i.guardarItem(item);
    setState(() => _items.add(item));
  }

  void _verFoto(Item item) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InteractiveViewer(child: Image.file(File(item.fotoPath!))),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(item.nombre, style: Theme.of(ctx).textTheme.titleMedium),
            ),
          ],
        ),
      ),
    );
  }

  void _menuAgregar() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.videocam),
              title: const Text('Grabar otro video'),
              subtitle: const Text('Para una zona que faltó. Los objetos se suman a la lista.'),
              onTap: () {
                Navigator.pop(ctx);
                _analizarVideo(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.video_library),
              title: const Text('Elegir video de la galería'),
              onTap: () {
                Navigator.pop(ctx);
                _analizarVideo(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_note),
              title: const Text('Agregar objeto a mano'),
              onTap: () {
                Navigator.pop(ctx);
                _agregarAMano();
              },
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Menú y exportación
  // ---------------------------------------------------------------------------

  Future<void> _editarDatos() async {
    final responsable = TextEditingController(text: _inv.responsable);
    final notas = TextEditingController(text: _inv.notas);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Datos del inventario'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: responsable,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Responsable'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: notas,
              maxLines: 4,
              minLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Notas generales'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (ok != true) return;
    _inv.responsable = responsable.text.trim();
    _inv.notas = notas.text.trim();
    await Db.i.guardarInventario(_inv);
    setState(() {});
  }

  Future<void> _menu(String opcion) async {
    if (opcion == 'datos') {
      await _editarDatos();
    } else if (opcion == 'todo_bueno') {
      final pendientes = _items.where((i) => i.estado == null).toList();
      if (pendientes.isEmpty) return;
      final ok = await confirmar(
        context,
        'Marcar pendientes como Bueno',
        'Se marcarán ${pendientes.length} objetos sin revisar como "Bueno".',
        accion: 'Marcar',
      );
      if (!ok) return;
      for (final i in pendientes) {
        i.estado = Estado.bueno;
      }
      await Db.i.guardarItems(pendientes);
      setState(() {});
    } else if (opcion == 'pdf' || opcion == 'word') {
      await _exportar(opcion);
    } else if (opcion == 'finalizar') {
      final r = Resumen.de(_items);
      if (r.pendientes > 0) {
        final ok = await confirmar(
          context,
          'Hay objetos sin revisar',
          'Quedan ${r.pendientes} objetos sin estado. ¿Finalizar igual?',
          accion: 'Finalizar',
        );
        if (!ok) return;
      }
      _inv.finalizado = true;
      await Db.i.guardarInventario(_inv);
      setState(() {});
    } else if (opcion == 'reabrir') {
      _inv.finalizado = false;
      await Db.i.guardarInventario(_inv);
      setState(() {});
    } else if (opcion == 'borrar') {
      final ok = await confirmar(
        context,
        'Borrar inventario',
        'Se borrará este inventario con todos sus objetos y fotos. No se puede deshacer.',
      );
      if (!ok) return;
      await Db.i.borrarInventario(_inv);
      if (mounted) Navigator.pop(context);
    }
  }

  Future<void> _elegirFormato() async {
    final formato = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.picture_as_pdf, color: Colors.red),
              title: const Text('Exportar a PDF'),
              onTap: () => Navigator.pop(ctx, 'pdf'),
            ),
            ListTile(
              leading: const Icon(Icons.description, color: Colors.blue),
              title: const Text('Exportar a Word'),
              onTap: () => Navigator.pop(ctx, 'word'),
            ),
          ],
        ),
      ),
    );
    if (formato != null) await _exportar(formato);
  }

  Future<void> _exportar(String formato) async {
    if (_items.isEmpty) return;
    final r = Resumen.de(_items);
    if (r.pendientes > 0) {
      final ok = await confirmar(
        context,
        'Hay objetos sin revisar',
        'Quedan ${r.pendientes} objetos sin estado. Aparecerán como "Sin revisar". ¿Exportar igual?',
        accion: 'Exportar',
      );
      if (!ok) return;
    }
    _paso('Generando documento…');
    try {
      final archivo = formato == 'pdf'
          ? await exportarPdf(widget.lugar, _inv, _items)
          : await exportarWord(widget.lugar, _inv, _items);
      if (mounted) setState(() => _trabajo = null);
      await Share.shareXFiles(
        [
          XFile(
            archivo.path,
            mimeType: formato == 'pdf'
                ? 'application/pdf'
                : 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          )
        ],
        subject: 'Inventario ${widget.lugar.nombre} ${fechaTexto(_inv.fecha)}',
      );
    } catch (e) {
      if (mounted) await avisar(context, 'No se pudo exportar', '$e');
    } finally {
      if (mounted) setState(() => _trabajo = null);
    }
  }

  // ---------------------------------------------------------------------------
  // Interfaz
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final ocupado = _trabajo != null;
    return PopScope(
      canPop: !ocupado,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.lugar.nombre),
          actions: [
            if (_items.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.ios_share),
                tooltip: 'Exportar',
                onPressed: ocupado ? null : _elegirFormato,
              ),
            PopupMenuButton<String>(
              enabled: !ocupado,
              onSelected: _menu,
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'datos', child: Text('Responsable y notas')),
                if (!_inv.finalizado && _items.isNotEmpty)
                  const PopupMenuItem(value: 'todo_bueno', child: Text('Marcar pendientes como Bueno')),
                if (_items.isNotEmpty) const PopupMenuItem(value: 'pdf', child: Text('Exportar a PDF')),
                if (_items.isNotEmpty) const PopupMenuItem(value: 'word', child: Text('Exportar a Word')),
                if (!_inv.finalizado && _items.isNotEmpty)
                  const PopupMenuItem(value: 'finalizar', child: Text('Finalizar inventario')),
                if (_inv.finalizado) const PopupMenuItem(value: 'reabrir', child: Text('Reabrir para editar')),
                const PopupMenuItem(value: 'borrar', child: Text('Borrar inventario')),
              ],
            ),
          ],
        ),
        floatingActionButton: (_items.isEmpty || ocupado || _inv.finalizado)
            ? null
            : FloatingActionButton(
                onPressed: _menuAgregar,
                tooltip: 'Agregar',
                child: const Icon(Icons.add),
              ),
        body: _cargando
            ? const Center(child: CircularProgressIndicator())
            : ocupado
                ? _vistaTrabajando()
                : _items.isEmpty
                    ? _vistaVacia()
                    : _vistaLista(),
      ),
    );
  }

  Widget _vistaTrabajando() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 24),
            Text(_trabajo ?? '', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text('No cierres la app mientras tanto.', textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _vistaVacia() {
    final tema = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          children: [
            Icon(Icons.videocam_outlined, size: 80, color: tema.colorScheme.primary),
            const SizedBox(height: 12),
            Text('Graba el lugar', style: tema.textTheme.headlineSmall),
            const SizedBox(height: 12),
            const Text(
              'Consejos para que la IA reconozca todo:\n'
              '• Recorre el lugar despacio, girando de a poco.\n'
              '• Buena luz: enciende las luces y abre cortinas.\n'
              '• Acércate a los objetos pequeños o con marca.\n'
              '• Abre cajones o muebles si quieres inventariar su contenido.\n'
              '• Entre 30 segundos y 3 minutos es ideal.',
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => _analizarVideo(ImageSource.camera),
                icon: const Icon(Icons.fiber_manual_record),
                label: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Grabar video', style: TextStyle(fontSize: 18)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _analizarVideo(ImageSource.gallery),
                icon: const Icon(Icons.video_library),
                label: const Text('Elegir video de la galería'),
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _agregarAMano,
              icon: const Icon(Icons.edit_note),
              label: const Text('Agregar objetos a mano'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _vistaLista() {
    final tema = Theme.of(context);
    final r = Resumen.de(_items);
    final visibles = _soloPendientes ? _items.where((i) => i.estado == null).toList() : _items;
    return Column(
      children: [
        Card(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    fechaHoraTexto(_inv.fecha),
                    if (_inv.responsable.isNotEmpty) _inv.responsable,
                    if (_inv.finalizado) 'FINALIZADO',
                  ].join(' · '),
                  style: tema.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: r.lineas == 0 ? 0 : r.revisados / r.lineas,
                          minHeight: 8,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('${r.revisados}/${r.lineas} revisados', style: tema.textTheme.labelLarge),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _Contador(Estado.bueno, r.bueno),
                    _Contador(Estado.regular, r.regular),
                    _Contador(Estado.malo, r.malo),
                    FilterChip(
                      label: Text('Solo pendientes (${r.pendientes})'),
                      selected: _soloPendientes,
                      onSelected: (v) => setState(() => _soloPendientes = v),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: visibles.isEmpty
              ? const Center(child: Text('¡Todo revisado! 🎉'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: visibles.length,
                  itemBuilder: (context, i) {
                    final item = visibles[i];
                    return _TarjetaItem(
                      item: item,
                      bloqueado: _inv.finalizado,
                      onEstado: (e) => _cambiarEstado(item, e),
                      onEditar: () => _editar(item),
                      onFoto: item.fotoPath == null ? null : () => _verFoto(item),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _Contador extends StatelessWidget {
  const _Contador(this.estado, this.valor);
  final Estado estado;
  final int valor;

  @override
  Widget build(BuildContext context) {
    final color = Color(estado.color);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 12, color: color),
        const SizedBox(width: 4),
        Text('${estado.etiqueta}: $valor'),
      ],
    );
  }
}

class _TarjetaItem extends StatelessWidget {
  const _TarjetaItem({
    required this.item,
    required this.bloqueado,
    required this.onEstado,
    required this.onEditar,
    required this.onFoto,
  });

  final Item item;
  final bool bloqueado;
  final void Function(Estado) onEstado;
  final VoidCallback onEditar;
  final VoidCallback? onFoto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final detalle = [
      'x${item.cantidad}',
      if (item.categoria.isNotEmpty) item.categoria,
      if (item.descripcion.isNotEmpty) item.descripcion,
    ].join(' · ');
    final sugerencia = item.sugerenciaIa;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: InkWell(
        onTap: bloqueado ? null : onEditar,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: onFoto,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 64,
                        height: 64,
                        child: item.fotoPath == null
                            ? Container(
                                color: tema.colorScheme.surfaceContainerHighest,
                                child: const Icon(Icons.image_not_supported_outlined),
                              )
                            : Image.file(
                                File(item.fotoPath!),
                                fit: BoxFit.cover,
                                cacheWidth: 200,
                                errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.nombre, style: tema.textTheme.titleMedium),
                        const SizedBox(height: 2),
                        Text(detalle, style: tema.textTheme.bodySmall),
                        if (sugerencia != null && item.estado == null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'La IA sugiere: ${sugerencia.etiqueta}',
                              style: tema.textTheme.bodySmall?.copyWith(
                                fontStyle: FontStyle.italic,
                                color: Color(sugerencia.color),
                              ),
                            ),
                          ),
                        if (item.observacion.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text('📝 ${item.observacion}', style: tema.textTheme.bodySmall),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final e in Estado.values) ...[
                    Expanded(
                      child: _BotonEstado(
                        estado: e,
                        seleccionado: item.estado == e,
                        onTap: bloqueado ? null : () => onEstado(e),
                      ),
                    ),
                    if (e != Estado.values.last) const SizedBox(width: 8),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BotonEstado extends StatelessWidget {
  const _BotonEstado({required this.estado, required this.seleccionado, required this.onTap});
  final Estado estado;
  final bool seleccionado;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = Color(estado.color);
    return Material(
      color: seleccionado ? color : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: color, width: 1.5),
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (seleccionado) const Icon(Icons.check, size: 16, color: Colors.white),
              if (seleccionado) const SizedBox(width: 4),
              Text(
                estado.etiqueta,
                style: TextStyle(
                  color: seleccionado ? Colors.white : color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
