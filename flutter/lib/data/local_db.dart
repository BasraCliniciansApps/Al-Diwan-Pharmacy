// The only local store: docs(kind, id, su_ms, json) and meta(key, value),
// plus (v2) the outbox of unsent sales, the invoice cache and per-phone values.
// Upgrades must migrate; the database is never dropped.
import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../core/js.dart';

typedef DocRow = ({String id, int su, Json data});

class LocalDb {
  LocalDb._(this._db);
  final Database _db;

  static Future<LocalDb> open(DatabaseFactory factory, String path) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onUpgrade: (db, from, to) async {
          if (from < 2) await _v2(db);
          if (from < 3) await _v3(db);
        },
        onCreate: (db, v) async {
          await db.execute('CREATE TABLE docs(kind TEXT NOT NULL, id TEXT NOT NULL, su_ms INTEGER NOT NULL, json TEXT NOT NULL, PRIMARY KEY(kind, id))');
          await db.execute('CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
          await _v2(db);
          await _v3(db);
        },
      ),
    );
    return LocalDb._(db);
  }

  static Future<void> _v2(Database db) async {
    await db.execute('CREATE TABLE IF NOT EXISTS outbox(seq INTEGER PRIMARY KEY AUTOINCREMENT, uid TEXT NOT NULL, inv TEXT NOT NULL, kind TEXT NOT NULL, state TEXT NOT NULL, error TEXT, created_ms INTEGER NOT NULL, json TEXT NOT NULL)');
    await db.execute('CREATE TABLE IF NOT EXISTS invoices(id TEXT PRIMARY KEY, su_ms INTEGER NOT NULL, json TEXT NOT NULL)');
    await db.execute('CREATE TABLE IF NOT EXISTS device(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
  }

  /// v3: a sale looks its number up instead of decoding every invoice, and the
  /// list re-reads only the rows that changed, whoever changed them.
  static Future<void> _v3(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(invoices)');
    if (!columns.any((c) => c['name'] == 'no')) await db.execute('ALTER TABLE invoices ADD COLUMN no TEXT');
    final batch = db.batch();
    for (final r in await db.query('invoices', columns: ['id', 'json'])) {
      try {
        batch.update('invoices', {'no': str((jsonDecode(r['json'] as String) as Map)['no'])}, where: 'id = ?', whereArgs: [r['id']]);
      } catch (_) {}
    }
    await batch.commit(noResult: true);
    await db.execute('CREATE INDEX IF NOT EXISTS invoices_no ON invoices(no)');
    await db.execute('CREATE TABLE IF NOT EXISTS inv_dirty(id TEXT PRIMARY KEY)');
    for (final (name, event, row) in const [('inv_ins', 'INSERT', 'new'), ('inv_upd', 'UPDATE', 'new'), ('inv_del', 'DELETE', 'old')]) {
      await db.execute('CREATE TRIGGER IF NOT EXISTS $name AFTER $event ON invoices BEGIN INSERT OR IGNORE INTO inv_dirty VALUES($row.id); END');
    }
  }

  /// One row of the invoice cache.
  static Map<String, Object?> invoiceRow(String id, int su, Json data) => {'id': id, 'su_ms': su, 'no': str(data['no']), 'json': jsonEncode(data)};

  /// For the outbox and the invoice cache, which keep their own tables.
  Database get raw => _db;

  /// Per-phone values: they survive logout.
  Future<String?> getDevice(String key) async {
    final r = await _db.query('device', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String;
  }

  Future<void> setDevice(String key, String value) async {
    await _db.insert('device', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> close() => _db.close();

  Future<Map<String, Json>> load(String kind) async {
    final rows = await _db.query('docs', where: 'kind = ?', whereArgs: [kind]);
    final out = <String, Json>{};
    for (final r in rows) {
      try {
        out[r['id'] as String] = (jsonDecode(r['json'] as String) as Map).cast<String, dynamic>();
      } catch (_) {
        // one unreadable row must not hide the rest
      }
    }
    return out;
  }

  /// Raw JSON of every stored row (tests and diagnostics).
  Future<List<String>> rawJson() async => [for (final r in await _db.query('docs')) r['json'] as String];

  Future<int> count(String kind) async =>
      Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM docs WHERE kind = ?', [kind])) ?? 0;

  Future<int?> suOf(String kind, String id) async {
    final r = await _db.query('docs', columns: ['su_ms'], where: 'kind = ? AND id = ?', whereArgs: [kind, id]);
    return r.isEmpty ? null : r.first['su_ms'] as int;
  }

  Future<String?> getMeta(String key) async {
    final r = await _db.query('meta', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String;
  }

  static void _meta(Batch b, Map<String, String?> meta) {
    for (final e in meta.entries) {
      if (e.value == null) {
        b.delete('meta', where: 'key = ?', whereArgs: [e.key]);
      } else {
        b.insert('meta', {'key': e.key, 'value': e.value}, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }
  }

  /// Documents and cursors are committed in ONE transaction.
  Future<void> commit({
    Map<String, List<DocRow>> put = const {},
    Map<String, List<String>> remove = const {},
    List<String> clear = const [],
    Map<String, String?> meta = const {},
  }) =>
      _db.transaction((t) async {
        final b = t.batch();
        for (final k in clear) {
          b.delete('docs', where: 'kind = ?', whereArgs: [k]);
        }
        for (final e in remove.entries) {
          for (final id in e.value) {
            b.delete('docs', where: 'kind = ? AND id = ?', whereArgs: [e.key, id]);
          }
        }
        for (final e in put.entries) {
          for (final r in e.value) {
            b.insert('docs', {'kind': e.key, 'id': r.id, 'su_ms': r.su, 'json': jsonEncode(r.data)}, conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
        _meta(b, meta);
        await b.commit(noResult: true);
      });

  /// Replaces all rows of [kind] with the staged ones, atomically.
  Future<void> swap(String staging, String kind, Map<String, String?> meta) => _db.transaction((t) async {
        final b = t.batch();
        b.delete('docs', where: 'kind = ?', whereArgs: [kind]);
        b.update('docs', {'kind': kind}, where: 'kind = ?', whereArgs: [staging]);
        _meta(b, meta);
        await b.commit(noResult: true);
      });

  Future<void> wipe() => _db.transaction((t) async {
        // the outbox and the per-phone values are never wiped
        await t.delete('docs');
        await t.delete('meta');
        await t.delete('invoices');
        await t.delete('inv_dirty');
      });
}
