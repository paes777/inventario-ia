import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'modelos.dart';
import 'util.dart';

class ResumenInventario {
  ResumenInventario(this.inventario, this.total, this.pendientes);
  final Inventario inventario;
  final int total;
  final int pendientes;
}

class Db {
  Db._();
  static final Db i = Db._();

  Database? _db;

  Future<Database> get _base async => _db ??= await _abrir();

  Future<Database> _abrir() async {
    final ruta = p.join(await getDatabasesPath(), 'inventario_ia.db');
    return openDatabase(
      ruta,
      version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE lugares(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            nombre TEXT NOT NULL,
            descripcion TEXT NOT NULL DEFAULT '',
            creado INTEGER NOT NULL
          )''');
        await db.execute('''
          CREATE TABLE inventarios(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            lugar_id INTEGER NOT NULL REFERENCES lugares(id) ON DELETE CASCADE,
            fecha INTEGER NOT NULL,
            responsable TEXT NOT NULL DEFAULT '',
            notas TEXT NOT NULL DEFAULT '',
            finalizado INTEGER NOT NULL DEFAULT 0
          )''');
        await db.execute('''
          CREATE TABLE items(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            inventario_id INTEGER NOT NULL REFERENCES inventarios(id) ON DELETE CASCADE,
            nombre TEXT NOT NULL,
            categoria TEXT NOT NULL DEFAULT '',
            cantidad INTEGER NOT NULL DEFAULT 1,
            descripcion TEXT NOT NULL DEFAULT '',
            estado TEXT,
            sugerencia_ia TEXT,
            observacion TEXT NOT NULL DEFAULT '',
            foto TEXT,
            orden INTEGER NOT NULL DEFAULT 0
          )''');
      },
    );
  }

  // ---------- Lugares ----------

  Future<List<(Lugar, int)>> lugares() async {
    final db = await _base;
    final filas = await db.rawQuery('''
      SELECT l.*, (SELECT COUNT(*) FROM inventarios i WHERE i.lugar_id = l.id) AS n
      FROM lugares l ORDER BY l.nombre COLLATE NOCASE''');
    return [for (final f in filas) (Lugar.desdeMapa(f), (f['n'] as int?) ?? 0)];
  }

  Future<void> guardarLugar(Lugar lugar) async {
    final db = await _base;
    if (lugar.id == null) {
      lugar.id = await db.insert('lugares', lugar.aMapa());
    } else {
      await db.update('lugares', lugar.aMapa(), where: 'id = ?', whereArgs: [lugar.id]);
    }
  }

  Future<void> borrarLugar(Lugar lugar) async {
    final db = await _base;
    final invs = await db.query('inventarios',
        columns: ['id'], where: 'lugar_id = ?', whereArgs: [lugar.id]);
    for (final f in invs) {
      await borrarCarpetaInventario(f['id'] as int);
    }
    await db.delete('lugares', where: 'id = ?', whereArgs: [lugar.id]);
  }

  // ---------- Inventarios ----------

  Future<List<ResumenInventario>> inventarios(int lugarId) async {
    final db = await _base;
    final filas = await db.rawQuery('''
      SELECT i.*,
        (SELECT COUNT(*) FROM items t WHERE t.inventario_id = i.id) AS total,
        (SELECT COUNT(*) FROM items t WHERE t.inventario_id = i.id AND t.estado IS NULL) AS pendientes
      FROM inventarios i WHERE i.lugar_id = ? ORDER BY i.fecha DESC''', [lugarId]);
    return [
      for (final f in filas)
        ResumenInventario(
          Inventario.desdeMapa(f),
          (f['total'] as int?) ?? 0,
          (f['pendientes'] as int?) ?? 0,
        )
    ];
  }

  Future<void> guardarInventario(Inventario inv) async {
    final db = await _base;
    if (inv.id == null) {
      inv.id = await db.insert('inventarios', inv.aMapa());
    } else {
      await db.update('inventarios', inv.aMapa(), where: 'id = ?', whereArgs: [inv.id]);
    }
  }

  Future<void> borrarInventario(Inventario inv) async {
    final db = await _base;
    await borrarCarpetaInventario(inv.id!);
    await db.delete('inventarios', where: 'id = ?', whereArgs: [inv.id]);
  }

  // ---------- Ítems ----------

  Future<List<Item>> items(int inventarioId) async {
    final db = await _base;
    final filas = await db.query('items',
        where: 'inventario_id = ?', whereArgs: [inventarioId], orderBy: 'orden, id');
    return filas.map(Item.desdeMapa).toList();
  }

  Future<void> guardarItem(Item item) async {
    final db = await _base;
    if (item.id == null) {
      item.id = await db.insert('items', item.aMapa());
    } else {
      await db.update('items', item.aMapa(), where: 'id = ?', whereArgs: [item.id]);
    }
  }

  Future<void> guardarItems(List<Item> items) async {
    final db = await _base;
    await db.transaction((txn) async {
      for (final item in items) {
        if (item.id == null) {
          item.id = await txn.insert('items', item.aMapa());
        } else {
          await txn.update('items', item.aMapa(), where: 'id = ?', whereArgs: [item.id]);
        }
      }
    });
  }

  Future<void> borrarItem(Item item) async {
    final db = await _base;
    await db.delete('items', where: 'id = ?', whereArgs: [item.id]);
    final foto = item.fotoPath;
    if (foto != null) {
      final f = File(foto);
      if (await f.exists()) await f.delete();
    }
  }

  /// Copia la lista de objetos de un inventario anterior (con sus fotos),
  /// dejando todos los estados pendientes.
  Future<void> copiarItems(int desdeInventarioId, int haciaInventarioId) async {
    final origen = await items(desdeInventarioId);
    final carpeta = await carpetaInventario(haciaInventarioId);
    final nuevos = <Item>[];
    for (final o in origen) {
      String? foto;
      if (o.fotoPath != null && await File(o.fotoPath!).exists()) {
        foto = p.join(carpeta.path, 'copia_${o.id}${p.extension(o.fotoPath!)}');
        await File(o.fotoPath!).copy(foto);
      }
      nuevos.add(Item(
        inventarioId: haciaInventarioId,
        nombre: o.nombre,
        categoria: o.categoria,
        cantidad: o.cantidad,
        descripcion: o.descripcion,
        fotoPath: foto,
        orden: o.orden,
      ));
    }
    await guardarItems(nuevos);
  }
}
