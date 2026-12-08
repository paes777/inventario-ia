import 'package:flutter/material.dart';

import '../ajustes.dart';
import '../db.dart';
import '../modelos.dart';
import '../util.dart';
import 'comun.dart';
import 'inventario.dart';

class PantallaLugar extends StatefulWidget {
  const PantallaLugar({super.key, required this.lugar});
  final Lugar lugar;

  @override
  State<PantallaLugar> createState() => _PantallaLugarState();
}

class _PantallaLugarState extends State<PantallaLugar> {
  List<ResumenInventario> _inventarios = [];
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final lista = await Db.i.inventarios(widget.lugar.id!);
    if (!mounted) return;
    setState(() {
      _inventarios = lista;
      _cargando = false;
    });
  }

  Future<void> _abrir(Inventario inv) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PantallaInventario(lugar: widget.lugar, inventario: inv)),
    );
    _cargar();
  }

  Future<void> _nuevoInventario() async {
    final ajustes = await Ajustes.cargar();
    if (!mounted) return;
    final anterior = _inventarios.isEmpty ? null : _inventarios.first;
    final responsable = TextEditingController(text: ajustes.responsable);
    var copiar = anterior != null && anterior.total > 0;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Nuevo inventario'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: responsable,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Responsable'),
              ),
              if (anterior != null && anterior.total > 0) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: copiar,
                  onChanged: (v) => setLocal(() => copiar = v ?? false),
                  title: const Text('Partir de la lista anterior'),
                  subtitle: Text(
                    'Copia los ${anterior.total} objetos del ${fechaTexto(anterior.inventario.fecha)} '
                    'para solo revisar su estado, sin grabar de nuevo.',
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Crear')),
          ],
        ),
      ),
    );
    if (ok != true) return;

    final inv = Inventario(lugarId: widget.lugar.id!, responsable: responsable.text.trim());
    await Db.i.guardarInventario(inv);
    if (copiar && anterior != null) {
      await Db.i.copiarItems(anterior.inventario.id!, inv.id!);
    }
    if (inv.responsable.isNotEmpty && inv.responsable != ajustes.responsable) {
      ajustes.responsable = inv.responsable;
      await ajustes.guardar();
    }
    await _abrir(inv);
  }

  Future<void> _menu(String opcion) async {
    if (opcion == 'editar') {
      final editado = await dialogoLugar(context, lugar: widget.lugar);
      if (editado == null) return;
      await Db.i.guardarLugar(editado);
      setState(() {});
    } else if (opcion == 'borrar') {
      final ok = await confirmar(
        context,
        'Borrar lugar',
        'Se borrará "${widget.lugar.nombre}" con todos sus inventarios y fotos. No se puede deshacer.',
      );
      if (!ok) return;
      await Db.i.borrarLugar(widget.lugar);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.lugar.nombre),
        actions: [
          PopupMenuButton<String>(
            onSelected: _menu,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'editar', child: Text('Editar lugar')),
              PopupMenuItem(value: 'borrar', child: Text('Borrar lugar')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _nuevoInventario,
        icon: const Icon(Icons.playlist_add_check),
        label: const Text('Nuevo inventario'),
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : _inventarios.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'Este lugar aún no tiene inventarios.\nToca "Nuevo inventario" para empezar.',
                      textAlign: TextAlign.center,
                      style: tema.textTheme.titleMedium,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: _inventarios.length,
                  itemBuilder: (context, i) {
                    final r = _inventarios[i];
                    final inv = r.inventario;
                    final estado = inv.finalizado
                        ? 'Finalizado'
                        : r.total == 0
                            ? 'Sin objetos aún'
                            : r.pendientes == 0
                                ? 'Todo revisado'
                                : '${r.pendientes} por revisar';
                    return ListTile(
                      leading: Icon(
                        inv.finalizado ? Icons.verified : Icons.pending_actions,
                        color: inv.finalizado ? Colors.green : tema.colorScheme.primary,
                      ),
                      title: Text(fechaHoraTexto(inv.fecha)),
                      subtitle: Text([
                        if (inv.responsable.isNotEmpty) inv.responsable,
                        '${r.total} objetos',
                        estado,
                      ].join(' · ')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _abrir(inv),
                    );
                  },
                ),
    );
  }
}
