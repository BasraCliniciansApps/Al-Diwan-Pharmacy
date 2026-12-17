import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'local_db.g.dart';

/// نسخة محلية من وثائق Firestore (نفس المخطط، JSON كما هو بعد فك الترميز).
class Docs extends Table {
  TextColumn get coll => text()();
  TextColumn get id => text()();
  TextColumn get json => text()();
  @override
  Set<Column> get primaryKey => {coll, id};
}

/// مؤشرات التحديث بالفرق وإعدادات صغيرة.
class Kv extends Table {
  TextColumn get k => text()();
  TextColumn get v => text()();
  @override
  Set<Column> get primaryKey => {k};
}

@DriftDatabase(tables: [Docs, Kv])
class LocalDb extends _$LocalDb {
  LocalDb([QueryExecutor? e]) : super(e ?? driftDatabase(name: 'diwan_beta'));
  @override
  int get schemaVersion => 1;

  Future<String?> getKv(String k) async =>
      (await (select(kv)..where((t) => t.k.equals(k))).getSingleOrNull())?.v;
  Future<void> setKv(String k, String v) =>
      into(kv).insertOnConflictUpdate(KvData(k: k, v: v));

  Future<void> upsertDocs(String coll, Map<String, String> byId) => batch((b) {
        b.insertAllOnConflictUpdate(docs, [for (final e in byId.entries) Doc(coll: coll, id: e.key, json: e.value)]);
      });
  Future<void> deleteDoc(String coll, String id) =>
      (delete(docs)..where((t) => t.coll.equals(coll) & t.id.equals(id))).go();
  Future<Map<String, String>> readColl(String coll) async {
    final rows = await (select(docs)..where((t) => t.coll.equals(coll))).get();
    return {for (final r in rows) r.id: r.json};
  }
  Future<int> countColl(String coll) async {
    final c = docs.id.count();
    return (await (selectOnly(docs)..addColumns([c])..where(docs.coll.equals(coll))).map((r) => r.read(c)).getSingle()) ?? 0;
  }
}
