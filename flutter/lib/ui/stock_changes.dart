// Stock changes, as the screens see them: who may, and saving one.
import 'dart:math';

import '../core/barcode.dart';
import '../core/js.dart';
import '../core/merge.dart';
import '../core/new_item.dart';
import '../core/stock_edit.dart';
import '../data/item_delete.dart';
import '../data/outbox.dart';
import '../data/remote_source.dart';
import 'app_state.dart';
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
    final Json pub, stock;
    try {
      final a = await server('pharmacy_products'), b = await server('pharmacy_stock');
      if (a == null || b == null) throw StockRefused('أضف المادة إلى المخزن من الموقع');
      pub = a;
      stock = b;
    } on RemoteError {
      throw StockRefused('الحفظ يحتاج اتصالاً بالإنترنت');
    }
    await engine.adopt({'pharmacy_products/$pid': pub, 'pharmacy_stock/$pid': stock});
    refresh();
    final now = mergeProduct(pub, stock, null);
    if (shown != null && shown != (type == 'edit' ? editMeaning(now) : stockMeaning(now))) {
      throw StockRefused(type == 'edit' ? 'تغيّرت بيانات المادة في السحابة منذ فتح الشاشة. راجِع القيم الحالية ثم احفظ.' : 'تغيّر مخزون المادة في السحابة منذ فتح الشاشة. عُدّ من جديد على الرصيد الحالي.', reload: true);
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
    var asked = body;
    final change = body['edit'];
    final newPrice = change is Map ? change['price'] : (type == 'card' && body['keepPrice'] != true && num0(body['price']) != num0(pub['price']) ? body['price'] : null);
    if (newPrice != null) {
      var cost = 0.0;
      if (isOwner) {
        // the cost has its own document, or is still in the stock one
        try {
          cost = num0(mergeProduct(pub, stock, await server('pharmacy_cost'))['costPrice']);
        } on RemoteError {
          throw StockRefused('الحفظ يحتاج اتصالاً بالإنترنت');
        }
      }
      // only the limit goes into the intent, never the cost
      final limit = limitForPrice(pub, num0(newPrice), owner: isOwner, cost: cost, scan: this.scan);
      if (limit != null) asked = change is Map ? {...body, 'edit': {...change, 'dlim': limit}} : {...body, 'dlim': limit};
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
    };
    final OutboxOp op;
    try {
      op = await outbox.enqueueStock(user: me.uid, name: str(pub['name']), intent: intent, chunk: buildStockChunk(pub: pub, stock: stock, intent: intent), basis: basisOf(intent, pub, stock));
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
    Future<Json?> server(String c) => remote.getDoc(c, '$pid').timeout(const Duration(seconds: 8), onTimeout: () => throw RemoteError('timeout'));
    try {
      final pub = await server('pharmacy_products');
      if (pub == null) {
        await engine.forget('$pid');
        refresh();
        return;
      }
      final stock = await server('pharmacy_stock');
      final cost = isOwner ? await server('pharmacy_cost') : null;
      await deleteItemForGood(writer: cloud, enabled: () => sellingOn, by: role!, product: mergeProduct(pub, stock, cost), now: outbox.serverNow, actor: actor().by)
          .timeout(const Duration(seconds: 12), onTimeout: () => throw RemoteError('timeout'));
    } on RemoteError catch (e) {
      throw StockRefused(e.code == 'refused' || e.code == 'permission-denied' ? 'رفض الخادم الحذف' : 'الحذف يحتاج اتصالاً بالإنترنت');
    } on StateError {
      throw StockRefused('الكتابة متوقفة على هذا الهاتف');
    }
    await engine.forget('$pid');
    refresh();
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
      throw StockRefused(e.isPermission ? 'رفض الخادم الطلب: لا تملك صلاحية إضافة المواد' : 'الحفظ يحتاج اتصالاً بالإنترنت');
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
