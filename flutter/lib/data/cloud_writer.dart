// The write side of the cloud, and what it is allowed to touch.
import 'dart:convert';

import '../core/docpages.dart';
import '../core/barcode.dart' show barcodesOf;
import '../core/customers.dart';
import '../core/item_merge.dart' show repointed;
import '../core/js.dart';
import '../core/ledger_unify.dart' show unifyRefusal;
import '../core/list_edits.dart';
import '../core/list_pay.dart';
import '../core/missed.dart';
import '../core/new_item.dart' show partSizeCalc;
import '../core/purchases.dart' show puKey;
import '../core/pricing.dart' show subPriceCalc;
import '../core/stock.dart' show getProductExpiryDates, subCountOf;
import '../core/suppliers.dart' show impMapOk;
import '../core/roles.dart';
import '../core/sale/writes.dart' show deleteField;

export '../core/missed.dart' show checkMissed;
export '../core/wanted.dart' show checkWantedDelete, checkWantedUpdate;

const writableCollections = {'pharmacy_invoices', 'pharmacy_moves', 'pharmacy_stock', 'pharmacy_products', 'pharmacy_log'};

/// Throws unless [path] is one document of a writable collection. Ids starting
/// with `_` are settings documents and are never written.
void checkWritePath(String path) {
  final parts = path.split('/');
  if (parts.length != 2 || !writableCollections.contains(parts[0]) || parts[1].isEmpty || parts[1].startsWith('_')) {
    throw ArgumentError('write refused: $path');
  }
}

/// The one write the item form makes outside [writableCollections]: the buying
/// fields of one item's cost document, merged into it.
void checkCostWrite(Map w) {
  final path = '${w['path']}', data = w['data'];
  if (w['m'] != 'setMerge' || !RegExp(r'^pharmacy_cost/\d+$').hasMatch(path) || data is! Map || !data.keys.every(const {'id', 'costPrice', 'markupPct', 'lastPurchase', '_su'}.contains)) {
    throw ArgumentError('write refused: $path');
  }
}

/// invoice.js deleteInvoicePermanently: cancelled invoices only, by the manager
/// or by their author with «حذف الفواتير».
void checkInvoiceDelete(Role by, Json invoice) {
  final id = str(invoice['id']);
  if (id.isEmpty || id.contains('/') || id.startsWith('_')) throw ArgumentError('delete refused: $id');
  if (!(by.owner || (by.can('deleteOwn') && invoice['byUid'] == by.uid))) throw StateError('forbidden');
  if (invoice['cancelled'] != true) throw StateError('not cancelled');
}

/// data.js deleteItem (and moveToTrash, logAction): by the manager or
/// «stockEdit»; a copy of the item in the trash, its catalogue and stock
/// documents (and, for the manager, its cost) deleted, the tombstone
/// susync.js adds to every deletion, and one log line.
void checkItemDelete(Role by, int pid, Json entry, Json log, String logId, {required bool cost}) {
  Never no(String what) => throw ArgumentError('write refused: item delete $what');
  if (!(by.owner || by.can('stockEdit'))) no('by this account');
  if (pid <= 0) no('of id $pid');
  if (cost && !by.owner) no('of the cost');
  final product = entry['product'];
  if (entry.length != 4 || entry['id'] != pid || product is! Map || intOf(product['id']) != pid || entry['deletedAt'] is! String || entry['deletedBy'] is! String) no('copy');
  if (log.length != 6 || log['action'] != 'delete' || log['productId'] != pid || log['at'] != entry['deletedAt'] || log['by'] is! String || log['name'] is! String || log['changes'] is! List || (log['changes'] as List).isNotEmpty) no('log line');
  if (!RegExp('^ld_${pid}_[0-9]{10,16}\$').hasMatch(logId)) no('log id $logId');
}

const _sharedFields = {
  'invMeta': {'addr', 'phone', 'lic', 'exp', 'cl', 'ret', 'foot'},
  'scan': {'posCount'},
};

/// The two settings maps of `pharmacy/metadata` this app may change, and only
/// these keys of them: the manager.
void checkShared(Role by, String field, Json changes) {
  final allowed = _sharedFields[field];
  final ok = by.owner &&
      by.uid == ownerUid &&
      allowed != null &&
      changes.isNotEmpty &&
      changes.keys.every(allowed.contains) &&
      changes.values.every((v) => field == 'scan' ? v is bool : v is String && v.length <= 300);
  if (!ok) throw ArgumentError('write refused: setting $field');
}

/// roundex.js rnAdd / rnRemove: the manager.
void checkNoRound(Role by, int pid) {
  if (!by.owner || by.uid != ownerUid || pid <= 0) throw ArgumentError('write refused: noRound $pid');
}

const _expenseNew = {'id', 'date', 'cat', 'amount', 'note', 'type', 'by', 'ts', 'upd', '_u'};
const _expenseChange = {'id', 'date', 'amount', 'note', 'upd', '_u'};
const _expenseDelete = {'id', 'del', 'upd', '_u'};

/// expenses.js exEdit / exDel: the manager; a new record, a change of its date,
/// amount and note, or its deletion mark. A record is never removed.
void checkExpense(Role by, Json e) {
  Never no(String what) => throw ArgumentError('write refused: expense $what');
  if (!by.owner || by.uid != ownerUid) no('by this account');
  final id = e['id'];
  if (id is! String || !RegExp(r'^ex[a-z0-9]{6,24}$').hasMatch(id)) no('id');
  if (e['upd'] is! String || e['_u'] != e['upd']) no('stamp');
  bool same(Set<String> f) => e.length == f.length && e.keys.every(f.contains);
  if (same(_expenseDelete)) {
    if (e['del'] != true) no('deletion mark');
    return;
  }
  if (!same(_expenseNew) && !same(_expenseChange)) no('fields');
  final date = e['date'], amount = e['amount'], note = e['note'];
  if (date is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) no('date');
  if (amount is! num || !amount.isFinite || amount <= 0) no('amount');
  if (note is! String || note.length > 300) no('note');
  if (!same(_expenseNew)) return;
  final cat = e['cat'];
  if (cat is! String || cat.trim().isEmpty || cat.length > 60) no('category');
  if (e['type'] != '' || e['ts'] is! String || e['by'] is! String) no('origin');
}

/// Throws unless [l] is a count list this account may save.
void checkCountList(Role by, Json l) {
  Never no(String what) => throw ArgumentError('write refused: count list $what');
  if (!by.can('invList')) no('by this account');
  final id = l['id'];
  if (id is! String || !RegExp(r'^c[a-z0-9]{6,24}$').hasMatch(id)) no('id');
  if (l['name'] is! String || (l['name'] as String).trim().isEmpty) no('name');
  if (l['rows'] is! List || l['groups'] is! List) no('lines');
  if ((l['rows'] as List).length > 5000 || jsonEncode(l).length > 900000) no('size');
}

/// Throws unless [id] is a count list this account may delete.
void checkCountDelete(Role by, String id) {
  if (!by.can('invList') || !RegExp(r'^c[a-z0-9]{6,24}$').hasMatch(id)) throw ArgumentError('write refused: count list deletion');
}

const _snapFields = {'id', 'date', 'label', 'ts', 'by', 'n', 'counted', 'noCost', 'cost', 'saleCosted', 'saleAll'};
final _snapId = RegExp(r'^s\d{14}[a-z0-9]{1,6}$');

/// Throws unless [x] is a stock snapshot this account may keep (the manager's).
void checkSnap(Role by, Json x) {
  Never no(String what) => throw ArgumentError('write refused: snapshot $what');
  if (!by.owner) no('by this account');
  if (x.keys.length != _snapFields.length || !_snapFields.containsAll(x.keys)) no('fields');
  if (x['id'] is! String || !_snapId.hasMatch(x['id'] as String)) no('id');
  if (x['date'] is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(x['date'] as String)) no('date');
  if (x['label'] is! String || (x['label'] as String).length > 100 || x['ts'] is! String || x['by'] is! String) no('text');
  for (final k in ['n', 'counted', 'noCost', 'cost', 'saleCosted', 'saleAll']) {
    final v = x[k];
    if (v is! num || !v.isFinite || v < 0) no(k);
  }
}

/// Throws unless [id] is a snapshot this account may delete.
void checkSnapDelete(Role by, String id) {
  if (!by.owner || !_snapId.hasMatch(id)) throw ArgumentError('write refused: snapshot deletion');
}

const _supplierPayFields = {'id', 'kind', 'createdTs', 'supplier', 'date', 'gross', 'pct', 'disc', 'net', 'by', 'no', 'note', 'stmt', 'upd', '_u'};

/// The only ledger document this app writes: a NEW supplier payment by the
/// manager. The ledger is not a writable collection for anything else.
void checkSupplierPay(Role by, Json pay) {
  num n(String k) => pay[k] is num && (pay[k] as num).isFinite ? pay[k] as num : double.nan;
  final ok = by.owner &&
      by.uid == ownerUid &&
      pay.keys.toSet().difference(_supplierPayFields).isEmpty &&
      pay.length == _supplierPayFields.length &&
      pay['id'] is String &&
      RegExp(r'^lg\d{10,16}$').hasMatch(pay['id'] as String) &&
      pay['kind'] == 'pay' &&
      pay['supplier'] is String &&
      (pay['supplier'] as String).trim().isNotEmpty &&
      pay['date'] is String &&
      RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(pay['date'] as String) &&
      n('net') > 0 &&
      n('disc') >= 0 &&
      (n('gross') - n('net') - n('disc')).abs() < 1e-6 &&
      const ['accounts', 'me'].contains(pay['by']) &&
      pay['stmt'] is bool;
  if (!ok) throw ArgumentError('write refused: supplier payment');
}

/// «تسديد» on purchase lists: the manager, one payment id, positive amounts on
/// named lists. What is written is decided by [listPayDecision].
void checkListPay(Role by, Json pay) {
  final parts = pay['parts'];
  final ids = <String>{};
  final ok = by.owner &&
      by.uid == ownerUid &&
      pay['pid'] is String &&
      RegExp(r'^m-\d{10,16}-[a-z0-9]{4,}$').hasMatch(pay['pid'] as String) &&
      pay['at'] is String &&
      RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(pay['at'] as String) &&
      parts is List &&
      parts.isNotEmpty &&
      parts.length <= maxPayLists &&
      parts.every((p) =>
          p is Map &&
          p['id'] is String &&
          (p['id'] as String).isNotEmpty &&
          !(p['id'] as String).contains('/') &&
          !(p['id'] as String).startsWith('_') &&
          ids.add(p['id'] as String) &&
          p['amount'] is num &&
          (p['amount'] as num).isFinite &&
          (p['amount'] as num) > 0);
  if (!ok) throw ArgumentError('write refused: list payment');
}

const _purchaseProductFields = {'price', 'pricing', 'subCount', 'subPrice', 'subManual', 'subType', 'arch', 'inStock', 'dlim', 'noExp', 'mt', 'metaUpdatedAt', '_su'};
const _purchaseStockFields = {'id', 'qty', 'costPrice', 'markupPct', 'lastPurchase', 'expiryDates', 'expiryDate', 'bt', '_su'};
const _purchaseCostFields = {'id', 'costPrice', 'lastPurchase', 'markupPct', '_su'};
const _listFields = {'id', 'seq', 'stmt', 'useEntry', 'cash', 'supplier', 'no', 'date', 'items', 'returnAmt', 'paid', 'payments', 'notes', 'cancelled', 'createdTs', '_u', '_su'};

/// Everything a NEW purchase list may write: the manager, the list and a new
/// supplier created whole, and named fields of its items. [reads] are the
/// documents the transaction looked at: what is created must be among them.
void checkPurchaseWrites(Role by, List<String> reads, List<Map<String, dynamic>> writes) {
  Never no(String what) => throw ArgumentError('write refused: purchase $what');
  if (!by.owner || by.uid != ownerUid) no('by another account');
  final lists = <String>{};
  for (final w in writes) {
    final path = w['path'] as String, m = w['m'];
    final data = (w['data'] as Map).cast<String, dynamic>();
    final parts = path.split('/');
    if (parts.length != 2) no(path);
    final collection = parts[0], id = parts[1];
    bool only(Set<String> fields) => data.keys.every(fields.contains);
    final number = RegExp(r'^\d+$').hasMatch(id);
    final ok = switch (collection) {
      'pharmacy_purchases' => RegExp(r'^pu[a-z0-9]{6,}$').hasMatch(id) &&
          reads.contains(path) &&
          lists.add(id) &&
          // a new list whole; an edited one by what changed (puEdit)
          ((m == 'set' && data['id'] == id && only({..._listFields, 'bonusOnly', 'autoBonus', 'gift'})) || (m == 'update' && !data.containsKey('id') && only({..._listFields, 'editedAt', 'bonusOnly', 'autoBonus', 'gift'}))) &&
          // a gift list (pu.gift): of the bonus record only, no number, nothing paid
          (!data.containsKey('gift') || (data['gift'] == true && data['bonusOnly'] == true && (!data.containsKey('seq') || data['seq'] is! num) && floatOf(data['paid']) == 0)),
      'pharmacy_suppliers' => m == 'set' && RegExp(r'^s\d{10,20}$').hasMatch(id) && data['id'] == id && only(const {'id', 'name', 'phone', '_su'}) && reads.contains(path),
      'pharmacy_products' => m == 'update' && number && only(_purchaseProductFields),
      'pharmacy_stock' => m == 'setMerge' && number && '${data['id']}' == id && only(_purchaseStockFields),
      'pharmacy_cost' => m == 'setMerge' && number && '${data['id']}' == id && only(_purchaseCostFields),
      'pharmacy_moves' => m == 'set' && id.startsWith('pu:pu') && data['kind'] == 'purchase' && id.split('#')[0] == data['key'],
      'pharmacy_log' => m == 'set' && id.startsWith('pu_'),
      _ => false,
    };
    if (!ok) no(path);
  }
  if (lists.length != 1) no('without exactly one list');
}

/// A change to one saved list (core/list_edits.dart): the manager; the list
/// updated with its own fields, or deleted; a copy in the trash.
/// The writes of «سجل الطلبيات» (core/ledger.dart): a list's statement mark
/// or order, a ledger event's, or a month closed or opened.
/// [docs]: what the change read (null in the checks that have no reads); a new
/// return and a new supplier must be read as absent.
void checkLedgerChange(Role by, List<Map<String, dynamic>> writes, [Map<String, Map<String, dynamic>?>? docs]) {
  Never no(String what) => throw ArgumentError('write refused: ledger change $what');
  if (!by.owner || by.uid != ownerUid) no('by another account');
  if (writes.isEmpty) no('with nothing');
  final ord = RegExp(r'^ord_[a-z]+$');
  // the stock may change only with one return deleted in the same writes
  final dels = [
    for (final w in writes)
      if ('${w['path']}'.startsWith('pharmacy_ledger/') && w['m'] == 'setMerge' && (w['data'] as Map)['del'] == true) '${w['path']}'.substring('pharmacy_ledger/'.length)
  ];
  final delRet0 = dels.length == 1 ? dels.single : null;
  // a new return (core/list_stock.dart planRetCreate): one, whole, a ret
  final news = [
    for (final w in writes)
      if ('${w['path']}'.startsWith('pharmacy_ledger/') && w['m'] == 'set' && (w['data'] as Map)['kind'] == 'ret') '${w['path']}'.substring('pharmacy_ledger/'.length)
  ];
  final newRet = news.length == 1 ? news.single : null;
  if (news.length > 1 || (newRet != null && delRet0 != null)) no('two returns at once');
  final delRet = delRet0 ?? newRet;
  final moveKind = delRet0 != null ? 'lgdel' : 'lgret';
  // the stock changes only with that return's move, which keeps it from changing twice
  final stockWrites = writes.where((w) => RegExp(r'^pharmacy_(products|stock|cost)/').hasMatch('${w['path']}')).length;
  final moved = writes.where((w) => '${w['path']}'.startsWith('pharmacy_moves/')).length;
  if (stockWrites > 0 && (delRet == null || moved == 0)) no('the stock without its move');
  if ((stockWrites > 0 || moved > 0) && delRet0 != null && docs?['pharmacy_ledger/$delRet0']?['kind'] != 'ret') no('the stock with another event deleted');
  // a new receipt or payment (core/ledger_pay.dart planPayNew): one, alone, where
  // nothing is, with its supplier when new
  final newPays = [
    for (final w in writes)
      if ('${w['path']}'.startsWith('pharmacy_ledger/') && w['m'] == 'set' && _payKinds.contains((w['data'] as Map)['kind'])) '${w['path']}'.substring('pharmacy_ledger/'.length)
  ];
  bool absent(String path) => docs != null && docs.containsKey(path) && docs[path] == null;
  // a payment's own supplier, new: with the payment written or edited
  final payNames = {
    for (final w in writes)
      if ('${w['path']}'.startsWith('pharmacy_ledger/') && (w['data'] as Map)['supplier'] is String && ((w['data'] as Map)['kind'] == 'pay' || docs?['${w['path']}']?['kind'] == 'pay'))
        (w['data'] as Map)['supplier']
  };
  if (newPays.length > 1 || (newPays.isNotEmpty && (newRet != null || delRet0 != null))) no('two events at once');
  if (newPays.isNotEmpty) {
    if (!absent('pharmacy_ledger/${newPays.single}')) no('a payment over another event');
    for (final w in writes) {
      final path = '${w['path']}';
      if (path != 'pharmacy_ledger/${newPays.single}' && !path.startsWith('pharmacy_suppliers/')) no('other writes with a new payment');
    }
  }
  if (writes.where((w) => '${w['path']}'.startsWith('pharmacy_suppliers/')).length > 1) no('two suppliers at once');
  // a new return: written alone with what goes with it, where nothing is yet,
  // its stock only for its own items and only when it takes them out
  Map<String, dynamic>? newEv;
  if (newRet != null) {
    newEv = (writes.firstWhere((w) => w['path'] == 'pharmacy_ledger/$newRet')['data'] as Map).cast<String, dynamic>();
    if (!absent('pharmacy_ledger/$newRet')) no('a return over another event');
    for (final w in writes) {
      final path = '${w['path']}';
      if (path.startsWith('pharmacy_ledger/') && path != 'pharmacy_ledger/$newRet') no('other events with a new return');
      if (path.startsWith('pharmacy_purchases/')) no('lists with a new return');
      if (path.startsWith('pharmacy_suppliers/') && (!absent(path) || (w['data'] as Map)['name'] != newEv['supplier'])) no('a supplier over another');
    }
    final pids = {for (final it in newEv['items'] is List ? newEv['items'] as List : const []) if (it is Map) '${it['pid']}'};
    if (stockWrites > 0 && newEv['stockOut'] != true) no('the stock with a return that keeps it');
    for (final w in writes) {
      final m = RegExp(r'^pharmacy_(products|stock|cost)/(.+)$').firstMatch('${w['path']}');
      if (m != null && !pids.contains(m.group(2))) no('the stock of an item not returned');
      // nothing of the price: quantities only (a split cost document goes back as it was read)
      final data = (w['data'] as Map).cast<String, dynamic>();
      if (m != null && m.group(1) == 'stock' && data.keys.any(const {'costPrice', 'markupPct', 'lastPurchase'}.contains)) no('a cost with a new return');
      if (m != null && m.group(1) == 'cost') {
        final was = docs?['${w['path']}'] ?? const <String, dynamic>{};
        if (data.entries.any((e) => e.key != 'id' && e.key != '_su' && jsonEncode(e.value) != jsonEncode(was[e.key]))) no('a cost with a new return');
      }
    }
  }
  for (final w in writes) {
    final path = w['path'] as String, m = w['m'];
    final data = (w['data'] as Map).cast<String, dynamic>();
    final parts = path.split('/');
    final id = parts.length == 2 ? parts[1] : '';
    bool fields(Set<String> also) => data.isNotEmpty && data.keys.every((k) => also.contains(k) || ord.hasMatch(k));
    final ok = switch (parts[0]) {
      'pharmacy_purchases' => m == 'update' &&
          isListId(id) &&
          fields({'stmt', '_u'}) &&
          (!data.containsKey('stmt') || data['stmt'] is bool) &&
          data['_u'] is String &&
          data.entries.every((e) => !ord.hasMatch(e.key) || e.value is int),
      // the new return itself: its fields, nothing else
      'pharmacy_ledger' when m == 'set' && data['kind'] == 'ret' =>
          RegExp(r'^lg\d{10,20}$').hasMatch(id) &&
          data['id'] == id &&
          data.keys.every(_retFields.contains) &&
          _retFields.every((k) => k == '_su' || data.containsKey(k)) &&
          data['amount'] is num &&
          (data['mode'] == 'net' || data['mode'] == 'unrec') &&
          data['items'] is List &&
          data['stmt'] is bool &&
          data['stockOut'] is bool &&
          data['_u'] == data['upd'],
      // a new receipt or payment: its fields, typed
      'pharmacy_ledger' when m == 'set' && _payKinds.contains(data['kind']) =>
          RegExp(r'^lg\d{10,20}$').hasMatch(id) &&
          data['id'] == id &&
          data.keys.every({..._payFields, 'id', 'kind', 'createdTs', '_su'}.contains) &&
          (data['kind'] == 'recv' ? _recvOk(data, whole: true) : _payOk(data, whole: true)) &&
          data['createdTs'] is String &&
          data['upd'] is String &&
          data['_u'] == data['upd'],
      // a receipt or payment edited or deleted (lgPayForm with ev, lgPayDel), as read
      'pharmacy_ledger' when m == 'setMerge' && _payKinds.contains(docs?[path]?['kind']) =>
          RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*$').hasMatch(id) &&
          fields({..._payFields, 'del', 'delAt', 'delBy'}) &&
          (docs![path]!['kind'] == 'recv' ? _recvOk(data, whole: false) : _payOk(data, whole: false)) &&
          ['ord_pay', 'ord_recv'].every((k) => !data.containsKey(k) || data[k] is int) &&
          !data.keys.any(const {'kind', 'id', 'createdTs'}.contains) &&
          (!data.containsKey('del') || (data['del'] == true && data['delAt'] is String && data['delBy'] is String)) &&
          data['upd'] is String &&
          data['_u'] == data['upd'],
      // «الملخص المالي»'s settings (core/ledger_sum.dart planFinField), alone,
      // whole: a margin, each year's own fields typed or as they were read
      'pharmacy_ledger' when id == 'finset' => m == 'set' && writes.length == 1 && _finOk(data, docs?[path]),
      // a whole close event: every field it needs, nothing else
      'pharmacy_ledger' when id.startsWith('close-') => m == 'set' &&
          RegExp(r'^\d{4}-\d{2}$').hasMatch('${data['month']}') &&
          id == 'close-${data['month']}' &&
          data['id'] == id &&
          data['kind'] == 'close' &&
          data['del'] is bool &&
          ['date', 'createdTs', 'upd', '_u'].every((k) => data[k] is String && (data[k] as String).isNotEmpty) &&
          (data['del'] == true) == (data['delAt'] is String && data['delBy'] is String) &&
          data.keys.every({'id', 'kind', 'month', 'date', 'del', 'createdTs', 'upd', '_u', 'delAt', 'delBy'}.contains),
      // an imported bonus linked to a list or a representative, unlinked, or
      // deleted (blink.js blLink, blUnlink, blDel), as read
      'pharmacy_ledger' when m == 'setMerge' && docs?[path]?['kind'] == 'bimp' =>
          !truthy(docs![path]!['del']) &&
          data.keys.every(const {'rep', 'linkRid', 'linkNo', 'linkSup', 'del', 'delAt', 'delBy', 'upd', '_u'}.contains) &&
          ['rep', 'linkRid', 'linkSup'].every((k) => !data.containsKey(k) || data[k] is String) &&
          (!data.containsKey('linkNo') || data['linkNo'] is String || data['linkNo'] is num) &&
          // a list or a representative, not both; deleted alone
          !(truthy(data['rep']) && truthy(data['linkRid'])) &&
          (!data.containsKey('del') || !data.keys.any(const {'rep', 'linkRid', 'linkNo', 'linkSup'}.contains)) &&
          (!data.containsKey('linkRid') || RegExp(r'^([A-Za-z0-9][A-Za-z0-9_-]*)?$').hasMatch('${data['linkRid']}')) &&
          (!data.containsKey('del') || (data['del'] == true && truthy(data['delAt']) && data['delAt'] is String && truthy(data['delBy']) && data['delBy'] is String)) &&
          data['upd'] is String &&
          data['_u'] == data['upd'],
      // a mark or a place on an event already there; a return's credit note,
      // its month, its edit (ledger.js lgSetCn, lgSetDeduct, lgEditRet) or its deletion
      'pharmacy_ledger' => m == 'setMerge' &&
          RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*$').hasMatch(id) &&
          !id.startsWith('close-') &&
          fields({'stmt', 'upd', '_u', ..._retText, 'amount', 'mode', 'del'}) &&
          (!data.containsKey('stmt') || data['stmt'] is bool) &&
          _retText.every((k) => !data.containsKey(k) || data[k] is String) &&
          (!data.containsKey('amount') || (data['amount'] is num && (data['amount'] as num) > 0)) &&
          (!data.containsKey('mode') || data['mode'] == 'net' || data['mode'] == 'unrec') &&
          (!data.containsKey('del') || (data['del'] == true && data['delAt'] is String && data['delBy'] is String)) &&
          data['upd'] is String &&
          data['_u'] == data['upd'] &&
          data.entries.every((e) => !ord.hasMatch(e.key) || e.value is int),
      // a deleted return's items back in the stock (core/list_stock.dart planRetDeleteStock)
      // quantities only: nothing of the price
      'pharmacy_products' => delRet != null && m == 'update' && RegExp(r'^\d+$').hasMatch(id) && data.keys.every(const {'inStock', 'dlim', 'noExp', 'mt', 'metaUpdatedAt', '_su'}.contains),
      'pharmacy_stock' => delRet != null && m == 'setMerge' && RegExp(r'^\d+$').hasMatch(id) && '${data['id']}' == id && data.keys.every(_purchaseStockFields.contains),
      'pharmacy_cost' => delRet != null && m == 'setMerge' && RegExp(r'^\d+$').hasMatch(id) && '${data['id']}' == id && data.keys.every(_purchaseCostFields.contains),
      'pharmacy_moves' => delRet != null && m == 'set' && data['kind'] == moveKind && data['key'] == '$moveKind:$delRet' && data['inv'] == delRet && id.split('#')[0] == data['key'],
      // a new supplier with it (puUpsertSupplier)
      'pharmacy_suppliers' => (newRet != null || (payNames.contains(data['name']) && absent(path))) &&
          m == 'set' &&
          RegExp(r'^s\d{10,20}$').hasMatch(id) &&
          data['id'] == id &&
          data['name'] is String &&
          data.keys.every(const {'id', 'name', 'phone', '_su'}.contains),
      // logAction('qty') of its items
      'pharmacy_log' => newRet != null && m == 'set' && id.startsWith('lr_${newRet}_') && data['action'] == 'qty' && data.keys.every(const {'at', 'by', 'action', 'productId', 'name', 'changes'}.contains),
      _ => false,
    };
    if (!ok) no(path);
  }
}

bool _finOk(Map<String, dynamic> d, Map<String, dynamic>? was) {
  if (!d.keys.every(const {'id', 'kind', 'margin', 'byYear', 'upd', '_u'}.contains)) return false;
  if (d['id'] != 'finset' || d['kind'] != 'finset' || d['upd'] is! String || d['_u'] != d['upd']) return false;
  // the old margin for all years: kept as it was read; a new document's a number (its 30)
  final live = was != null && !truthy(was['del']);
  if (live) {
    if (was.containsKey('margin') != d.containsKey('margin') || (d.containsKey('margin') && !_sameJson(was['margin'], d['margin']))) return false;
  } else if (d.containsKey('margin') && !(d['margin'] is num && (d['margin'] as num).isFinite)) {
    return false;
  }
  final by = d['byYear'], old = was != null && !truthy(was['del']) && was['byYear'] is Map ? was['byYear'] as Map : const {};
  if (by is! Map) return false;
  for (final e in by.entries) {
    // a year left as it was read (the web may have kept any)
    if (old.containsKey('${e.key}') && _sameJson(old['${e.key}'], e.value)) continue;
    if (!RegExp(r'^-?\d{1,6}$').hasMatch('${e.key}') || e.value is! Map) return false;
    final o = old['${e.key}'] is Map ? old['${e.key}'] as Map : const {};
    for (final f in (e.value as Map).entries) {
      if (o.containsKey(f.key) && _sameJson(o[f.key], f.value)) continue;
      final ok = switch ('${f.key}') {
        'opening' || 'closing' => (f.value is num && (f.value as num).isFinite) || f.value == '',
        'margin' => f.value is num && (f.value as num).isFinite,
        'incDisc' || 'incUnrec' || 'incXfer' => f.value is bool,
        _ => false,
      };
      if (!ok) return false;
    }
  }
  return true;
}

/// Two values the same as JSON would hold them (NaN and the like are not).
bool _sameJson(Object? a, Object? b) {
  try {
    return jsonEncode(a) == jsonEncode(b);
  } catch (_) {
    return false;
  }
}

const _payKinds = {'pay', 'recv'};
const _payFields = {'supplier', 'date', 'gross', 'pct', 'disc', 'net', 'by', 'no', 'note', 'stmt', 'amount', 'upd', '_u', 'ord_pay', 'ord_recv'};

/// A receipt: its amount above 0, its words text, none of a payment's fields.
bool _recvOk(Map<String, dynamic> d, {required bool whole}) {
  bool has(String k) => d.containsKey(k);
  if (whole && !['amount', 'date', 'no', 'note'].every(has)) return false;
  if (d.keys.any(const {'supplier', 'gross', 'pct', 'disc', 'net', 'by', 'stmt'}.contains)) return false;
  if (has('amount') && (d['amount'] is! num || !((d['amount'] as num) > 0))) return false;
  for (final k in ['date', 'no', 'note']) {
    if (has(k) && d[k] is! String) return false;
  }
  return true;
}

/// A payment's numbers: the net is the gross less the discount, none below 0,
/// the percent a number or ''. [whole]: a new one has them all.
bool _payOk(Map<String, dynamic> d, {required bool whole}) {
  bool has(String k) => d.containsKey(k);
  if (whole && !['supplier', 'gross', 'disc', 'net', 'by', 'date'].every(has)) return false;
  if (has('amount')) return false;
  if (has('supplier') && (d['supplier'] is! String || (d['supplier'] as String).trim().isEmpty)) return false;
  for (final k in ['gross', 'disc', 'net']) {
    if (has(k) && (d[k] is! num || (d[k] as num) < 0)) return false;
  }
  if (has('gross') && !((d['gross'] as num) > 0)) return false;
  if (has('gross') != has('disc') || has('gross') != has('net')) return false;
  if (has('net') && (d['net'] as num) != (d['gross'] as num) - (d['disc'] as num)) return false;
  if (has('pct') && d['pct'] is! num && d['pct'] != '') return false;
  if (has('by') && d['by'] != 'accounts' && d['by'] != 'me') return false;
  for (final k in ['date', 'no', 'note']) {
    if (has(k) && d[k] is! String) return false;
  }
  if (has('stmt') && d['stmt'] is! bool) return false;
  return true;
}

/// The id that sends a change to [checkBackfillChange] (no list has it).
const backfillChange = 'backfill';

/// «تحديث المواد»: items' last purchase, cost and expiry dates. No stock
/// count, no pack price, no document made or removed; the batches («bt») and
/// the unit price follow the web's rules (puProductWrites).
void checkBackfillChange(Role by, List<Map<String, dynamic>> writes, Map<String, Map<String, dynamic>?> docs) {
  Never no(String what) => throw ArgumentError('write refused: backfill $what');
  if (!by.owner || by.uid != ownerUid) no('by another account');
  final split = docs['pharmacy_cost/_meta']?['on'] == true;
  for (final w in writes) {
    final path = '${w['path']}';
    final data = (w['data'] as Map).cast<String, dynamic>();
    final m = RegExp(r'^(pharmacy_products|pharmacy_stock|pharmacy_cost)/(\d+)$').firstMatch(path);
    if (m == null || docs['pharmacy_products/${m.group(2)}'] == null || docs['pharmacy_stock/${m.group(2)}'] == null) no(path);
    bool only(Set<String> fields) => data.keys.every(fields.contains);
    final ok = switch (m.group(1)) {
      'pharmacy_products' => w['m'] == 'update' && only(const {'subPrice', 'subManual', 'subType', 'inStock', 'dlim', 'mt', 'metaUpdatedAt', '_su'}),
      'pharmacy_stock' => w['m'] == 'setMerge' && '${data['id']}' == m.group(2) && only(const {'id', 'costPrice', 'markupPct', 'lastPurchase', 'expiryDates', 'expiryDate', 'bt', '_su'}),
      _ => split && w['m'] == 'setMerge' && '${data['id']}' == m.group(2) && only(_purchaseCostFields),
    };
    if (!ok) no(path);
    // a cost is a real figure, or the one already there
    final cost = data['costPrice'];
    if (data.containsKey('costPrice') && !((cost is num && cost > 0) || jsonEncode(cost) == jsonEncode(docs[path]?['costPrice']))) no('cost $path');
  }
}

/// The id that sends a change to [checkSupplierChange] (no list has it).
const supplierChange = 'supplier';

/// «المذاخر»: one supplier's record (name, phone, closed; anything else as the
/// server has it) and, with a new name, the name alone on that supplier's lists.
void checkSupplierChange(Role by, List<Map<String, dynamic>> writes, Map<String, Map<String, dynamic>?> docs) {
  Never no(String what) => throw ArgumentError('write refused: supplier change $what');
  if (!by.owner || by.uid != ownerUid) no('by another account');
  if (writes.isEmpty) no('with nothing');
  final first = writes.first;
  final path = '${first['path']}';
  final m = RegExp(r'^pharmacy_suppliers/(s\d{10,20})$').firstMatch(path);
  if (m == null || first['m'] != 'set' || !docs.containsKey(path)) no(path);
  final data = (first['data'] as Map).cast<String, dynamic>(), was = docs[path];
  const own = {'id', 'name', 'phone', 'closed'};
  final name = data['name'];
  if (data['id'] != m.group(1) || name is! String || name.trim().isEmpty || data['phone'] is! String || data['closed'] is! bool) no('record');
  if ({...data.keys, ...?was?.keys}.any((k) => !own.contains(k) && (!data.containsKey(k) || was == null || !was.containsKey(k) || jsonEncode(data[k]) != jsonEncode(was[k])))) no('another field');
  final names = <String>{if (was != null) puKey(was['name'])};
  final seen = {path};
  for (final w in writes.skip(1)) {
    final p = '${w['path']}';
    final d = (w['data'] as Map).cast<String, dynamic>();
    final parts = p.split('/');
    if (w['m'] != 'update' || parts.length != 2 || parts[0] != 'pharmacy_purchases' || !isListId(parts[1]) || !seen.add(p)) no(p);
    if (d.length != 2 || d['supplier'] != name || d['_u'] is! String || docs[p] == null) no(p);
    names.add(puKey(docs[p]!['supplier']));
  }
  if (names.length > 1) no('another supplier\'s list');
}

/// The id that sends a change to [checkImpMapChange] (no list has it).
const impMapChange = 'impmap';

/// «استيراد فاتورة المذخر»'s memory (impui.js saveMap): the impMap field of
/// ONE supplier and nothing else — an update of that field alone on the record
/// read in the same transaction, or, where there is none, the supplier made
/// whole as puUpsertSupplier makes it (id, name, an empty phone) with its
/// memory. The manager only.
void checkImpMapChange(Role by, List<Map<String, dynamic>> writes, Map<String, Map<String, dynamic>?> docs) {
  Never no(String what) => throw ArgumentError('write refused: import memory $what');
  if (!by.owner || by.uid != ownerUid) no('by another account');
  if (writes.length != 1) no('without exactly one write');
  final w = writes.single, path = '${w['path']}';
  final m = RegExp(r'^pharmacy_suppliers/(s\d{10,20})$').firstMatch(path);
  if (m == null || !docs.containsKey(path) || w['data'] is! Map) no(path);
  final data = (w['data'] as Map).cast<String, dynamic>(), was = docs[path];
  if (was != null) {
    if (w['m'] != 'update' || data.length != 1 || !data.containsKey('impMap')) no('another field');
  } else {
    final name = data['name'];
    if (w['m'] != 'set' || data.length != 4 || data['id'] != m.group(1) || name is! String || name.trim().isEmpty || name.length > 200 || data['phone'] != '' || !data.containsKey('impMap')) no('new supplier');
  }
  if (!impMapOk(data['impMap'])) no('shape');
}

/// The id that sends a change to [checkBonusChange] (no list has it).
const bonusChange = 'bonus';

/// The id that sends a change to [checkUnifyChange] (no list has it).
const unifyChange = 'unify';

/// The id that sends a change to [checkXferChange] (no list has it).
const xferChange = 'xfer';

/// The id that sends a change to [checkItemMerge] (no list has it).
const mergeChange = 'merge';

const _mergeFill = {'img', 'activeIngredient', 'details', 'brand', 'meta', 'subGid', 'price'};

/// «ضم لمادة أخرى» (core/item_merge.dart planItemMerge): by the manager or
/// «stockEdit». The item merged away is read, copied to the trash, logged and
/// deleted; the item kept takes its quantity (by its own numbers), its
/// barcodes and dates and only fills what it lacks; linked items change their
/// link only; each record only names the item kept in place of the other;
/// purchase lists and the ledger need «المشتريات», others' invoices the manager.
void checkItemMerge(Role by, List<Map<String, dynamic>> writes, Map<String, Map<String, dynamic>?> docs) {
  Never no(String what) => throw ArgumentError('write refused: merge $what');
  if (!(by.owner || by.can('stockEdit'))) no('by this account');
  final trash = writes.where((w) => '${w['path']}'.startsWith('pharmacy_trash/')).toList();
  if (trash.length != 1) no('without one trash copy');
  final sid = intOf((trash.single['data'] as Map)['id']);
  final alias = RegExp(r'^pharmacy_ledger/alias-(\d+)$');
  final kept = writes.where((w) => w['path'] != 'pharmacy_products/$sid' && '${w['path']}'.startsWith('pharmacy_products/') && ((w['data'] as Map).containsKey('keywords') || (w['data'] as Map).containsKey('barcodes'))).toList();
  if (kept.length != 1) no('without the item kept');
  final did = intOf('${kept.single['path']}'.split('/')[1]);
  if (sid <= 0 || did <= 0 || sid == did) no('of $sid into $did');
  final src = docs['pharmacy_products/$sid'], dst = docs['pharmacy_products/$did'];
  if (src == null || dst == null || docs['pharmacy_stock/$sid'] == null || docs['pharmacy_stock/$did'] == null) no('of an item not there');
  final srcStock = docs['pharmacy_stock/$sid']!, dstStock = docs['pharmacy_stock/$did']!;
  String js(Object? x) => jsonEncode(x);
  Map<String, dynamic> bare(Map m) => {for (final e in m.entries) if (!const {'_su', '_u', 'upd'}.contains(e.key)) '${e.key}': e.value};
  var moves = 0;
  final linkedIds = <String>{};
  for (final w in writes) {
    final path = '${w['path']}', m = w['m'], d = (w['data'] as Map).cast<String, dynamic>();
    final parts = path.split('/');
    final ok = switch (parts[0]) {
      'pharmacy_products' when parts[1] == '$sid' => m == 'delete',
      'pharmacy_stock' when parts[1] == '$sid' => m == 'delete',
      'pharmacy_cost' when parts[1] == '$sid' => m == 'delete' && by.owner,
      'pharmacy_products' when parts[1] == '$did' => m == 'setMerge' &&
          d.entries.every((e) => switch (e.key) {
                'mt' || 'dlim' || 'inStock' || '_su' || 'subType' || 'subManual' || 'subPrice' || 'keywords' || 'link' || 'links' || 'metaUpdatedAt' => true,
                'barcodes' => e.value is List && barcodesOf(dst).every((b) => (e.value as List).contains(b)),
                'barcode' => d['barcodes'] is List && (d['barcodes'] as List).isNotEmpty && e.value == (d['barcodes'] as List).first,
                // only what the item kept lacks, from the one merged away
                _ => _mergeFill.contains(e.key) && !(e.key == 'price' ? floatOf(dst['price']) > 0 : truthy(dst[e.key])) && js(e.value) == js(src[e.key]),
              }),
      'pharmacy_stock' when parts[1] == '$did' => m == 'setMerge' &&
          '${d['id']}' == '$did' &&
          d.keys.every(const {'id', 'qty', 'loose', 'expiryDates', 'expiryDate', 'bt', '_su'}.contains) &&
          js(d['qty']) == js(intOf(srcStock['qty']) == 0 ? null : {r'$inc': intOf(srcStock['qty'])}) &&
          js(d['loose']) == js(intOf(srcStock['loose']) == 0 ? null : {r'$inc': intOf(srcStock['loose'])}),
      'pharmacy_cost' when parts[1] == '$did' => m == 'setMerge' && by.owner && '${d['id']}' == '$did' && d.keys.every(const {'id', 'costPrice', 'lastPurchase', 'markupPct', '_su'}.contains),
      'pharmacy_products' => m == 'setMerge' && d.keys.every(const {'link', 'links', 'mt', 'metaUpdatedAt', '_su'}.contains) && () {
          final x = docs[path];
          final was = x != null && ((x['link'] is Map && intOf((x['link'] as Map)['pid']) == sid) || (x['links'] is List && (x['links'] as List).any((l) => l is Map && intOf(l['pid']) == sid)));
          if (was) linkedIds.add(parts[1]);
          return was;
        }(),
      'pharmacy_stock' || 'pharmacy_cost' => m == 'setMerge' && d.keys.every(const {'id', '_su'}.contains) && '${d['id']}' == parts[1] && (parts[0] == 'pharmacy_stock' || by.owner),
      'pharmacy_moves' => m == 'set' && ++moves == 1 && docs.containsKey(path) && docs[path] == null && d['kind'] == 'count' && d['key'] == parts[1] &&
          (d['lines'] as List?)?.length == 1 && intOf(((d['lines'] as List).single as Map)['p']) == did,
      'pharmacy_trash' => m == 'set' && parts[1] == '$sid' && intOf(((d['product'] as Map?) ?? const {})['id']) == sid,
      'pharmacy_tomb' => m == 'set' && parts[1] == '$sid' && d['c'] == 'products' && '${d['id']}' == '$sid',
      'pharmacy_log' => m == 'set' && docs[path] == null && RegExp('^lm_${sid}_[0-9]{10,16}_[de]\$').hasMatch(parts[1]) && ((d['action'] == 'delete' && d['productId'] == sid) || (d['action'] == 'edit' && d['productId'] == did)) && d.keys.every(const {'at', 'by', 'action', 'productId', 'name', 'changes'}.contains),
      'pharmacy_ledger' when alias.hasMatch(path) => m == 'set' && by.owner && d['from'] == sid && d['to'] == did && d['kind'] == 'alias' && d['id'] == 'alias-$sid',
      // a record: only its lines of the one merged away name the one kept
      'pharmacy_purchases' || 'pharmacy_ledger' || 'pharmacy_invoices' => m == 'set' &&
          docs[path] != null &&
          (parts[0] == 'pharmacy_invoices' ? (by.owner || (by.can('sell') && docs[path]!['byUid'] == by.uid && d['byUid'] == by.uid && docs[path]!['deleted'] != true)) : (by.owner || by.can('purchases'))) &&
          js(bare(d)) == js(bare(repointed(docs[path]!, sid, did))) &&
          js(bare(d)) != js(bare(docs[path]!)),
      _ => false,
    };
    if (!ok) no('write $m $path');
  }
  for (final p in ['pharmacy_products/$sid', 'pharmacy_stock/$sid', 'pharmacy_products/$did', 'pharmacy_stock/$did', 'pharmacy_tomb/$sid']) {
    if (!writes.any((w) => w['path'] == p)) no('without $p');
  }
  if (writes.where((w) => '${w['path']}'.startsWith('pharmacy_log/')).length != 2) no('without its two log lines');
  if ((intOf(srcStock['qty']) != 0 || intOf(srcStock['loose']) != 0) && moves != 1) no('the stock without its move');
  // the docs read: every item the merge rewrites was read
  for (final w in writes) {
    final pp = '${w['path']}'.split('/');
    final linkedDoc = (pp[0] == 'pharmacy_stock' || pp[0] == 'pharmacy_cost') && linkedIds.contains(pp[1]);
    if (!docs.containsKey(w['path']) && !linkedDoc && !'${w['path']}'.startsWith(RegExp('pharmacy_(trash|tomb|log|ledger/alias)'))) no('${w['path']} not read');
  }
  if (linkedIds.contains('$did') || linkedIds.contains('$sid')) no('a link of the items themselves');
  if (dstStock['arch'] == true || srcStock['arch'] == true) no('of an archived item');
}

const _xferFields = {'id', 'kind', 'date', 'items', 'amount', 'note', 'stockApplied', 'createdTs', 'pharmacy', 'dir', 'mode', 'upd', '_u'};
const _expFields = {'id', 'kind', 'date', 'items', 'amount', 'note', 'stockApplied', 'createdTs', 'reason', 'upd', '_u'};
const _xpayFields = {'id', 'kind', 'pharmacy', 'dir', 'amount', 'date', 'note', 'createdTs', 'upd', '_u'};

/// «المناقلة بين الصيدليات» (core/ledger_xfer.dart, core/list_stock.dart
/// planXferCreate, planXferDelete): the manager; ONE event a save: a new
/// pharmacy, payment or transfer (where nothing is), or a transfer or payment
/// marked deleted, as read. The stock only with a transfer that moves it: its
/// own items, quantities and dates only (nothing of the price), with its move.
void checkXferChange(Role by, List<Map<String, dynamic>> writes, [Map<String, Map<String, dynamic>?>? docs]) {
  Never no(String what) => throw ArgumentError('write refused: transfer $what');
  if (!by.owner || by.uid != ownerUid) no('by another account');
  if (docs == null) no('without what was read');
  final events = [for (final w in writes) if ('${w['path']}'.startsWith('pharmacy_ledger/')) w];
  if (events.length != 1) no('without exactly one event');
  final ev = events.single, path = '${ev['path']}', id = path.substring('pharmacy_ledger/'.length);
  final data = (ev['data'] as Map).cast<String, dynamic>(), was = docs[path];
  bool text(Object? v) => v is String;
  bool day(Object? v) => v is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v);
  final stamped = data['upd'] is String && data['_u'] == data['upd'];
  // the event
  String? moveKey, moveKind;
  Set<int> pids = {};
  var stockIn = false;
  switch ((ev['m'], data['kind'])) {
    case ('set', 'pharm'):
      if (!(RegExp(r'^lg\d{10,20}$').hasMatch(id) && data['id'] == id && docs.containsKey(path) && was == null && data.keys.every(const {'id', 'kind', 'name', 'createdTs', 'upd', '_u'}.contains) && data['name'] is String && (data['name'] as String).trim().isNotEmpty && text(data['createdTs']) && stamped)) no(path);
    case ('set', 'xpay'):
      if (!(RegExp(r'^lg\d{10,20}$').hasMatch(id) && data['id'] == id && docs.containsKey(path) && was == null && data.keys.every(_xpayFields.contains) && _xpayFields.every(data.containsKey) && data['pharmacy'] is String && (data['pharmacy'] as String).trim().isNotEmpty && (data['dir'] == 'recv' || data['dir'] == 'paid') && data['amount'] is num && (data['amount'] as num) > 0 && day(data['date']) && text(data['note']) && text(data['createdTs']) && stamped)) no(path);
    case ('set', 'xfer' || 'exp'):
      final items = data['items'];
      final x = data['kind'] == 'xfer';
      // an item written off edited (planExpEdit): over itself, its stock left as it was
      final edit = !x && was != null;
      final ok = RegExp(r'^lg\d{10,20}$').hasMatch(id) &&
          data['id'] == id &&
          docs.containsKey(path) &&
          (edit
              ? was['kind'] == 'exp' &&
                  !truthy(was['del']) &&
                  data['stockApplied'] == truthy(was['stockApplied']) &&
                  data['createdTs'] == (str(was['createdTs']).isNotEmpty ? was['createdTs'] : data['upd']) &&
                  jsonEncode(data['oldAmount']) == jsonEncode(was['oldAmount']) &&
                  data.keys.every({..._expFields, 'oldAmount'}.contains) &&
                  _expFields.every(data.containsKey)
              : was == null &&
                  data.keys.every(x ? _xferFields.contains : _expFields.contains) &&
                  (x ? _xferFields : _expFields).every(data.containsKey)) &&
          (x
              ? data['pharmacy'] is String && (data['pharmacy'] as String).trim().isNotEmpty && (data['dir'] == 'out' || data['dir'] == 'in') && const {'credit', 'consign', 'cash'}.contains(data['mode'])
              : data['reason'] is String && (data['reason'] as String).trim().isNotEmpty) &&
          day(data['date']) &&
          text(data['note']) &&
          text(data['createdTs']) &&
          data['stockApplied'] is bool &&
          stamped &&
          items is List &&
          items.isNotEmpty &&
          items.every((l) =>
              l is Map &&
              l.keys.every(const {'pid', 'name', 'qty', 'cost', 'expiry', 'unit'}.contains) &&
              l['pid'] is int &&
              (l['pid'] as int) > 0 &&
              l['name'] is String &&
              l['qty'] is int &&
              (l['qty'] as int) > 0 &&
              l['cost'] is num &&
              (l['cost'] as num) >= 0 &&
              l['expiry'] is String &&
              (!l.containsKey('unit') || l['unit'] == 'part')) &&
          data['amount'] is num &&
          ((data['amount'] as num) - items.fold<num>(0, (s, l) => s + ((l as Map)['qty'] as int) * (l['cost'] as num))).abs() < 1e-6;
      if (!ok) no(path);
      if (data['stockApplied'] == true && !edit) {
        moveKey = 'lgx:$id';
        moveKind = 'lgx';
        pids = {for (final l in items) (l as Map)['pid'] as int};
        stockIn = data['dir'] == 'in';
      }
    case ('setMerge', _):
      final ok = was != null &&
          const {'xfer', 'xpay', 'exp'}.contains(was['kind']) &&
          !truthy(was['del']) &&
          data.keys.every(const {'del', 'delAt', 'delBy', 'upd', '_u'}.contains) &&
          data['del'] == true &&
          data['delAt'] is String &&
          (data['delAt'] as String).isNotEmpty &&
          data['delBy'] is String &&
          (data['delBy'] as String).isNotEmpty &&
          stamped;
      if (!ok) no(path);
      if ((was['kind'] == 'xfer' || was['kind'] == 'exp') && truthy(was['stockApplied'])) {
        moveKey = 'lgdel:$id';
        moveKind = 'lgdel';
        pids = {for (final l in (was['items'] is List ? was['items'] as List : const [])) if (l is Map) intOf(l['pid'])};
        stockIn = was['kind'] == 'exp' || was['dir'] == 'out';
      }
    default:
      no(path);
  }
  // what goes with it
  final stockWrites = writes.where((w) => RegExp(r'^pharmacy_(products|stock|cost)/').hasMatch('${w['path']}')).length;
  final moved = writes.where((w) => '${w['path']}'.startsWith('pharmacy_moves/')).length;
  if ((stockWrites > 0) != (moved > 0)) no('the stock without its move');
  for (final w in writes) {
    if (identical(w, ev)) continue;
    final p = '${w['path']}', m = w['m'];
    final d = (w['data'] as Map).cast<String, dynamic>();
    final parts = p.split('/');
    final pid = parts.length == 2 ? int.tryParse(parts[1]) : null;
    final mine = moveKey != null && pid != null && pids.contains(pid);
    // the item as it was read: its catalogue, stock and cost documents together
    final item = <String, dynamic>{
      ...?docs['pharmacy_products/$pid'],
      ...?docs['pharmacy_stock/$pid'],
      ...?docs['pharmacy_cost/$pid'],
    };
    final readBt = docs['pharmacy_stock/$pid']?['bt'] is Map ? docs['pharmacy_stock/$pid']!['bt'] as Map : const {};
    final ok = switch (parts[0]) {
      // what the stock decides (inStock, the scan limit), and the part's
      // size and price set again as the item's own (partNorm, subManualNorm)
      'pharmacy_products' => mine &&
          m == 'update' &&
          d.keys.every(const {'inStock', 'dlim', 'noExp', 'mt', 'metaUpdatedAt', 'subType', 'subManual', 'subPrice', '_su'}.contains) &&
          (!d.containsKey('subType') || d['subType'] == partSizeCalc(str(item['meta']), subCountOf(item))) &&
          (!d.containsKey('subManual') || d['subManual'] == false) &&
          (!d.containsKey('subPrice') || d['subPrice'] == subPriceCalc(item['price'], subCountOf(item))),
      // quantities and dates: out when sent (or a received one deleted), in
      // otherwise; the dates grow only when the stock does; nothing of a price
      'pharmacy_stock' => mine &&
          m == 'setMerge' &&
          '${d['id']}' == '$pid' &&
          d.keys.every(const {'id', 'qty', 'loose', 'expiryDates', 'expiryDate', 'bt', '_su'}.contains) &&
          (!d.containsKey('qty') || (d['qty'] is Map && (d['qty'] as Map)[r'$inc'] is num && (stockIn ? (d['qty'] as Map)[r'$inc'] as num >= 0 : (d['qty'] as Map)[r'$inc'] as num <= 0))) &&
          (!d.containsKey('loose') || (d['loose'] is int && (d['loose'] as int) >= 0)) &&
          (stockIn || !d.containsKey('expiryDates') || (d['expiryDates'] is List && (d['expiryDates'] as List).every(getProductExpiryDates(item).contains))) &&
          // a batch keeps the purchase price it was read with: none new
          (!d.containsKey('bt') ||
              (d['bt'] is Map &&
                  (d['bt'] as Map).values.every((b) {
                    final pr = b is Map ? b['pr'] : null;
                    return pr == null || jsonEncode(pr) == jsonEncode(deleteField) || readBt.values.any((r) => r is Map && jsonEncode(r['pr']) == jsonEncode(pr));
                  }))),
      // a split cost document goes back as the item was read
      'pharmacy_cost' => mine && m == 'setMerge' && '${d['id']}' == '$pid' && d.entries.every((e) => e.key == 'id' || e.key == '_su' || jsonEncode(e.value) == jsonEncode(item[e.key])),
      'pharmacy_moves' => moveKey != null && m == 'set' && d['kind'] == moveKind && d['key'] == moveKey && d['inv'] == id && p.substring('pharmacy_moves/'.length).split('#')[0] == moveKey && docs['pharmacy_moves/$moveKey'] == null && docs['pharmacy_moves/$moveKey#0'] == null,
      'pharmacy_log' => moveKind == 'lgx' && m == 'set' && parts[1].startsWith('lx_${id}_') && d['action'] == 'qty' && pids.contains(d['productId']) && d.keys.every(const {'at', 'by', 'action', 'productId', 'name', 'changes'}.contains),
      _ => false,
    };
    if (!ok) no(p);
  }
}

/// «سجل توحيد الوارد» (core/ledger_unify.dart planUnify): the manager; lines
/// of lists, returns and imported bonus taking one item's name and link, as
/// read, nothing else.
void checkUnifyChange(Role by, List<Map<String, dynamic>> writes, [Map<String, Map<String, dynamic>?>? docs]) {
  if (!by.owner || by.uid != ownerUid) throw ArgumentError('write refused: unify by another account');
  if (docs == null) throw ArgumentError('write refused: unify without what was read');
  final why = unifyRefusal(writes, docs);
  if (why != null) throw ArgumentError('write refused: unify $why');
}

const _breqFields = {'id', 'kind', 'createdTs', 'name', 'company', 'qty', 'expiry', 'supplier', 'listNo', 'date', 'rep', 'received', 'sale', 'stockAdd', 'pid', 'applied', 'setupSkip', 'expAdded', 'gen', 'upd', '_u', '_su'};
const _breqText = {'name', 'company', 'expiry', 'supplier', 'listNo', 'date', 'rep', 'received', 'createdTs', 'upd', '_u'};

/// «البونص» (core/list_stock.dart planBreqSave, planBreqDelete,
/// planBreqDeleteImported): one gift written whole or marked deleted, as read,
/// the stock of its own items with its move (no price); or imported requests
/// deleted, nothing else with them.
void checkBonusChange(Role by, List<Map<String, dynamic>> writes, [Map<String, Map<String, dynamic>?>? docs]) {
  Never no(String what) => throw ArgumentError('write refused: bonus change $what');
  if (!by.owner || by.uid != ownerUid) no('by another account');
  // the imported requests already gone: nothing to write
  if (writes.isEmpty) return;
  if (docs == null) no('without what was read');
  // lgBonusLine: one list, alone, its bonus's sale value, or a line of an
  // imported list of bonus only taken out (the list with its last)
  final lists = [for (final w in writes) if ('${w['path']}'.startsWith('pharmacy_purchases/')) w];
  if (lists.isNotEmpty) {
    final w = lists.first, path = '${w['path']}';
    final r = docs[path];
    if (writes.length != 1 || r == null || truthy(r['cancelled'])) no('$path with other writes or not read');
    final old = [for (final l in r['items'] is List ? r['items'] as List : const []) if (l is Map) l.cast<String, dynamic>()];
    final bo = (truthy(r['bonusOnly']) || '${r['no'] ?? ''}'.startsWith('BONUS-')) && !truthy(r['gift']) && !truthy(r['autoBonus']);
    String js(Object? x) => jsonEncode(x);
    Map<String, dynamic> noSale(Map<String, dynamic> l) => {...l}..remove('bonusSale');
    final data = (w['data'] as Map).cast<String, dynamic>();
    final ok = switch (w['m']) {
      'delete' => data.isEmpty && bo && old.length == 1,
      'update' => data.keys.every(const {'items', '_u'}.contains) &&
          data['_u'] is String &&
          data['items'] is List &&
          (data['items'] as List).every((l) => l is Map) &&
          () {
            final now = [for (final l in data['items'] as List) (l as Map).cast<String, dynamic>()];
            if (now.length == old.length) {
              return [for (var i = 0; i < now.length; i++) js(noSale(now[i])) == js(noSale(old[i])) && (!now[i].containsKey('bonusSale') || (now[i]['bonusSale'] is num && (now[i]['bonusSale'] as num) >= 0))].every((x) => x);
            }
            if (!bo || now.length != old.length - 1) return false;
            return List.generate(old.length, (k) => k).any((k) => js([...old]..removeAt(k)) == js(now));
          }(),
      _ => false,
    };
    if (!ok) no(path);
    return;
  }
  final deletes = writes.where((w) => w['m'] == 'delete').toList();
  if (deletes.isNotEmpty) {
    for (final w in writes) {
      final path = '${w['path']}';
      final e = docs[path];
      if (w['m'] != 'delete' || !path.startsWith('pharmacy_ledger/') || (w['data'] as Map).isNotEmpty || e == null || e['kind'] != 'breq' || !truthy(e['imp'])) no('$path deleted');
    }
    return;
  }
  final evs = [for (final w in writes) if ('${w['path']}'.startsWith('pharmacy_ledger/')) w];
  if (evs.length != 1) no('without exactly one gift');
  final path = '${evs.single['path']}', id = path.substring('pharmacy_ledger/'.length);
  final data = (evs.single['data'] as Map).cast<String, dynamic>();
  final was = docs[path];
  if (!docs.containsKey(path)) no('a gift not read');
  if (was != null && (!const {'breq', 'bimp'}.contains(was['kind']) || truthy(was['del']))) no('over another event');
  final m = evs.single['m'];
  final ok = switch (m) {
    // whole: its own fields typed, or what the edited one had already
    'set' => RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*$').hasMatch(id) &&
        (was != null || RegExp(r'^lg\d{10,20}$').hasMatch(id)) &&
        data['id'] == id &&
        data['kind'] == (was?['kind'] ?? 'breq') &&
        data.keys.every((k) => _breqFields.contains(k) || (was != null && was.containsKey(k) && jsonEncode(was[k]) == jsonEncode(data[k]))) &&
        (was == null || data['createdTs'] == was['createdTs']) &&
        (!data.containsKey('del') || data['del'] == false) &&
        data['name'] is String &&
        (data['name'] as String).trim().isNotEmpty &&
        data['qty'] is int &&
        (data['sale'] is num && (data['sale'] as num) >= 0) &&
        data['stockAdd'] is bool &&
        _breqText.every((k) => !data.containsKey(k) || data[k] is String) &&
        (!data.containsKey('pid') || data['pid'] is int) &&
        ['applied', 'setupSkip', 'expAdded'].every((k) => !data.containsKey(k) || data[k] is bool) &&
        (!data.containsKey('gen') || data['gen'] is int) &&
        data['upd'] is String &&
        data['_u'] == data['upd'],
    'setMerge' => was != null &&
        data.keys.every(const {'del', 'delAt', 'delBy', 'upd', '_u'}.contains) &&
        data['del'] == true &&
        data['delAt'] is String &&
        data['delBy'] is String &&
        data['upd'] is String &&
        data['_u'] == data['upd'],
    _ => false,
  };
  if (!ok) no(path);
  // its stock: the items it had and has, with the one move of this save
  final pids = {if (was != null && truthy(was['applied'])) '${was['pid']}', if (m == 'set' && data['applied'] == true) '${data['pid']}'};
  final moves = [for (final w in writes) if ('${w['path']}'.startsWith('pharmacy_moves/')) w];
  final stock = writes.where((w) => RegExp(r'^pharmacy_(products|stock|cost)/').hasMatch('${w['path']}')).length;
  final gen = m == 'set' && data['applied'] == true ? intOf(data['gen']) : 0;
  final keyOk = RegExp('^breq:${RegExp.escape(id)}:(add|rev):\\d+\$');
  if (stock > 0 && moves.isEmpty) no('the stock without its move');
  for (final w in writes) {
    final p = '${w['path']}', mm = w['m'];
    if (p == path) continue;
    final d = (w['data'] as Map).cast<String, dynamic>();
    final parts = p.split('/');
    final did = parts.length == 2 ? parts[1] : '';
    final ok = switch (parts[0]) {
      'pharmacy_products' => pids.contains(did) && mm == 'update' && d.keys.every(const {'inStock', 'dlim', 'noExp', 'mt', 'metaUpdatedAt', '_su'}.contains),
      'pharmacy_stock' => pids.contains(did) && mm == 'setMerge' && '${d['id']}' == did && d.keys.every(_purchaseStockFields.contains) && !d.keys.any(const {'costPrice', 'markupPct', 'lastPurchase'}.contains),
      // a split cost goes back as it was read
      'pharmacy_cost' => pids.contains(did) && mm == 'setMerge' && '${d['id']}' == did && d.entries.every((e) => e.key == 'id' || e.key == '_su' || jsonEncode(e.value) == jsonEncode((docs[p] ?? const {})[e.key])),
      'pharmacy_moves' => pids.isNotEmpty &&
          mm == 'set' &&
          _absentIn(docs, p) &&
          d['kind'] == 'breq' &&
          d['inv'] == id &&
          keyOk.hasMatch('${d['key']}') &&
          did.split('#')[0] == d['key'] &&
          // an add is this save's next one; a give-back the one it had
          // (the two never in one go: the give-back first, then the add)
          ('${d['key']}'.contains(':add:')
              ? '${d['key']}' == 'breq:$id:add:$gen' && gen == intOf(was?['gen']) + 1 && !(was != null && truthy(was['applied']))
              : '${d['key']}' == 'breq:$id:rev:${intOf(was?['gen'])}' && was != null && truthy(was['applied']) && data['applied'] != true),
      'pharmacy_log' => pids.isNotEmpty && mm == 'set' && did.startsWith('lb_${id}_') && d['action'] == 'qty' && d.keys.every(const {'at', 'by', 'action', 'productId', 'name', 'changes'}.contains),
      _ => false,
    };
    if (!ok) no(p);
  }
  if ({for (final w in moves) '${(w['data'] as Map)['key']}'}.length > 1) no('two moves at once');
}

bool _absentIn(Map<String, Map<String, dynamic>?> docs, String path) => docs.containsKey(path) && docs[path] == null;

const _retFields = {'id', 'kind', 'date', 'supplier', 'listId', 'listNo', 'items', 'amount', 'reason', 'note', 'mode', 'cnNo', 'cnDate', 'stmt', 'stockOut', 'deductMonth', 'createdTs', 'upd', '_u', '_su'};
const _retText = {'cnNo', 'cnDate', 'deductMonth', 'date', 'reason', 'note', 'delAt', 'delBy'};

void checkListChange(Role by, String listId, List<Map<String, dynamic>> writes) {
  Never no(String what) => throw ArgumentError('write refused: list change $what');
  if (!by.owner || by.uid != ownerUid) no('by another account');
  if (!isListId(listId)) no(listId);
  var touched = 0;
  for (final w in writes) {
    final path = w['path'] as String, m = w['m'];
    final data = (w['data'] as Map).cast<String, dynamic>();
    final parts = path.split('/');
    final id = parts.length == 2 ? parts[1] : '';
    final number = RegExp(r'^\d+$').hasMatch(id);
    bool only(Set<String> fields) => data.keys.every(fields.contains);
    final ok = switch (parts[0]) {
      _ when path == listPath(listId) => (m == 'update' && data.keys.every({..._listFields, 'cancelledAt'}.contains) && !data.containsKey('id')) || (m == 'delete' && data.isEmpty),
      _ when path == 'pharmacy_trash/purchase_$listId' => m == 'set' && data['id'] == 'purchase_$listId' && data['kind'] == 'purchase',
      // cancelling the list or adding its lines (core/list_stock.dart): its items' stock
      'pharmacy_products' => m == 'update' && number && only(_purchaseProductFields),
      'pharmacy_stock' => m == 'setMerge' && number && '${data['id']}' == id && only(_purchaseStockFields),
      'pharmacy_cost' => m == 'setMerge' && number && '${data['id']}' == id && only(_purchaseCostFields),
      'pharmacy_moves' => m == 'set' &&
          id.split('#')[0] == data['key'] &&
          data['inv'] == listId &&
          ((data['kind'] == 'pucancel' && data['key'] == 'pu:$listId:cancel') || (data['kind'] == 'puapply' && '${data['key']}'.startsWith('puapply:$listId:'))),
      'pharmacy_log' => m == 'set' && id.startsWith('pa_${listId}_'),
      _ => false,
    };
    if (!ok) no(path);
    if (path == listPath(listId)) touched++;
  }
  if (touched != 1) no('without the list once');
}

/// What happened to one debt payment.
enum PayOutcome { applied, duplicate, cancelled, missing }

class PayResult {
  PayResult(this.outcome, [this.invoice]);
  final PayOutcome outcome;

  /// The invoice as it is after the call (null: gone), without `_su`.
  final Json? invoice;
}

/// The decision made inside the payment transaction, on the server's copy.
PayOutcome payDecision(Json? invoice, Object? pid) {
  if (invoice == null) return PayOutcome.missing;
  if (hasPid(invoice, pid)) return PayOutcome.duplicate;
  if (invoice['deleted'] == true) return PayOutcome.missing;
  if (truthy(invoice['cancelled'])) return PayOutcome.cancelled;
  return PayOutcome.applied;
}

/// Works out the writes of an edit from the server's copies, read by path
/// inside the transaction (null: missing). Throws to refuse; may run again.
typedef EditPlan = List<Map<String, dynamic>> Function(Map<String, Json?> docs);

abstract class CloudWriter {
  /// Merges [changes] into one settings map of `pharmacy/metadata` and returns
  /// the map as written.
  Future<Json> commitShared(Role by, String field, Json changes);

  /// Marks an item as kept out of «تسوية السعر», or removes the mark.
  Future<void> commitNoRound(Role by, int pid, bool on, int mt);

  /// One edit of an issued invoice in one transaction: all of [reads] are
  /// read, then what [plan] returns is written, or nothing. Throws what [plan]
  /// throws, or RemoteError.
  Future<void> commitEdit(List<String> reads, EditPlan plan);

  /// One payment on one invoice, in one transaction: applied once per `pid`.
  /// Throws RemoteError.
  Future<PayResult> commitPayment(String invId, Json pay);

  /// One expense record, in one transaction: a new one only if its id is free,
  /// a change or a deletion mark only on one that is there and not deleted.
  /// False: nothing was written. Throws RemoteError.
  Future<bool> commitExpense(Role by, Json expense);

  /// Saves one record of pharmacy_followups. False: nothing written, it was
  /// deleted or saved later on another device.
  Future<bool> commitFollowup(Role by, Json doc, {required bool create});

  Future<void> deleteFollowup(Role by, String id);

  /// «صفحات الأطباء»: one doctor's public page, written whole.
  Future<void> commitDoctorPage(Role by, String tok, Json doc);
  Future<void> deleteDoctorPage(Role by, String tok);

  /// A search a doctor found nothing for, under their page.
  Future<void> deleteDoctorMiss(Role by, String tok, String key);

  /// A request a doctor sent to the pharmacy.
  Future<void> deleteDoctorRequest(Role by, String id);

  /// Saves one count list of pharmacy_counts, merged with the server's copy, in
  /// one transaction. One that is not new is not made again once deleted.
  Future<void> commitCountList(Role by, Json list, {required bool create});

  /// Deletes one count list of pharmacy_counts for good, as the web does. The
  /// stock is not touched.
  Future<void> commitCountDelete(Role by, String id);

  /// One new stock snapshot; never written over one that is there.
  Future<void> commitSnap(Role by, Json snap);

  /// Deletes one stock snapshot.
  Future<void> commitSnapDelete(Role by, String id);

  /// Creates one supplier payment in the ledger, in one transaction, only if
  /// no document has its id. False: it was already there. Throws RemoteError.
  Future<bool> commitSupplierPay(Role by, Json pay);

  /// One payment over one or more purchase lists, in one transaction: each
  /// gets `paid`, `payments`, `_u` and `_su` changed and nothing else, or none
  /// does. Throws RemoteError.
  Future<ListPayOutcome> commitListPay(Role by, Json pay, Map<String, double> linked);

  /// A new purchase list in ONE transaction: [reads] are read, then what
  /// [plan] returns is written (checked by [checkPurchaseWrites]), or nothing.
  /// Throws what [plan] throws, or RemoteError.
  Future<void> commitPurchase(Role by, List<String> reads, EditPlan plan);

  /// A change to one saved list in ONE transaction: [reads] are read, then
  /// what [plan] returns is written (checked by [checkListChange]), or
  /// nothing. Throws what [plan] throws (ListRefused), or RemoteError.
  Future<void> commitListChange(Role by, String listId, List<String> reads, ListPlan plan);

  /// Creates one «لم تجد المادة؟» request under its own id (never a second
  /// one). Throws RemoteError.
  /// A change of a request of pharmacy_missed already there; false: it was
  /// deleted, or changed later, on another device.
  Future<bool> commitWanted(Role by, Json request);
  Future<void> deleteWanted(Role by, String id);

  Future<void> commitMissed(Role by, Json request);

  /// Hides a cancelled invoice for good, in ONE transaction that reads it
  /// first: [marks] on it, and a copy in the trash for whoever may write there.
  /// Throws RemoteError.
  Future<void> commitInvoiceDelete(Role by, String invId, Json marks);

  /// Deletes one item (data.js deleteItem) in ONE transaction that reads it
  /// first: the copy [entry] in the trash, the log line [log], the tombstone,
  /// and its documents. Nothing when it is already gone. Throws RemoteError.
  Future<void> commitItemDelete(Role by, int pid, Json entry, Json log, String logId);

  /// One WriteBatch. Completes when the server has accepted it, which may be
  /// long after the call when there is no network. Throws RemoteError.
  Future<void> commit(List<Map<String, dynamic>> writes);
}

// ---------- صفحات الأطباء ----------
void _doctorOwner(Role by) {
  if (!by.owner) throw ArgumentError('write refused: the doctors\' pages are the manager\'s');
}

bool _plainId(String id) => id.isNotEmpty && id.length <= 120 && !id.contains('/');

/// The public page holds the listed fields and nothing else.
void checkDoctorPage(Role by, String tok, Json doc) {
  _doctorOwner(by);
  if (!validDocToken(tok)) throw ArgumentError('write refused: bad page');
  const top = ['v', 'name', 'cfg', 'items', 'tx', 'upd', 'qupd', 'off'];
  final items = doc['items'];
  if (doc.keys.any((k) => !top.contains(k)) || items is! Map) throw ArgumentError('write refused: bad page');
  for (final it in items.values) {
    if (it is! Map || it.keys.any((k) => !docItemKeys.contains(k))) throw ArgumentError('write refused: a field that may not be published');
  }
}

void checkDoctorDelete(Role by, String tok, [String? key]) {
  _doctorOwner(by);
  if (!validDocToken(tok) || (key != null && !(key.startsWith('n_') && _plainId(key)))) throw ArgumentError('write refused: bad page');
}

void checkDoctorRequest(Role by, String id) {
  _doctorOwner(by);
  if (!_plainId(id)) throw ArgumentError('write refused: bad request');
}
