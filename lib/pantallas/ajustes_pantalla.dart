import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ajustes.dart';
import '../gemini.dart';

class PantallaAjustes extends StatefulWidget {
  const PantallaAjustes({super.key});

  @override
  State<PantallaAjustes> createState() => _PantallaAjustesState();
}

class _PantallaAjustesState extends State<PantallaAjustes> {
  Ajustes? _ajustes;
  final _clave = TextEditingController();
  final _responsable = TextEditingController();
  final _instrucciones = TextEditingController();
  bool _verClave = false;
  bool _probando = false;
  List<String> _modelos = [];
  String? _mensaje;
  bool _mensajeOk = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _clave.dispose();
    _responsable.dispose();
    _instrucciones.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    final a = await Ajustes.cargar();
    if (!mounted) return;
    setState(() {
      _ajustes = a;
      _clave.text = a.apiKey;
      _responsable.text = a.responsable;
      _instrucciones.text = a.instrucciones;
      _modelos = [a.modelo];
    });
  }

  Future<void> _probar() async {
    final clave = _clave.text.trim();
    if (clave.isEmpty) return;
    setState(() {
      _probando = true;
      _mensaje = null;
    });
    try {
      final modelos = await Gemini.listarModelos(clave);
      if (!mounted) return;
      final a = _ajustes!;
      if (!modelos.contains(a.modelo) && modelos.isNotEmpty) {
        a.modelo = _mejorModelo(modelos);
      }
      setState(() {
        _modelos = modelos.isEmpty ? [a.modelo] : modelos;
        _mensaje = '✔ Clave válida. ${modelos.length} modelos disponibles.';
        _mensajeOk = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _mensaje = '$e';
        _mensajeOk = false;
      });
    } finally {
      if (mounted) setState(() => _probando = false);
    }
  }

  /// Elige el modelo "flash" estable más nuevo (bueno y barato para video).
  String _mejorModelo(List<String> modelos) {
    final flash = modelos
        .where((m) =>
            m.contains('flash') &&
            !m.contains('lite') &&
            !m.contains('preview') &&
            !m.contains('exp') &&
            !m.contains('latest'))
        .toList()
      ..sort();
    if (flash.isNotEmpty) return flash.last;
    return modelos.last;
  }

  Future<void> _guardar() async {
    final a = _ajustes!;
    a.apiKey = _clave.text.trim();
    a.responsable = _responsable.text.trim();
    a.instrucciones = _instrucciones.text.trim();
    await a.guardar();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ajustes guardados')));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final a = _ajustes;
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: a == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('Clave de Gemini (API key)', style: tema.textTheme.titleMedium),
                const SizedBox(height: 4),
                const Text(
                  'Créala gratis en aistudio.google.com/apikey con tu cuenta de Google '
                  '(es distinta de la suscripción Gemini Pro). Se guarda solo en este teléfono.',
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(const ClipboardData(text: 'https://aistudio.google.com/apikey'));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Dirección copiada. Pégala en el navegador.')),
                      );
                    },
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('Copiar dirección'),
                  ),
                ),
                TextField(
                  controller: _clave,
                  obscureText: !_verClave,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: 'API key',
                    suffixIcon: IconButton(
                      icon: Icon(_verClave ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _verClave = !_verClave),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _probando ? null : _probar,
                      icon: _probando
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.wifi_tethering),
                      label: const Text('Probar clave'),
                    ),
                  ],
                ),
                if (_mensaje != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _mensaje!,
                      style: TextStyle(color: _mensajeOk ? Colors.green.shade700 : tema.colorScheme.error),
                    ),
                  ),
                const SizedBox(height: 20),
                Text('Modelo de IA', style: tema.textTheme.titleMedium),
                const SizedBox(height: 4),
                const Text('Los "flash" son rápidos y económicos. Toca "Probar clave" para ver la lista completa.'),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: _modelos.contains(a.modelo) ? a.modelo : null,
                  isExpanded: true,
                  decoration: const InputDecoration(border: OutlineInputBorder()),
                  items: [
                    for (final m in _modelos) DropdownMenuItem(value: m, child: Text(m)),
                  ],
                  onChanged: (m) {
                    if (m != null) setState(() => a.modelo = m);
                  },
                ),
                const SizedBox(height: 20),
                Text('Responsable por defecto', style: tema.textTheme.titleMedium),
                const SizedBox(height: 8),
                TextField(
                  controller: _responsable,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'Tu nombre',
                  ),
                ),
                const SizedBox(height: 20),
                Text('Instrucciones extra para la IA', style: tema.textTheme.titleMedium),
                const SizedBox(height: 4),
                const Text('Opcional. Se agregan a cada análisis.'),
                const SizedBox(height: 8),
                TextField(
                  controller: _instrucciones,
                  maxLines: 4,
                  minLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'Ej.: Incluye enchufes y ventanas. Ignora los libros. '
                        'Anota el número de serie si se ve.',
                  ),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: a.recortar,
                  onChanged: (v) => setState(() => a.recortar = v),
                  title: const Text('Recortar la foto a cada objeto'),
                  subtitle: const Text('Si las fotos salen mal encuadradas, desactívalo para guardar el cuadro completo.'),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _guardar,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Guardar'),
                  ),
                ),
              ],
            ),
    );
  }
}
