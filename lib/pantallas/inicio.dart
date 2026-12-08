import 'package:flutter/material.dart';

import '../ajustes.dart';
import '../db.dart';
import '../modelos.dart';
import 'ajustes_pantalla.dart';
import 'comun.dart';
import 'lugar.dart';

class PantallaInicio extends StatefulWidget {
  const PantallaInicio({super.key});

  @override
  State<PantallaInicio> createState() => _PantallaInicioState();
}

class _PantallaInicioState extends State<PantallaInicio> {
  List<(Lugar, int)> _lugares = [];
  bool _cargando = true;
  bool _sinClave = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final lugares = await Db.i.lugares();
    final ajustes = await Ajustes.cargar();
    if (!mounted) return;
    setState(() {
      _lugares = lugares;
      _sinClave = ajustes.apiKey.isEmpty;
      _cargando = false;
    });
  }

  Future<void> _abrirAjustes() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const PantallaAjustes()));
    _cargar();
  }

  Future<void> _nuevoLugar() async {
    final lugar = await dialogoLugar(context);
    if (lugar == null) return;
    await Db.i.guardarLugar(lugar);
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => PantallaLugar(lugar: lugar)));
    _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Inventario IA'),
        actions: [
          IconButton(icon: const Icon(Icons.settings), tooltip: 'Ajustes', onPressed: _abrirAjustes),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _nuevoLugar,
        icon: const Icon(Icons.add_location_alt),
        label: const Text('Nuevo lugar'),
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_sinClave)
                  Card(
                    margin: const EdgeInsets.all(12),
                    color: tema.colorScheme.errorContainer,
                    child: ListTile(
                      leading: const Icon(Icons.key),
                      title: const Text('Falta tu clave de Gemini'),
                      subtitle: const Text('Toca aquí para configurarla. Sin ella no se pueden analizar videos.'),
                      onTap: _abrirAjustes,
                    ),
                  ),
                Expanded(
                  child: _lugares.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.inventory_2_outlined, size: 80, color: tema.colorScheme.primary),
                                const SizedBox(height: 16),
                                Text('Aún no tienes lugares', style: tema.textTheme.titleLarge),
                                const SizedBox(height: 8),
                                const Text(
                                  'Crea un lugar (una sala, oficina o bodega), graba un video recorriéndolo '
                                  'y la app hará la lista de todo lo que hay.',
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 88),
                          itemCount: _lugares.length,
                          itemBuilder: (context, i) {
                            final (lugar, n) = _lugares[i];
                            return ListTile(
                              leading: CircleAvatar(child: Text(lugar.nombre.characters.first.toUpperCase())),
                              title: Text(lugar.nombre),
                              subtitle: Text([
                                if (lugar.descripcion.isNotEmpty) lugar.descripcion,
                                n == 1 ? '1 inventario' : '$n inventarios',
                              ].join(' · ')),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => PantallaLugar(lugar: lugar)),
                                );
                                _cargar();
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}
