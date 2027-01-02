// Stock changes, as the screens see them: who may, and saving one.
import 'dart:async';
import 'dart:math';

import '../core/barcode.dart';
import '../core/item_merge.dart';
import '../core/js.dart';
import '../core/list_edits.dart' show listPath;
import '../core/merge.dart';
import '../core/new_item.dart';
import '../core/stock_edit.dart';
import '../data/cloud_writer.dart' show mergeChange;
import '../data/item_delete.dart';
import '../data/outbox.dart';
import '../data/remote_source.dart';
import 'app_state.dart';
import 'count_apply.dart';
import 'selling.dart';

class StockRefused extends Refused {
  StockRefused(super.message, {this.reload = false});

  /// The item changed on the server: the screen loads it again.
  final bool reload;
  @override
  String get title => reload ? 'تغيّر المخزون' : 'لم يُحفظ التعديل';
}

extension StockChanges on AppState {
  /// The manager or «stockEdit», with the switch on (the rules refuse others).
  bool get canEditStock => sellingOn && seesStock && (isOwner || can('stockEdit'));

  String? stockBlock(int pid) => outbox.hasOpForItem(pid) ? 'على هذه المادة عملية لم تُرسل أو رفضها الخادم. عالجها أولاً.' : null;

  /// Saves one change of one item. [body] is the intent's own part, [shown]
  /// what the screen was opened on. True when the server has it.
  /// [onQueued] runs once the change is stored on the phone (its effect is in
  /// the stock the screens show from then on).
  Future<bool> saveStock({required int pid, required String type, required Json body, String? shown, void Function()? onQueued}) async {
    if (!canEditStock) throw StockRefused('لا تملك صلاحية تعديل المخزون من هذا الهاتف');
    if (!ready) throw StockRefused('لم تكتمل المزامنة بعد');
    final held = stockBlock(pid);
    if (held != null) throw StockRefused(held);
    Future<Json?> server(String c) => remote.getDoc(c, '$pid').timeout(const Duration(seconds: 8), onTimeout: () => throw RemoteError('timeout'));
    // without a connection the change is made from the phone's copy; the outbox
    // compares it with the server before sending and refuses it if that moved
    var offline = false;
    Json? a, b;
    try {
      a = await server('pharmacy_products');
      b = await server('pharmacy_stock');
    } on RemoteError {
      offline = true;
      a = engine.pub['$pid'];
      b = engine.stock['$pid'];
    }
    if (a == null || b == null) throw StockRefused('أضف المادة إلى المخزن من الموقع');
    final Json pub = a, stock = b;
    if (!offline) {
      await engine.adopt({'pharmacy_products/$pid': pub, 'pharmacy_stock/$pid': stock});
      refresh();
    }
    // the cost document, and whether the cost has one (data.js costSplitOn)
    Json? costDoc;
    var split = false;
    Future<void> readCost() async {
      if (!isOwner) return;
      if (!offline) {
        try {
          costDoc = await server('pharmacy_cost');
          split = (await remote.getDoc('pharmacy_cost', '_meta').timeout(const Duration(seconds: 8)))?['on'] == true;
          return;
        } catch (_) {
          offline = true;
        }
      }
      costDoc = engine.cost['$pid'];
      split = engine.cost['_meta']?['on'] == true;
    }

    if (type == 'form') await readCost();
    final now = mergeProduct(pub, stock, costDoc);
    if (shown != null && shown != (type == 'form' ? formMeaning(now, owner: isOwner) : (type == 'edit' ? editMeaning(now) : stockMeaning(now)))) {
      throw StockRefused(type == 'edit' || type == 'form' ? 'تغيّرت بيانات المادة في السحابة منذ فتح الشاشة. راجِع القيم الحالية ثم احفظ.' : 'تغيّر مخزون المادة في السحابة منذ فتح الشاشة. عُدّ من جديد على الرصيد الحالي.', reload: true);
    }
    final code = body['edit'] is Map ? cleanBarcode((body['edit'] as Map)['barcode']) : '';
    if (code.isNotEmpty) {
      final keys = barcodeKeys(code);
      for (final other in products) {
        if (intOf(other['id']) != pid && barcodesOf(other).any((b) => barcodeKeys(b).any(keys.contains))) {
          throw StockRefused('هذا الباركود مسجَّل على مادة أخرى: ${str(other['name'])}');
        }
      }
      _refuseWaitingCodes([code]);
    }
    // the form sends the whole list: the codes that are new to this item
    final codes = body['edit'] is Map ? (body['edit'] as Map)['barcodes'] : null;
    if (codes is List) {
      final mine = barcodesOf(now);
      final added = [for (final c in codes) if (!mine.contains(cleanBarcode(c))) cleanBarcode(c)];
      for (final c in added) {
        final keys = barcodeKeys(c);
        for (final other in products) {
          if (intOf(other['id']) != pid && barcodesOf(other).any((b) => barcodeKeys(b).any(keys.contains))) {
            throw StockRefused('هذا الباركود مسجَّل على مادة أخرى: ${str(other['name'])}');
          }
        }
      }
      if (added.isNotEmpty) _refuseWaitingCodes(added);
    }
    var asked = body;
    final change = body['edit'];
    final newPrice = change is Map ? change['price'] : (type == 'card' && body['keepPrice'] != true && num0(body['price']) != num0(pub['price']) ? body['price'] : null);
    if (newPrice != null) {
      // the cost has its own document, or is still in the stock one
      if (isOwner && type != 'form') await readCost();
      final cost = isOwner ? num0(mergeProduct(pub, stock, costDoc)['costPrice']) : 0.0;
      // only the limit goes into the intent, never the cost
      final limit = limitForPrice(pub, num0(newPrice), owner: isOwner, cost: cost, scan: this.scan);
      // the form works the limit out with its other writes
      if (limit != null && type != 'form') asked = change is Map ? {...body, 'edit': {...change, 'dlim': limit}} : {...body, 'dlim': limit};
    }
    final me = actor(), at = outbox.serverNow, iso = at.toUtc().toIso8601String();
    final random = Random.secure();
    const abc = '0123456789abcdefghijklmnopqrstuvwxyz';
    final intent = <String, dynamic>{
      'type': type,
      'pid': pid,
      'key': 'c${at.millisecondsSinceEpoch.toRadixString(36)}${[for (var i = 0; i < 5; i++) abc[random.nextInt(36)]].join()}',
      'ts': '${iso.substring(0, 23)}Z',
      'mt': at.millisecondsSinceEpoch,
      'by': me.by,
      'uid': me.uid,
      'email': me.email,
      ...asked,
      if (type == 'form') 'ctx': {'owner': isOwner, 'split': split, 'cost': costDoc, 'scan': this.scan, 'pricing': pricing},
    };
    final OutboxOp op;
    try {
      op = await outbox.enqueueStock(user: me.uid, name: str(pub['name']), intent: intent, chunk: buildStockChunk(pub: pub, stock: stock, intent: intent), basis: basisOf(intent, pub, stock, costDoc));
    } on StockBlocked catch (e) {
      throw StockRefused(e.message);
    } on SellingDisabled catch (e) {
      throw StockRefused('$e');
    } on StateError {
      throw StockRefused(stockBlock(pid) ?? 'تعذّر الحفظ، أعد المحاولة');
    }
    onQueued?.call();
    refresh();
    await outbox.settle(op, const Duration(seconds: 6));
    if (op.failed) throw StockRefused('رفض الخادم التعديل، وهو محفوظ ضمن ما لم يتزامن. عالجه من هناك.');
    final sent = !outbox.ops.any((o) => o.seq == op.seq);
    if (sent) {
      // the screens show what is stored now, without waiting for the listener:
      // the sale spreads its lines over these counts at once
      try {
        final a = await server('pharmacy_products'), b = await server('pharmacy_stock');
        await engine.adopt({'pharmacy_products/$pid': a, 'pharmacy_stock/$pid': b});
        refresh();
      } on RemoteError {
        // the listener brings it
      }
    }
    return sent;
  }

  /// «حذف الصنف» (data/item_delete.dart): needs a connection. The item as the
  /// server has it goes to the trash, then it leaves this phone at once.
  Future<void> deleteItem(int pid) async {
    if (!canEditStock) throw StockRefused('لا تملك صلاحية حذف المواد من هذا الهاتف');
    if (!ready) throw StockRefused('لم تكتمل المزامنة بعد');
    final held = stockBlock(pid);
    if (held != null) throw StockRefused(held);
    Future<Json?> server(String c) async {
      try {
        return await remote.getDoc(c, '$pid').timeout(const Duration(seconds: 8), onTimeout: () => throw RemoteError('timeout'));
      } on RemoteError catch (e) {
        if (e.isPermission) rethrow;
        return localDoc('$c/$pid');
      }
    }

    try {
      final pub = await server('pharmacy_products');
      if (pub == null) {
        await engine.forget('$pid');
        refresh();
        return;
      }
      final stock = await server('pharmacy_stock');
      final cost = isOwner ? await server('pharmacy_cost') : null;
      await deleteItemForGood(writer: cloud, enabled: () => sellingOn, by: role!, product: mergeProduct(pub, stock, cost), now: outbox.serverNow, actor: actor().email.isEmpty ? 'غير معروف' : actor().email)
          .timeout(const Duration(seconds: 12), onTimeout: () => throw RemoteError('timeout'));
    } on RemoteError catch (e) {
      throw StockRefused(e.code == 'refused' || e.code == 'permission-denied' ? 'رفض الخادم الحذف' : 'الحذف يحتاج اتصالاً بالإنترنت');
    } on StateError {
      throw StockRefused('الكتابة متوقفة على هذا الهاتف');
    }
    await engine.forget('$pid');
    refresh();
  }

  /// «ضم لمادة أخرى» (core/item_merge.dart): [sid] goes into [did], in one
  /// checked transaction on the server copies. Needs a connection. The
  /// records this phone has that name [sid] (purchase lists, ledger records,
  /// invoices) name [did] after it, as the web's.
  Future<void> mergeItems(int sid, int did) async {
    if (!canEditStock) throw StockRefused('لا تملك صلاحية ضم المواد من هذا الهاتف');
    if (!ready) throw StockRefused('لم تكتمل المزامنة بعد');
    for (final id in [sid, did]) {
      final held = stockBlock(id);
      if (held != null) throw StockRefused(held);
    }
    final me = actor(), at = outbox.serverNow;
    final owner = isOwner, purchasesOk = owner || can('purchases');
    // the records as this phone has them: their paths are read again on the server
    final recs = <String>{
      if (purchasesOk) ...[
        for (final r in purchases.data?.purchases ?? const <Json>[]) if (namesItem(r, sid)) listPath(str(r['id'])),
        for (final e in purchases.data?.ledger ?? const <Json>[]) if (e['kind'] != 'alias' && namesItem(e, sid)) 'pharmacy_ledger/${str(e['id'])}',
      ],
      for (final b in invoices.list)
        if (namesItem(b, sid) && (owner || (str(b['byUid']) == me.uid && b['deleted'] != true))) 'pharmacy_invoices/${str(b['id'])}',
    };
    final linked = {
      for (final x in products)
        if (intOf(x['id']) != sid && intOf(x['id']) != did && ((x['link'] is Map && intOf((x['link'] as Map)['pid']) == sid) || (x['links'] is List && (x['links'] as List).any((l) => l is Map && intOf(l['pid']) == sid))))
          'pharmacy_products/${intOf(x['id'])}',
    };
    final random = Random.secure();
    const abc = '0123456789abcdefghijklmnopqrstuvwxyz';
    final key = 'c${at.millisecondsSinceEpoch.toRadixString(36)}${[for (var i = 0; i < 5; i++) abc[random.nextInt(36)]].join()}';
    final costSplit = owner && engine.cost.isNotEmpty;
    final reads = [
      'pharmacy_products/$sid', 'pharmacy_stock/$sid', 'pharmacy_products/$did', 'pharmacy_stock/$did',
      if (costSplit) ...['pharmacy_cost/$sid', 'pharmacy_cost/$did'],
      'pharmacy_moves/$key',
      // the log may be read by the manager only
      if (owner) ...['pharmacy_log/lm_${sid}_${at.millisecondsSinceEpoch}_d', 'pharmacy_log/lm_${sid}_${at.millisecondsSinceEpoch}_e'],
      ...linked, ...recs,
    ];
    List<Map<String, dynamic>> plan(Map<String, Json?> docs) {
      Json? doc(String p) => docs[p];
      final sp = doc('pharmacy_products/$sid'), ss = doc('pharmacy_stock/$sid'), dp = doc('pharmacy_products/$did'), ds = doc('pharmacy_stock/$did');
      if (sp == null || ss == null || dp == null || ds == null) throw StateError('المادة لم تعد موجودة');
      Json item(Json pub, Json stock, Json? cost) => mergeProduct(pub, stock, cost);
      final linkedNow = [
        for (final p in linked)
          if (doc(p) case final x?)
            if ((x['link'] is Map && intOf((x['link'] as Map)['pid']) == sid) || (x['links'] is List && (x['links'] as List).any((l) => l is Map && intOf(l['pid']) == sid))) {...x, 'id': intOf(p.split('/')[1])}
      ];
      return planItemMerge(
        src: item(sp, ss, costSplit ? doc('pharmacy_cost/$sid') : null),
        dst: item(dp, ds, costSplit ? doc('pharmacy_cost/$did') : null),
        dstPub: dp,
        dstStock: ds,
        linked: linkedNow,
        records: {for (final p in recs) if (doc(p) case final r? when namesItem(r, sid)) p: r},
        owner: owner,
        costSplit: costSplit,
        scan: this.scan,
        now: at,
        moveKey: key,
        actor: me.by,
        email: me.email.isEmpty ? 'غير معروف' : me.email,
        uid: me.uid,
        logId: 'lm_${sid}_${at.millisecondsSinceEpoch}',
      ).writes;
    }

    if (!sellingOn) throw StockRefused('الكتابة متوقفة على هذا الهاتف');
    try {
      await cloud.commitListChange(role!, mergeChange, reads, plan).timeout(const Duration(seconds: 40), onTimeout: () => throw RemoteError('timeout'));
    } on RemoteError catch (e) {
      throw StockRefused(e.code == 'refused' || e.code == 'permission-denied' ? 'رفض الخادم الضم' : 'الضم يحتاج اتصالاً بالإنترنت');
    } on StateError catch (e) {
      throw StockRefused(e.message);
    } on ArgumentError {
      throw StockRefused('رفض التطبيق الضم: تغيّرت المادتان أو سجلاتهما');
    }
    // this phone at once: the item kept as the server has it, the other gone
    try {
      final a = await remote.getDoc('pharmacy_products', '$did'), b = await remote.getDoc('pharmacy_stock', '$did');
      await engine.adopt({'pharmacy_products/$did': a, 'pharmacy_stock/$did': b});
    } on RemoteError {
      // the listener brings it
    }
    await engine.forget('$sid');
    if (recs.isNotEmpty) unawaited(purchases.refresh(soon: true).catchError((Object _) {}));
    refresh();
    // the count lists name the item that stayed (web cnRepoint)
    try {
      await repointCounts(sid, did);
    } catch (_) {
      // the merge is done; a list that still names the old item shows it as missing
    }
  }

  /// A barcode of a new item that has not arrived is taken too.
  void _refuseWaitingCodes(List<String> codes) {
    final keys = {for (final c in codes) ...barcodeKeys(c)};
    for (final o in outbox.ops.where((o) => o.isNew)) {
      if (newItemCodes(o.intent).any((b) => barcodeKeys(b).any(keys.contains))) throw StockRefused('هذا الباركود على مادة تنتظر الإرسال: ${str(o.data['name'])}');
    }
  }

  /// Adds one item (core/new_item.dart). [id] is the form's own, taken when it
  /// opened; another is used if it is in use. [sent] false: stored on the
  /// phone, waiting to be sent; the item is not in the catalogue until then.
  Future<({int id, bool sent})> saveNewItem({required int id, required Json item}) async {
    if (!canEditStock) throw StockRefused('لا تملك صلاحية إضافة المواد من هذا الهاتف');
    if (!ready) throw StockRefused('لم تكتمل المزامنة بعد');
    if (outbox.hasOpForItem(id)) throw StockRefused(stockBlock(id)!);
    final codes = newItemCodes({'item': item});
    final holder = itemWithCode(codes, id);
    if (holder != null) throw StockRefused('هذا الباركود مسجَّل على مادة أخرى: ${str(holder['name'])}');
    _refuseWaitingCodes(codes);
    // a web save overwrites whatever is under an id: ours must be unused
    Future<bool> used(int n) async {
      for (final path in ['pharmacy_products/$n', 'pharmacy_stock/$n', newItemMove(n)]) {
        final p = path.split('/');
        if (await remote.getDoc(p[0], p[1]).timeout(const Duration(seconds: 8), onTimeout: () => throw RemoteError('timeout')) != null) return true;
      }
      return false;
    }

    var pid = id;
    try {
      for (var i = 0; await used(pid); i++) {
        if (i == 5) throw StockRefused('تعذّر تخصيص رقم للمادة، أعد المحاولة');
        final now = outbox.serverNow.millisecondsSinceEpoch;
        pid = now > pid ? now : pid + 1;
      }
    } on RemoteError catch (e) {
      // with no connection the form's own number is kept: sending looks again,
      // and never writes over what it finds there
      if (e.isPermission) throw StockRefused('رفض الخادم الطلب: لا تملك صلاحية إضافة المواد');
      pid = id;
    }
    final me = actor(), at = outbox.serverNow;
    final intent = <String, dynamic>{
      'type': 'new',
      'pid': pid,
      'ts': '${at.toUtc().toIso8601String().substring(0, 23)}Z',
      'mt': at.millisecondsSinceEpoch,
      'by': me.by,
      'uid': me.uid,
      'email': me.email,
      'item': item,
    };
    final OutboxOp op;
    try {
      op = await outbox.enqueueStock(user: me.uid, name: str(item['name']).trim(), intent: intent, chunk: buildNewItem(intent), basis: '');
    } on StockBlocked catch (e) {
      throw StockRefused(e.message);
    } on SellingDisabled catch (e) {
      throw StockRefused('$e');
    } on StateError {
      throw StockRefused('على هذه المادة عملية لم تُرسل أو رفضها الخادم. عالجها أولاً.');
    }
    refresh();
    await outbox.settle(op, const Duration(seconds: 6));
    if (op.failed) throw StockRefused('لم تُضف المادة، وهي محفوظة ضمن ما لم يتزامن. عالجها من هناك.');
    refresh();
    return (id: op.pid, sent: !outbox.ops.any((o) => o.seq == op.seq));
  }
}
