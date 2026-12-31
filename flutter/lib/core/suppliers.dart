// «المذاخر»'s record: saving one (puEditSupplier / puSaveSupplierRec), the new
// name carried to its past lists, and closing (puDeleteSupplier). Nothing is
// ever deleted from here: the web deletes a supplier with no records; this closes it.
import 'js.dart';
import 'list_edits.dart' show ListRefused;
import 'purchases.dart';

typedef Supplier = ({String id, String name, String phone, bool closed});

/// The record saved under [name], or an unsaved one (a name only the lists have).
Supplier supplierRecord(PurData d, String name) {
  final k = puKey(name);
  final r = d.suppliers.where((s) => puKey(s['name']) == k).firstOrNull;
  return (id: r == null ? '' : jsStr(r['id']), name: r == null || str(r['name']).isEmpty ? name : str(r['name']), phone: r == null ? '' : str(r['phone']), closed: r != null && truthy(r['closed']));
}

/// puDeleteSupplier's «used»: its lists (cancelled too), returns and payments.
int supplierUses(PurData d, String name) {
  final k = puKey(name);
  return d.purchases.where((r) => puKey(r['supplier']) == k).length + d.ledger.where((e) => !truthy(e['del']) && puKey(e['supplier']) == k).length;
}

/// The lists a new name is carried to.
List<String> supplierListIds(PurData d, String name) => [for (final r in d.purchases) if (puKey(r['supplier']) == puKey(name)) jsStr(r['id'])];

/// Why [name] cannot be saved over [old] ('' for a new supplier), or null.
String? supplierNameRefused(PurData d, String old, String name, {String id = ''}) {
  final k = puKey(name), was = puKey(old);
  if (k.isEmpty) return 'اكتب اسم المذخر';
  if (k == was) return null;
  final taken = d.suppliers.any((s) => puKey(s['name']) == k && jsStr(s['id']) != id) || d.purchases.any((r) => puKey(r['supplier']) == k) || d.ledger.any((e) => !truthy(e['del']) && puKey(e['supplier']) == k);
  if (taken) return 'هذا الاسم موجود لمذخر آخر.';
  // the web renames the lists only: returns and payments would stay under the old name
  if (was.isNotEmpty && d.ledger.any((e) => !truthy(e['del']) && puKey(e['supplier']) == was)) {
    return 'له تسديدات أو مردودات مسجّلة، وتغيير اسمه يفصلها عن حسابه.';
  }
  return null;
}

/// The writes of one save, from the server's copies: the record whole (what
/// else it holds is kept), then the new name on each of [listIds] still under [old].
List<Map<String, dynamic>> Function(Map<String, Json?>) planSupplierSave(Supplier s, {String old = '', List<String> listIds = const [], required String at}) => (docs) {
      final path = 'pharmacy_suppliers/${s.id}';
      // renamed on another device since the form was opened
      if (old.isNotEmpty && docs[path] != null && puKey(docs[path]!['name']) != puKey(old)) throw ListRefused('تغيّر المذخر من جهاز آخر. أعد فتحه.');
      return [
        {
          'm': 'set',
          'path': path,
          'data': {...?docs[path], 'id': s.id, 'name': s.name, 'phone': s.phone, 'closed': s.closed}
        },
        for (final id in listIds)
          if (puKey(docs['pharmacy_purchases/$id']?['supplier']) == puKey(old) && docs['pharmacy_purchases/$id'] != null)
            {
              'm': 'update',
              'path': 'pharmacy_purchases/$id',
              'data': {'supplier': s.name, '_u': at}
            }
      ];
    };

// ---- «استيراد فاتورة المذخر»: the supplier's memory (impui.js saveMap) ----

/// The most entries a supplier's import memory keeps.
const impMapMax = 3000;

/// A memory key: the invoice line's name as ImpCore.keyOf gives it.
bool impMapKeyOk(Object? k) => k is String && k.isNotEmpty && k.length <= 300;

/// One entry: {pid, n, c, ts} and nothing else.
bool impMapEntryOk(Object? v) {
  if (v is! Map || v.length != 4) return false;
  final pid = v['pid'], n = v['n'], c = v['c'], ts = v['ts'];
  return pid is int && pid > 0 && n is String && n.length <= 200 && c is int && c >= 0 && ts is int && ts > 0;
}

/// A whole memory: at most [impMapMax] keys, each with its entry.
bool impMapOk(Object? map) => map is Map && map.length <= impMapMax && map.entries.every((e) => impMapKeyOk(e.key) && impMapEntryOk(e.value));

/// [v] as an entry of the shape above, or null when it names no item (what
/// the web wrote with a missing name or count is mended, not lost).
Json? impMapEntry(Object? v) {
  if (v is! Map) return null;
  final p = v['pid'];
  final pid = p is num && p.isFinite && p == p.roundToDouble() ? p.toInt() : intOf(p);
  if (pid <= 0) return null;
  final n = str(v['n']), c = intOf(v['c']), ts = intOf(v['ts']);
  return {'pid': pid, 'n': n.length > 200 ? n.substring(0, 200) : n, 'c': c < 0 ? 0 : c, 'ts': ts > 0 ? ts : 1};
}

/// The write of a memory save, decided on the server's copy of supplier [id]:
/// its memory with [changes] (a key's new entry, or null: forgotten) and the
/// newest [impMapMax] kept; where there is no record yet, the supplier made as
/// puUpsertSupplier makes it ([name], an empty phone) with it.
List<Map<String, dynamic>> Function(Map<String, Json?>) planImpMapSave(String id, String name, Map<String, Json?> changes) => (docs) {
      final path = 'pharmacy_suppliers/$id', was = docs[path];
      final map = <String, Json>{};
      final old = was?['impMap'];
      if (old is Map) {
        for (final e in old.entries) {
          final v = impMapEntry(e.value);
          if (v != null && impMapKeyOk(e.key)) map[e.key as String] = v;
        }
      }
      changes.forEach((k, v) {
        final e = impMapEntry(v);
        if (v == null || e == null) {
          map.remove(k);
        } else if (impMapKeyOk(k)) {
          map[k] = e;
        }
      });
      if (map.length > impMapMax) {
        final ks = map.keys.toList()..sort((a, b) => (map[a]!['ts'] as int).compareTo(map[b]!['ts'] as int));
        for (final k in ks.take(map.length - impMapMax)) {
          map.remove(k);
        }
      }
      return [
        if (was != null)
          {'m': 'update', 'path': path, 'data': {'impMap': map}}
        else
          {'m': 'set', 'path': path, 'data': {'id': id, 'name': name.trim(), 'phone': '', 'impMap': map}}
      ];
    };
