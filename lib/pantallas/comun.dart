import 'package:flutter/material.dart';

import '../modelos.dart';

Future<bool> confirmar(BuildContext context, String titulo, String mensaje,
    {String accion = 'Borrar'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: Text(mensaje),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(accion)),
      ],
    ),
  );
  return r ?? false;
}

Future<void> avisar(BuildContext context, String titulo, String mensaje) => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: SingleChildScrollView(child: Text(mensaje)),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendido'))],
      ),
    );

/// Crear o editar un lugar. Devuelve null si se cancela.
Future<Lugar?> dialogoLugar(BuildContext context, {Lugar? lugar}) async {
  final nombre = TextEditingController(text: lugar?.nombre ?? '');
  final descripcion = TextEditingController(text: lugar?.descripcion ?? '');
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(lugar == null ? 'Nuevo lugar' : 'Editar lugar'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: nombre,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Nombre',
              hintText: 'Ej.: Sala 12, Bodega, Living casa',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: descripcion,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Dirección o detalle (opcional)',
              hintText: 'Ej.: Edificio B, 2.º piso',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            if (nombre.text.trim().isNotEmpty) Navigator.pop(ctx, true);
          },
          child: const Text('Guardar'),
        ),
      ],
    ),
  );
  if (ok != true) return null;
  final resultado = lugar ?? Lugar(nombre: '');
  resultado.nombre = nombre.text.trim();
  resultado.descripcion = descripcion.text.trim();
  return resultado;
}

/// Agregar o editar un objeto. Devuelve 'guardar', 'borrar' o null.
Future<String?> dialogoItem(BuildContext context, Item item, {bool nuevo = false}) async {
  final nombre = TextEditingController(text: item.nombre);
  final categoria = TextEditingController(text: item.categoria);
  final cantidad = TextEditingController(text: '${item.cantidad}');
  final observacion = TextEditingController(text: item.observacion);
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(nuevo ? 'Agregar objeto' : 'Editar objeto'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nombre,
              autofocus: nuevo,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nombre del objeto'),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: categoria,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Categoría'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: cantidad,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Cantidad'),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: observacion,
              maxLines: 3,
              minLines: 1,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Observación',
                hintText: 'Ej.: pata suelta, falta control remoto',
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (!nuevo)
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'borrar'),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Borrar'),
          ),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            if (nombre.text.trim().isNotEmpty) Navigator.pop(ctx, 'guardar');
          },
          child: const Text('Guardar'),
        ),
      ],
    ),
  );
  if (r == 'guardar') {
    item.nombre = nombre.text.trim();
    item.categoria = categoria.text.trim();
    item.cantidad = int.tryParse(cantidad.text.trim()) ?? item.cantidad;
    if (item.cantidad < 1) item.cantidad = 1;
    item.observacion = observacion.text.trim();
  }
  return r;
}
