/// Changes to a saved purchase list from the incoming «الفواتير» tab, decided
/// on the server's copy inside one transaction: its number in the month
/// (puSeqEdit), the statement (lgToggleStmt), the return amount
/// (puSetReturn) and the deletion of a cancelled list (puDeletePermanently).
library;

import 'dart:math';

import 'js.dart';
import 'purchases.dart';

/// What the transaction writes from the documents it read (by path, null:
/// gone). Throws [ListRefused] to write nothing.
typedef ListPlan = List<Map<String, dynamic>> Function(Map<String, Json?> docs);

class ListRefused implements Exception {
  ListRefused(this.message);
  final String message;
  @override
  String toString() => message;
}

String listPath(String id) => 'pharmacy_purchases/$id';

/// The id of a saved list (purchase.js: 'pu' + its draft's uid).
bool isListId(String id) => RegExp(r'^pu[a-z0-9]{6,}$').hasMatch(id);

Json _doc(Map<String, Json?> docs, String id) {
  final r = docs[listPath(id)];
  if (r == null || truthy(r['deleted']) || truthy(r['del'])) throw ListRefused('القائمة غير موجودة. حدّث الصفحة.');
  return r;
}

const _fieldsAllowed = {'seq', 'stmt'};

/// puSeqEdit / lgToggleStmt: [fields] on the list as it is now.
ListPlan planListFields(String id, Json fields, String at) {
  if (fields.isEmpty || !fields.keys.every(_fieldsAllowed.contains)) throw ArgumentError('fields');
  return (docs) {
    _doc(docs, id);
    return [
      {'m': 'update', 'path': listPath(id), 'data': {...fields, '_u': at}}
    ];
  };
}

/// puSetReturn: the amount at most the list's total; what was paid at most
/// the net that is left. [linked]: the returns linked to the list.
ListPlan planListReturn(String id, double amount, double linked, String at) => (docs) {
      final r = _doc(docs, id);
      final total = puTotalOf(r);
      final ret = tidy(min(max(amount, 0.0), total));
      final net = max(total - ret - linked, 0.0);
      return [
        {
          'm': 'update',
          'path': listPath(id),
          'data': {'returnAmt': ret, if (puNum(r['paid']) > net) 'paid': tidy(net), '_u': at}
        }
      ];
    };

/// puDeletePermanently: only a cancelled list, a copy kept in the trash
/// (data.js trashPut) for whoever may write there.
ListPlan planListDelete(String id, {required String at, required String by, required bool trash}) => (docs) {
      final r = _doc(docs, id);
      if (!truthy(r['cancelled'])) throw ListRefused('الحذف النهائي للوارد الملغى فقط');
      return [
        if (trash)
          {
            'm': 'set',
            'path': 'pharmacy_trash/purchase_$id',
            'data': {'id': 'purchase_$id', 'kind': 'purchase', 'data': {...r, 'id': id}, 'deletedAt': at, 'deletedBy': by}
          },
        {'m': 'delete', 'path': listPath(id), 'data': <String, dynamic>{}},
      ];
    };
