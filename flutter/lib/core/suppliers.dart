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
