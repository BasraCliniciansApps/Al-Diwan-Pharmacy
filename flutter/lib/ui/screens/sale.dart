// The sale screen (web pos2.js): search or scan, the bill, discount, credit,
// «إصدار». The rules live in core/sale; this file shows and asks. The sizes,
// colours and texts are the web's: parity/spec holds what was measured there,
// and parity/diff.py compares the two pictures.
import '../web/drop_list.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/barcode.dart';
import '../../core/customers.dart';
import '../../core/js.dart';
import '../../core/pricing.dart';
import '../../core/sale/bill.dart';
import '../../core/sale/cart.dart';
import '../../core/sale/writes.dart';
import '../../core/stock.dart';
import '../../data/outbox.dart';
import '../app_state.dart';
import '../beep.dart';
import '../print/job.dart';
import '../selling.dart';
import '../theme.dart';
import '../web/css.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../web/tools.dart' show leaveToHome;
import '../widgets/common.dart';
import '../widgets/selling.dart';
import 'customers.dart';
import 'issued.dart';
import 'print.dart';
import 'purchases.dart';
import 'sale_camera.dart';
import 'sale_missed.dart';
import 'sale_stock.dart';
import 'scanner.dart';
import 'settings.dart';
import 'stock.dart';
import 'stock_forms.dart';
import 'calc.dart';

part 'sale_parts.dart';

String money(num n) => fmtNum(tidy(n));
String expLabel(String e) {
  final m = RegExp(r'^(\d{4})-(\d{2})').firstMatch(e);
  return m != null ? '${m.group(2)}/${m.group(1)}' : (e.isEmpty ? 'بدون تاريخ' : e);
}

const _notes = [250, 500, 1000, 5000, 10000, 25000, 50000];
const _heldMax = 5;

class SaleScreen extends StatefulWidget {
  const SaleScreen({super.key, this.editing});

  /// The issued invoice being edited (the server's copy); null: a new sale.
  final Json? editing;

  /// The parity pictures fix the bell's badge, as the web run does.
  @visibleForTesting
  static int? alertsForTest;

  @override
  State<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends State<SaleScreen> {
  final _q = TextEditingController();
  final _discount = TextEditingController();
  final _percent = TextEditingController();
  final _paid = TextEditingController();
  final _received = TextEditingController();
  final _customer = TextEditingController();
  final _doctor = TextEditingController();
  final _notesField = TextEditingController();
  final _company = TextEditingController();
  final _qty = <String, TextEditingController>{};
  /// Quantities typed on a card and not applied yet (the web applies one as the
  /// field is left, which is before any button's press).
  final _typed = <String, ({int pid, String unit, String v})>{};
  bool _issuing = false, _restored = false, _auto = false, _calcOn = true, _heldOpen = false;
  Json? _done;

  /// The open bottom section: 'disc', 'cr', 'calc' or null.
  String? _acc;
  String _no = '';
  List<Map<String, dynamic>> _held = [];

  AppState get _app => AppScope.read(context);
  Json? get _edit => widget.editing;

  /// An edit has a bill of its own: the sale being built stays as it is.
  Cart? _editCart;
  String _opened = '';
  bool _leaving = false;

  Cart get _cart {
    final inv = _edit;
    if (inv == null) return _app.cart;
    final env = _app.saleEnv().copyWith(restore: deductedOf(inv));
    final c = _editCart;
    if (c != null) return c..env = env;
    final made = _editCart = Cart(billOfInvoice(inv), env);
    _opened = _state(made.bill, made.bill.paid.isEmpty || floatOf(made.bill.paid) >= made.bill.total ? '' : made.bill.paid);
    return made;
  }

  Bill get _bill => _cart.bill;

  String _state(Bill b, String paid) => jsonEncode([[for (final it in b.items) it.toJson()], paid, b.discount, b.to.trim(), b.customer.trim(), b.doctor.trim(), b.notes.trim()]);

  /// pos2.js p2SaveEdit: what «بيع آجل» says was paid; '' is paid in full.
  String _editPaid() {
    final c = _cart.creditState();
    return c.src.isEmpty ? '' : jsStr(tidy(min<num>(c.paid, _bill.total)));
  }

  /// Something was changed and not saved.
  bool get _dirty {
    if (_edit == null) return false;
    final b = _bill;
    return _state(Bill()
          ..items.addAll(b.items)
          ..discount = b.discount
          ..to = _company.text
          ..customer = _customer.text
          ..doctor = _doctor.text
          ..notes = _notesField.text, _editPaid()) !=
        _opened;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // once: this runs again on every change of the app's state, and a field the
    // user has emptied must stay empty
    if (!_restored) {
      _restored = true;
      final b = _bill;
      if (_edit != null) {
        // p2Open in an edit: the paid amount of the invoice itself
        _cart
          ..paidNow = b.paid
          ..credit = b.paid.isNotEmpty;
      }
      _company.text = b.to;
      _customer.text = b.customer;
      _doctor.text = b.doctor;
      _notesField.text = b.notes;
      _discount.text = b.discount;
      _paid.text = _cart.paidNow;
      _received.text = _cart.received;
      _syncPercent();
      unawaited(_load());
    }
  }

  String get _userKey => _app.role?.uid ?? '';

  /// What this phone remembers for the screen (web localStorage).
  Future<void> _load() async {
    final app = _app;
    final auto = await app.pref('p2AutoCam') == '1';
    final calc = await app.pref('p2Calc') != '0';
    var held = <Map<String, dynamic>>[];
    try {
      held = [for (final h in jsonDecode(await app.pref('held_$_userKey') ?? '[]') as List) (h as Map).cast<String, dynamic>()];
    } catch (_) {
      // a list this version cannot read holds nothing it could resume
    }
    if (!mounted) return;
    setState(() {
      _auto = auto;
      _calcOn = calc;
      _held = held;
      // the calculator counts in an edit too (web p2CrSync)
      _cart.calc = calc;
    });
    await _loadNo();
    if (auto && _edit == null && ScannerScreen.camera && mounted) unawaited(_scan());
  }

  Future<void> _loadNo() async {
    final app = _app;
    final r = app.role;
    if (r == null) return;
    final no = _edit != null ? str(_edit!['no']) : await app.outbox.peekSaleNo(Outbox.userCode(owner: r.owner, ord: r.ord, uid: r.uid));
    if (mounted) setState(() => _no = no);
  }

  @override
  void dispose() {
    for (final c in [_q, _discount, _percent, _paid, _received, _customer, _doctor, _notesField, _company, ..._qty.values]) {
      c.dispose();
    }
    webToastClear();
    super.dispose();
  }

  void _say(String text) => webToast(context, text);
  void _warn(String text) => webToast(context, text, kind: SheetKind.warning);

  void _changed() {
    if (_bill.isEmpty && _edit == null) _bill.discount = '';
    if (_discount.text != _bill.discount && floatOf(_discount.text) != floatOf(_bill.discount)) _discount.text = _bill.discount;
    _cart.calc = _calcOn;
    _syncPercent();
    setState(() {});
  }

  Future<void> _expiredSheet(Json p, String text) async {
    final today = _app.today;
    final gone = [for (final b in expiredBatches(p, today)) '${expLabel(str(b['e']))} × ${money(intOf(b['q']))} علبة'];
    await webSheet(context,
        kind: SheetKind.warning,
        title: 'دفعة منتهية الصلاحية',
        body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_app.forms.dispName(p), textDirection: TextDirection.ltr, style: css(14, FontWeight.w700, wSub, 24.5)),
          for (final g in gone) Text(g, style: css(14, FontWeight.w400, wSub, 24.5)),
          Text(text, style: css(12.48, FontWeight.w700, wMute, 21.216)),
        ]),
        confirm: 'موافق، انتبهت',
        // the manager only (stockguard.js sgExpNote)
        deny: _app.isOwner ? 'تسجيل المنتهي' : null,
        denyIcon: 'lu_trash')
        .then((v) {
      if (v == 'deny' && mounted) _warn('«تسجيل المنتهي» لم يُبنَ في التطبيق بعد: استعمل الموقع');
    });
  }

  // ---- adding ----
  /// The sound of one posAdd of the web (pos.js, stockguard.js), and the note
  /// for few packs left when that is its reason.
  String? _sound(AddResult r, int pid) {
    final p = _app.product('$pid');
    if (p == null) return null;
    if (r.expiredOnly || r.blocked > 0) {
      beep(Beep.block);
    } else if (r.over > 0) {
      beep(Beep.ok);
    } else if (r.added > 0) {
      if (expiredBatches(p, _app.today).isNotEmpty) {
        beep(Beep.block);
      } else {
        return _lowNote(p, pid);
      }
    }
    return null;
  }

  /// [scanned]: added from the search field or a scanner (p2AddProduct).
  /// [companionsFirst]: the batch window offers them before its own check
  /// (sellpop.js spCommit).
  Future<void> _report(AddResult? r, int pid, {bool scanned = false, bool companionsFirst = false}) async {
    if (r == null) return;
    final p = _app.product('$pid');
    if (p == null) return;
    // every sound before the first window opens, in the web's order: the first
    // alert is the one that is heard
    void companions() {
      for (final l in r.linked) {
        _sound(l.result, l.pid);
      }
    }

    if (companionsFirst) companions();
    final low = _sound(r, pid);
    if (!companionsFirst) companions();
    if (scanned && r.ok && !r.needPrice && !r.expiredOnly) beep(Beep.ok);
    if (r.expiredOnly) {
      await _expiredSheet(p, 'جميع المتوفر من هذه المادة منتهي الصلاحية، فلا يمكن بيعها ولم تُضف للفاتورة.');
      return;
    }
    if (r.blocked > 0) {
      _warn('المتوفر ${stockLabel(p)} فقط، لا يمكن إضافة المزيد (نقص ${money(r.blocked)})');
    } else if (r.over > 0) {
      _warn('المطلوب أكبر من المتوفر بـ ${money(r.over)}');
    } else if (r.added > 0 && expiredBatches(p, _app.today).isNotEmpty) {
      await _expiredSheet(p, 'الدفعة المنتهية لا تُباع، وقد أُضيفت دفعة أخرى للفاتورة.');
    } else if (low != null) {
      _warn(low);
    }
    if (!mounted) return;
    if (r.companions.isNotEmpty) _say('أُضيف المرافق: ${r.companions.join(' + ')}');
    if (r.companionsFailed.isNotEmpty) _warn('تعذّر إضافة المرافق: ${r.companionsFailed.join(' + ')}');
  }

  /// stockguard.js sgLowNote: few packs left after this bill. While editing,
  /// as the web, it counts from the shelf as it is now.
  String? _lowNote(Json p, int pid) {
    final env = _cart.env;
    // an invoice that took nothing from the stock (bill.deduct off)
    if (!sgGuarded(p, env) || (_edit != null && _edit!['deducted'] == false)) return null;
    final left = billPlan(_bill, env).left(pid);
    if (left == null) return null;
    final rem = left.qty + left.loose / (hasRetail(p) ? max(1, subCountOf(p)) : 1);
    if (rem > env.lowAt) return null;
    beep(rem <= 0 ? Beep.block : Beep.low);
    return rem <= 0 ? 'تنبيه: ستنفد هذه المادة بعد هذه الفاتورة' : 'تنبيه: يتبقى ${hasRetail(p) && left.loose != 0 ? '${left.qty}+${left.loose}' : '${left.qty}'} فقط من هذه المادة';
  }

  Future<void> _add(String id) async {
    if (_issuing) return;
    final pid = intOf(id);
    final p = _app.product(id);
    if (p == null) return;
    final had = _bill.items.any((i) => i.pid == pid);
    final unit = sellDefUnit(p);
    final r = _cart.add(pid, unit, 1);
    _q.clear();
    _changed();
    // no price: the batch window makes one be typed (web posAdd)
    if (r.needPrice) return _addWindow(p);
    // pos2.js p2AddProduct: what was searched or scanned sounds when it is added
    await _report(r, pid, scanned: true);
    if (mounted) _changed();
    if (r.added > 0 && !had && mounted) {
      final other = await _askAlt(p);
      final g = other == null || !mounted ? null : _cart.group(pid, sellLocked(p) ? sellDefUnit(p) : unit);
      if (g != null) {
        final swapped = _cart.swap(pid, g.unit, other!);
        _changed();
        await _report(swapped, other);
        if (mounted) _changed();
      }
    }
  }

  /// sellpop.js spAltAsk: the id of the item chosen instead, or null.
  Future<int?> _askAlt(Json p) async {
    final alt = earlierAlt(p, _app.products, _app.today);
    if (alt == null) return null;
    Widget row(String label, Json item, String e, {bool best = false}) => Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: best ? wOkSoft : Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: best ? const Color(0xFF0B7A5A) : wSoftLine, width: 1.5)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(label, maxLines: 1, style: css(12, FontWeight.w400, wSec)),
                Text(str(item['name']), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14, FontWeight.w800, wNavy)),
              ]),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: best ? wOkSoft : wAmberSoft, borderRadius: BorderRadius.circular(999)),
              child: Text(e, textDirection: TextDirection.ltr, style: css(12, FontWeight.w800, best ? wOkText : wAmber)),
            ),
          ]),
        );
    final v = await webSheet(context,
        kind: SheetKind.question,
        title: 'يوجد بديل ينتهي أبكر',
        body: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          row('المختارة', p, alt.mine),
          row('البديل • المتوفر ${stockLabel(alt.p)}', alt.p, alt.theirs, best: true),
        ]),
        confirm: 'نعم، استبدل',
        cancel: 'كلا');
    return v == 'ok' ? intOf(alt.p['id']) : null;
  }

  /// sellpop.js spOpen for a new item: count, batches and the price.
  Future<void> _addWindow(Json p) async {
    final pid = intOf(p['id']);
    if (sgExpOnly(p, _app.today)) return _report(AddResult()..expiredOnly = true, pid);
    FocusManager.instance.primaryFocus?.unfocus();
    final had = _bill.items.any((i) => i.pid == pid);
    final result = await showGeneralDialog<_Split>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x9E0A1428),
      pageBuilder: (d, _, _) => _BatchWindow(cart: _cart, p: p, unit: sellDefUnit(p), lines: const [], add: true, opened: had ? null : () => _askAlt(p)),
    );
    if (result == null || !mounted) return;
    final other = result.switchTo;
    if (other != null) {
      final q = _app.product('$other');
      if (q != null) await _addWindow(q);
      return;
    }
    final n = _cart.addRows(pid, result.unit, result.rows, tidy(result.price));
    final r = _cart.offerLinked(pid, n, result.unit);
    _changed();
    await _report(r, pid, companionsFirst: true);
    if (!mounted) return;
    _changed();
    if (result.next) await _scan();
  }

  Future<void> _flushQty() async {
    if (_typed.isEmpty) return;
    final all = _typed.values.toList();
    _typed.clear();
    for (final t in all) {
      final r = _cart.setQty(t.pid, t.unit, t.v);
      if (!mounted) return;
      _changed();
      await _report(r, t.pid);
    }
    if (mounted) _changed();
  }

  /// «لم تجد المادة؟» (followups.js fmQuick).
  /// From the results it starts with what was searched; from the menu empty,
  /// as the web's fmQuick(null,'').
  Future<void> _missed([String? typed]) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final sent = await Navigator.push<bool>(context, PageRouteBuilder<bool>(pageBuilder: (c, _, _) => MissedPage(typed: typed ?? _q.text.trim(), actions: _pageActions(_app))));
    if (sent == null || !mounted) return;
    webToast(context, sent ? 'تم تسجيل الطلب' : 'حُفظ على هذا الهاتف فقط، ويُرفع مع التسجيل القادم');
  }

  /// The pencil of a card, and «المادة لم تُجرد بعد» (pos.js posStockOpen).
  Future<void> _stockWindow(int pid) async {
    if (_issuing || _app.product('$pid') == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await _flushQty();
    if (!mounted) return;
    final saved = await Navigator.push<StockSaved>(context, PageRouteBuilder<StockSaved>(pageBuilder: (c, _, _) => SaleStockPage(pid: pid, actions: _pageActions(_app))));
    if (saved == null || !mounted) return;
    _app.refresh();
    final results = _cart.reallocate(pid);
    _changed();
    for (final r in results) {
      await _report(r, pid);
      if (!mounted) return;
    }
    _changed();
    webToast(context, saved.sent ? 'تم تحديث المخزن' : 'حُفظ على الهاتف ويُرسل عند توفر الاتصال', ms: 1400);
  }

  /// pos2.js p2Scan: the camera stays open and adds item after item. A code
  /// typed there, read from a picture or left unregistered is handled after it.
  Future<void> _scan() async {
    if (_issuing) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _heldOpen = false);
    final code = await showSaleCamera(context, (code) async {
      final hit = _app.barcodes.find(code);
      if (hit == null || !mounted) return null;
      final id = jsStr(hit['id']);
      await _add(id);
      final p = _app.product(id) ?? hit;
      final price = floatOf(p['price']);
      return (name: str(p['name']), price: price > 0 ? '${money(price)} د.ع' : 'بلا سعر');
    });
    if (code == null || !mounted) return;
    final hit = _app.barcodes.find(code);
    if (hit != null) return _add(jsStr(hit['id']));
    // the web sounds no second time for what the camera hands back
    await _unknownCode(code, silent: true);
  }

  /// «بيع سريع» (web p2Open): the screen as freshly opened, the bill kept.
  Future<void> _quick() async {
    if (_issuing) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final paid = _edit == null ? '' : _bill.paid;
    _cart
      ..credit = paid.isNotEmpty
      ..zero = false
      ..paidNow = paid
      ..received = '';
    _paid.text = paid;
    _received.clear();
    _q.clear();
    setState(() {
      _done = null;
      _acc = null;
      _heldOpen = false;
    });
    unawaited(_loadNo());
    if (_auto && _edit == null && ScannerScreen.camera) await _scan();
  }

  /// Enter or a hardware scanner (pos2.js p2Enter): a registered barcode is
  /// added, an unregistered number of six digits or more asks what to do with
  /// it, anything else takes the first result, and nothing is said when none.
  Future<void> _enter(String text) async {
    final raw = text.trim();
    setState(() => _heldOpen = false);
    if (raw.isEmpty || _issuing) return;
    final code = cleanBarcode(raw);
    if (code.length >= 4 && RegExp(r'\d').hasMatch(code) && RegExp(r'^[0-9A-Za-z\-]+$').hasMatch(raw)) {
      final hit = _app.barcodes.find(code);
      if (hit != null) return _add(jsStr(hit['id']));
      if (RegExp(r'^\d{6,}$').hasMatch(code)) return _unknownCode(code);
    }
    final found = _app.search(raw);
    if (found.isNotEmpty) await _add(jsStr(found.first['id']));
  }

  /// data.js offerUnknownBarcode.
  Future<void> _unknownCode(String code, {bool silent = false}) async {
    if (!silent) beep(Beep.unknown);
    FocusManager.instance.primaryFocus?.unfocus();
    final mayAdd = _app.can('newItem');
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(code, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(14, FontWeight.w800, wSub, 24.5)),
      const SizedBox(height: 6),
      Text(mayAdd ? 'لا يوجد صنف بهذا الباركود. ماذا تريد؟' : 'لا يوجد صنف بهذا الباركود في المخزن.', style: css(14.4, FontWeight.w400, wSub, 25.2)),
    ]);
    if (!mayAdd) {
      await webSheet(context, kind: SheetKind.info, title: 'باركود غير مسجّل', body: body, confirm: 'حسناً');
      return;
    }
    final v = await webSheet(context,
        kind: SheetKind.question, title: 'باركود غير مسجّل', body: body, confirm: 'إضافته لمادة موجودة', confirmIcon: 'lu_link', deny: 'صنف جديد', denyIcon: 'lu_plus', cancel: 'إغلاق');
    if (!mounted || v == null) return;
    String? id;
    if (v == 'deny') {
      final made = await Navigator.push<int>(context, MaterialPageRoute<int>(builder: (_) => NewItemScreen(barcode: code)));
      id = made == null ? null : '$made';
    } else {
      id = await Navigator.push<String>(context, MaterialPageRoute<String>(builder: (_) => ScannerScreen(offerNew: true, attach: code)));
    }
    if (id != null && mounted) await _add(id);
  }

  // ---- discount ----
  void _setDiscount(num v, {bool percentToo = true}) {
    _cart.setDiscount(v);
    _discount.text = _bill.discount;
    if (percentToo) _syncPercent();
    setState(() {});
  }

  void _syncPercent() {
    final s = _bill.sub, d = _bill.disc;
    _percent.text = s > 0 && d > 0 ? '${tidy(jsRound(d / s * 1000) / 10)}' : '';
  }

  // ---- issuing ----
  Future<void> _issue({bool print = false}) async {
    if (_issuing) return;
    // no typing or hardware scanner into a bill that is being issued
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _issuing = true;
      _heldOpen = false;
    });
    try {
      await _flushQty();
      if (!mounted) return;
      await _issueChecked(print);
    } finally {
      if (mounted) setState(() => _issuing = false);
    }
  }

  Future<void> _refuse(String title, [String? text]) async {
    await webSheet(context, kind: SheetKind.warning, title: title, text: text, confirm: 'حسناً');
  }

  Future<bool> _ask(SheetKind kind, String title, String? text, String confirm, {Widget? body}) async =>
      await webSheet(context, kind: kind, title: title, text: text, body: body, confirm: confirm, cancel: 'رجوع') == 'ok';

  Future<void> _issueChecked(bool print) async {
    final app = _app, cart = _cart, bill = _bill, env = cart.env;
    if (bill.isEmpty) return webToast(context, 'أضف مادة أولاً', ms: 1500);
    final expired = cart.expiredLines();
    if (expired.isNotEmpty) {
      return _refuse('دفعة منتهية الصلاحية', 'لا يمكن بيع دفعة منتهية:\n${[for (final it in expired) '${it.name} (${expLabel(it.exp)})'].join('\n')}\nاحذف السطر أو غيّر الدفعة.');
    }
    // counted items beyond what is on the shelf
    final short = billPlan(bill, env).shortCounted;
    if (short.isNotEmpty) {
      String wanted(Json p) {
        final lines = bill.items.where((i) => i.pid == intOf(p['id']));
        final packs = lines.where((i) => unitOf(i, env) == 'pack').fold<num>(0, (s, i) => s + i.qty);
        final parts = lines.where((i) => unitOf(i, env) == 'part').fold<num>(0, (s, i) => s + i.qty);
        return [if (packs > 0) '${money(packs)} علبة', if (parts > 0) '${money(parts)} ${subTypeOf(p)}'].join(' + ');
      }

      final list = [for (final p in short) '${app.forms.dispName(p)}\nالمطلوب ${wanted(p)}، المتوفر ${stockLabel(p)}'].join('\n');
      if (!env.canOverSell) {
        return _refuse('لا يمكن البيع فوق المتوفر', '$list\nخفّض الكمية إلى المتوفر، أو اطلب من المدير.');
      }
      if (!await _ask(SheetKind.warning, 'تجاوز المخزون', 'الكميات التالية أكبر من المتوفر بعد الجرد:\n$list\nسيصبح رصيدها 0 ويُسجَّل التجاوز.', 'تجاوز وإصدار')) return;
    }
    if (!mounted) return;
    final limits = cart.limits();
    final d = bill.disc;
    if (!env.owner && d > limits.allow) {
      return _refuse(limits.allow > 0 ? 'الخصم يتجاوز الحد المسموح' : 'لا يُسمح بخصم على هذه المواد', limits.allow > 0 ? 'أعلى خصم مسموح ${money(limits.allow)} د.ع' : null);
    }
    if (env.owner && d > 0 && !limits.unknown && d > limits.allow) {
      if (!await _ask(SheetKind.danger, 'تحذير: بيع بخسارة', 'الخصم ${money(d)} د.ع أعلى من الحد الآمن ${money(limits.allow)} د.ع.\nهذه الفاتورة ستُباع بخسارة تقارب ${money(d - limits.allow)} د.ع.\nهل تريد إصدارها رغم ذلك؟', 'نعم، إصدار بخسارة')) return;
    }
    if (!mounted) return;
    final total = bill.total;
    bill.paid = '';
    final credit = cart.creditState();
    if (credit.src.isNotEmpty) {
      bill.paid = jsStr(credit.paid);
      final rest = total - credit.paid;
      final ink = css(14, FontWeight.w400, wSub, 24.5);
      if (!await _ask(SheetKind.warning, 'بيع آجل', null, 'متابعة',
          body: Text.rich(TextSpan(style: ink, children: [
            const TextSpan(text: 'المبلغ المدفوع: '),
            TextSpan(text: '${money(credit.paid)} د.ع', style: css(14, FontWeight.w700, wSub, 24.5)),
            const TextSpan(text: '\nالمتبقي غير المدفوع: '),
            TextSpan(text: '${money(rest)} د.ع', style: css(14, FontWeight.w700, wRed, 24.5)),
            const TextSpan(text: '\nسيُسجَّل المتبقي ديناً على الزبون، ويلزم إدخال اسمه.'),
          ])))) {
        return;
      }
    }
    if (!mounted) return;
    // credit or printing: the bill's data is shown first (web p2AskInfo)
    // on a credit sale the name is compulsory even if prefilled (web v1277)
    if ((print || credit.src.isNotEmpty) && !await _askInfo(credit.src.isNotEmpty)) return;
    if (!mounted) return;
    // the way of printing is chosen before anything is saved (web)
    String? mode;
    if (print) {
      mode = await webPrintModes(context);
      if (mode == null || !mounted) return;
    }
    bill
      ..to = _company.text.trim()
      ..customer = _customer.text.trim()
      ..doctor = fmtDoctor(_doctor.text)
      ..notes = _notesField.text.trim();
    try {
      final inv = await app.busy(() => app.issue(bill));
      if (!mounted) return;
      _reset();
      setState(() => _done = inv);
      unawaited(_loadNo());
      if (mode != null) unawaited(printInvoiceBy(context, inv, mode));
    } on Refused catch (e) {
      if (!mounted) return;
      if (e is SaleNotSynced) {
        setState(_reset);
        unawaited(_loadNo());
      }
      await _refuse(e.title, e.message);
    }
  }

  /// The full page of the web for «بيانات الفاتورة». False: given up.
  Future<bool> _askInfo(bool needCustomer, {bool edit = false}) async {
    final names = await _names();
    if (!mounted) return false;
    final r = await Navigator.push<bool>(context, PageRouteBuilder<bool>(
      pageBuilder: (c, _, _) => _InfoPage(
          actions: _pageActions(_app), edit: edit, needCustomer: needCustomer, today: _app.today, bill: _bill, names: names, company: _company, customer: _customer, doctor: _doctor, notes: _notesField),
    ));
    if (r != true) return false;
    await _remember(names);
    return true;
  }

  /// quickinv.js qiNames / qiRemember: the last 60 names typed on this phone.
  Future<Map<String, List<String>>> _names() async {
    try {
      final all = jsonDecode(await _app.pref('qi_names') ?? '{}') as Map;
      return {for (final e in all.entries) '${e.key}': [for (final v in e.value as List) '$v']};
    } catch (_) {
      return {};
    }
  }

  Future<void> _remember(Map<String, List<String>> all) async {
    for (final (k, c) in [('to', _company), ('customer', _customer), ('doctor', _doctor)]) {
      final v = c.text.trim();
      if (v.isEmpty) continue;
      all[k] = [v, ...?all[k]?.where((x) => x != v)].take(60).toList();
    }
    await _app.setPref('qi_names', jsonEncode(all));
  }

  // ---- saving an edit ----
  Future<void> _save({bool print = false}) async {
    if (_issuing) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _issuing = true);
    try {
      await _flushQty();
      if (!mounted) return;
      await _saveChecked(print);
    } on Refused catch (e) {
      if (!mounted) return;
      await appNotice(context, title: e.title, text: e.message);
      // what this screen shows is no longer the invoice
      if (mounted && e.message == invoiceChanged) _leave();
    } finally {
      if (mounted) setState(() => _issuing = false);
    }
  }

  void _leave() {
    setState(() => _leaving = true);
    Navigator.pop(context);
  }

  Future<void> _saveChecked(bool print) async {
    final app = _app, cart = _cart, bill = _bill, env = cart.env, opened = _edit!;
    // as the web: before printing, the data of the bill, then the way of printing
    String? mode;
    final newPaid = _editPaid();
    final needName = newPaid.isNotEmpty && _customer.text.trim().isEmpty;
    if ((print || needName) && (!await _askInfo(newPaid.isNotEmpty, edit: true) || !mounted)) return;
    if (print) {
      mode = await webPrintModes(context);
      if (mode == null || !mounted) return;
    }
    bill
      ..paid = newPaid
      ..to = _company.text.trim()
      ..customer = _customer.text.trim()
      ..doctor = _doctor.text.trim()
      ..notes = _notesField.text.trim();
    final change = app.previewEdit(opened, bill);
    final total = num0(change['total']), before = invTotalOf(opened);
    final paid = opened['paid'];
    final inFull = paid == null || paid == '';
    final back = (inFull ? before : floatOf(paid)) - total;
    final short = planEdit(opened, bill, env).shortCounted;
    final limits = cart.limits();
    final loss = env.owner && !limits.unknown && bill.disc > limits.allow && bill.disc != floatOf(opened['discount']);
    final text = [
      'الصافي: ${money(total)} د.ع',
      if (back > 0.004) 'أرجِع للزبون ${money(back)} د.ع (لا يُسجَّل تلقائياً)',
      if (inFull && total - before > 0.004) 'على الزبون مبلغ إضافي: ${money(total - before)} د.ع',
      opened['deducted'] == true ? 'سيُصحَّح المخزن بالفرق.' : 'هذه الفاتورة لم تُخصم من المخزن.',
      if (short.isNotEmpty) 'أكبر من المتوفر:\n${[for (final p in short) app.forms.dispName(p)].join('\n')}',
      if (loss) 'تحذير: الخصم أعلى من الحد الآمن',
    ].join('\n');
    if (!await appConfirm(context, title: 'حفظ تعديل الفاتورة؟', text: text, confirm: 'حفظ', cancel: 'رجوع') || !mounted) return;
    final saved = await app.busy(() => app.saveItemEdit(opened, bill));
    if (!mounted) return;
    if (saved) {
      _say('حُفظ تعديل الفاتورة');
      final inv = app.invoiceView.where((i) => i['id'] == opened['id']).firstOrNull;
      if (mode != null && inv != null) await printInvoiceBy(context, inv, mode);
    } else {
      await appNotice(context, title: 'لم يصل ردّ الخادم', text: 'سيتأكد التطبيق من حفظ التعديل ويخبرك. لا تُعِده الآن.');
    }
    if (mounted) _leave();
  }

  /// «إلغاء الفاتورة» while editing: the issued invoice itself is cancelled and
  /// its quantities return; leaving the edit is the back button.
  Future<void> _cancelInvoice() async {
    final app = _app, inv = _edit!;
    if (!await appConfirm(context, title: 'إلغاء الفاتورة ${str(inv['no'])}؟', text: inv['deducted'] == true ? 'ستُرجَع الكميات المخصومة إلى المخزن.' : 'لم تُخصم كميات بهذه الفاتورة.', confirm: 'نعم، ألغِ', cancel: 'رجوع') || !mounted) return;
    setState(() => _issuing = true);
    try {
      final message = await app.busy(() => app.cancelInvoice(str(inv['id'])));
      await app.invoices.reload();
      if (!mounted) return;
      _say(message);
      _leave();
    } on Refused catch (e) {
      if (mounted) await appNotice(context, title: 'لم تُلغَ الفاتورة', text: e.message);
    } finally {
      if (mounted) setState(() => _issuing = false);
    }
  }

  Future<void> _abandon() async {
    if (!await appConfirm(context, title: 'إلغاء التعديل؟', text: 'ستضيع التغييرات غير المحفوظة.', confirm: 'إلغاء التعديل', cancel: 'رجوع') || !mounted) return;
    _leave();
  }


  void _reset() {
    // counts typed on the cards of the bill that goes
    _typed.clear();
    for (final c in [_q, _discount, _percent, _paid, _received, _customer, _doctor, _notesField, _company]) {
      c.clear();
    }
    _acc = null;
    if (_edit == null) _cart.calc = _calcOn;
  }

  /// «إلغاء»: the current bill is emptied (asked first when it holds something).
  Future<void> _clear() async {
    if (!_bill.isEmpty &&
        await webSheet(context, kind: SheetKind.danger, title: 'إلغاء هذه الفاتورة؟', text: 'ستُمسح كل المواد والخصم من الفاتورة الحالية.', confirm: 'إلغاء الفاتورة', cancel: 'رجوع') != 'ok') {
      return;
    }
    if (!mounted) return;
    _cart.clear();
    _reset();
    setState(() {});
  }

  // ---- held bills (web p2Hold, p2Resume, p2HeldDrop) ----
  bool get _canHold => _edit == null && _done == null && !_bill.isEmpty;

  Future<void> _storeHeld() => _app.setPref('held_$_userKey', jsonEncode(_held));

  Map<String, dynamic> _snapshot() => {
        'id': 'h${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
        'tot': _bill.total,
        'items': [for (final it in _bill.items) it.toJson()],
        'discount': _bill.discount,
        'customer': _customer.text,
        'doctor': _doctor.text,
        'notes': _notesField.text,
        'company': _company.text,
        'zero': _cart.zero,
        'paid': _cart.paidNow,
        'received': _cart.received,
      };

  Future<void> _hold() async {
    await _flushQty();   // a quantity still in its field belongs to the parked bill
    if (!mounted || !_canHold) return;
    if (_held.length >= _heldMax) {
      await webSheet(context, kind: SheetKind.info, title: 'بلغت الحد الأقصى', text: 'يمكن تعليق $_heldMax فواتير فقط. أصدر إحداها أو احذفها أولاً.', confirm: 'حسناً');
      return;
    }
    _held = [..._held, _snapshot()];
    _cart.clear();
    _reset();
    setState(() => _heldOpen = false);
    await _storeHeld();
    if (mounted) webToast(context, 'عُلّقت الفاتورة', ms: 1400);
  }

  /// The held bill comes back; the current one, if any, takes its place.
  Future<void> _resume(Map<String, dynamic> h) async {
    final rest = [..._held];
    final at = rest.indexWhere((x) => x['id'] == h['id']);
    if (at < 0) return;
    // a quantity typed and not left yet belongs to the bill being parked
    await _flushQty();
    if (!mounted) return;
    if (_canHold) {
      rest[at] = _snapshot();
    } else {
      rest.removeAt(at);
    }
    _cart.clear();
    _reset();
    final b = _bill;
    b.items.addAll([for (final it in h['items'] as List) BillLine.fromJson(it as Map)]);
    b.discount = str(h['discount']);
    _customer.text = str(h['customer']);
    _doctor.text = str(h['doctor']);
    _notesField.text = str(h['notes']);
    _company.text = str(h['company']);
    _cart
      ..zero = h['zero'] == true
      ..paidNow = str(h['paid'])
      ..received = str(h['received']);
    _cart.credit = _cart.zero || _cart.paidNow.isNotEmpty;
    _paid.text = _cart.paidNow;
    _received.text = _cart.received;
    _discount.text = b.discount;
    _held = rest;
    _heldOpen = false;
    _changed();
    await _storeHeld();
  }

  Future<void> _drop(Map<String, dynamic> h) async {
    final n = (h['items'] as List).length;
    if (await webSheet(context, kind: SheetKind.danger, title: 'حذف الفاتورة المعلّقة؟', text: '$n مادة • ${money(num0(h['tot']))} د.ع — ستُمسح ولا تُسترجع.', confirm: 'حذف', cancel: 'رجوع') != 'ok') return;
    if (!mounted) return;
    setState(() {
      _held = [for (final x in _held) if (x['id'] != h['id']) x];
      if (_held.isEmpty) _heldOpen = false;
    });
    await _storeHeld();
  }

  Future<void> _toggleAuto() async {
    final on = !_auto;
    setState(() => _auto = on);
    await _app.setPref('p2AutoCam', on ? '1' : '0');
    if (mounted) webToast(context, on ? 'ستُفتح الكاميرا تلقائياً عند بدء البيع' : 'أُلغي فتح الكاميرا التلقائي', ms: 1800);
    if (on && mounted && _edit == null && ScannerScreen.camera) await _scan();
  }

  Future<void> _toggleCalc() async {
    final on = !_calcOn;
    setState(() {
      _calcOn = on;
      _cart.calc = on;
      _cart.received = '';
      _received.clear();
    });
    await _app.setPref('p2Calc', on ? '1' : '0');
  }

  /// sellpop.js spOpen(edit): the batches of one item of the bill.
  Future<void> _split(Group g) async {
    final cart = _cart;
    final p = _app.product('${g.pid}');
    if (p == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await showGeneralDialog<_Split>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x9E0A1428),
      pageBuilder: (d, _, _) => _BatchWindow(cart: cart, p: p, unit: g.unit, lines: [for (final l in g.lines) l]),
    );
    if (result == null || !mounted) return;
    cart.split(g.pid, result.unit, result.rows, price: result.price);
    _changed();
    // spCommit after an edit checks the item again, without companions
    await _report(AddResult()
      ..added = 1
      ..ok = true, g.pid);
  }

  // ---- header, menu ----
  void _open(Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));

  void _home() => unawaited(leaveToHome(Navigator.of(context)));

  void _notBuilt(String name) => _warn('«$name» لم تُبنَ بعد في التطبيق');

  void _menu() {
    final s = _app;
    final owner = s.isOwner;
    bool can(String p) => s.can(p);
    void go(Widget w) => _open(w);
    webMenu(context, [
      MenuItem('الرئيسية', 'hd_home', _home),
      if (can('sell')) MenuItem('الفواتير', 'hd_bill', () => go(const IssuedScreen())),
      if (can('stockView')) MenuItem('المخزن', 'hd_box', () => go(const StockScreen())),
      if (can('purchases')) MenuItem('الوارد', 'hd_cart', () => go(const PurchasesScreen())),
      if (can('catalog')) MenuItem('سجل الأدوية', 'hd_list', () => _notBuilt('سجل الأدوية')),
      if (can('sell')) MenuItem('بيع سريع', 'hd_flash', _quick),
      if (can('sell') || owner) MenuItem('تبادل واتساب', 'hd_share', () => _notBuilt('تبادل واتساب')),
      if (owner || can('invList')) MenuItem('الجرد', 'hd_inv', () => _notBuilt('الجرد')),
      if (can('stockEdit')) MenuItem('حاسبة الأسعار', 'hd_calc', () => showPriceCalc(context)),
      if (owner || can('doseCalc')) MenuItem('حاسبة الجرعات', 'hd_calc', () => _notBuilt('حاسبة الجرعات')),
      if (can('sell')) MenuItem('طلب غير متوفر', 'hd_search', () => _missed('')),
      if (owner) MenuItem('لوحة المبيعات', 'hd_bill', () => _notBuilt('لوحة المبيعات')),
      if (owner) MenuItem('الإعدادات', 'hd_gear', () => go(const SettingsScreen())),
      MenuItem('مركز المعلومات', 'hd_info', () => _notBuilt('مركز المعلومات')),
    ], onSignOut: () async {
      if (await webSheet(context, kind: SheetKind.danger, title: 'تسجيل الخروج؟', confirm: 'تسجيل الخروج', cancel: 'رجوع') != 'ok' || !mounted) return;
      if (await leaveToHome(Navigator.of(context))) await s.logout();
    });
  }

  Object? _alertsFor;
  int _alerts = 0;

  int _alertCount(AppState s) {
    final fixed = SaleScreen.alertsForTest;
    if (fixed != null) return fixed;
    final list = s.products;
    if (!identical(list, _alertsFor)) {
      _alertsFor = list;
      _alerts = s.kpis().alerts;
    }
    return _alerts;
  }

  /// The header buttons of a full page of the web: search, scan, bell, menu.
  List<Widget> _pageActions(AppState s) => [
        if (s.can('stockView')) ...[
          WebHeaderButton(icon: 'hd_search', label: 'بحث شامل', onTap: () => _notBuilt('البحث الشامل')),
          WebHeaderButton(icon: 'hd_scan', label: 'مسح باركود', onTap: () => _notBuilt('مسح الباركود من الترويسة')),
          WebHeaderButton(icon: 'hd_bell', label: 'التنبيهات', badge: _alertCount(s), onTap: () => _notBuilt('شاشة التنبيهات')),
        ],
        WebHeaderButton(icon: 'hd_more', label: 'القائمة', onTap: _menu),
      ];

  Widget _header(AppState s) => WebHeader(
        title: _edit == null ? 'شاشة البيع' : 'تعديل الفاتورة',
        icon: WebIc(_edit == null ? 'lu_shopping_cart' : 'lu_pencil', size: 20.16, color: wTitle),
        actions: [
          if (s.can('stockView')) WebHeaderButton(icon: 'hd_bell', label: 'التنبيهات', badge: _alertCount(s), onTap: () => _notBuilt('شاشة التنبيهات')),
          WebHeaderButton(icon: 'hd_more', label: 'القائمة', onTap: _menu),
        ],
        trailing: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Align(alignment: Alignment.topLeft, widthFactor: 1, child: Text(_done == null ? _no : str(_done!['no']), textDirection: TextDirection.ltr, maxLines: 1, style: cssRuqaa(12.8, wTitle, 19.2))),
        ),
      );

  // ---- hold bar ----
  bool get _holdVisible => _edit == null && _done == null && (_held.isNotEmpty || _canHold);

  Widget _holdBar() => Semantics(
        button: true,
        child: Box(
          key: const Key('hold-bar'),
          height: 32,
          color: wBg,
          alignment: null,
          onTap: () => setState(() => _heldOpen = !_heldOpen),
          child: DecoratedBox(
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: wLine))),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              RotatedBox(quarterTurns: _heldOpen ? 2 : 0, child: const WebIc('p2_down', size: 16)),
              const SizedBox(width: 6),
              if (_held.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  height: 18,
                  decoration: BoxDecoration(color: wGold, borderRadius: BorderRadius.circular(12)),
                  child: Center(widthFactor: 1, child: Text('${_held.length}', style: css(12, FontWeight.w800, wNavy, 18))),
                ),
                Text(' معلّقة', style: css(12, FontWeight.w800, wNavy, 18)),
              ] else
                Text('تعليق الفاتورة', style: css(12, FontWeight.w800, wNavy, 18)),
            ]),
          ),
        ),
      );

  Widget _heldList() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: Colors.white, border: const Border(bottom: BorderSide(color: wControl)), boxShadow: [cssShadow(const Color(0x1A0F1C38), 0, 6, 18)]),
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .5),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_canHold) Box(height: 48, color: Colors.white, radius: 12, border: wNavy, onTap: _hold, child: Text('تعليق الفاتورة', style: css(16, FontWeight.w800, wNavy, 24))),
            for (var i = 0; i < _held.length; i++)
              Padding(
                padding: EdgeInsets.only(top: i == 0 && !_canHold ? 0 : 6),
                child: Container(
                  height: 50,
                  decoration: BoxDecoration(color: wBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: wControl)),
                  child: Row(children: [
                    Expanded(
                      child: GestureDetector(
                        key: Key('held-$i'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _resume(_held[i]),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Text('معلّقة ${i + 1}', style: css(14, FontWeight.w700, Colors.black, 21)),
                            const SizedBox(height: 1),
                            Text('${(_held[i]['items'] as List).length} مادة • ${money(num0(_held[i]['tot']))}', style: css(12, FontWeight.w400, wMute, 18)),
                          ]),
                        ),
                      ),
                    ),
                    Box(width: 36, height: 48, label: 'حذف الفاتورة المعلّقة', onTap: () => _drop(_held[i]), child: const WebIc('lu_x', size: 16, color: wRed)),
                  ]),
                ),
              ),
          ]),
        ),
      );

  // ---- search bar and results ----
  Widget _searchBar() {
    Widget square({required String label, required String icon, required double size, required Color bg, Color? line, required Color ink, required double radius, required VoidCallback onTap}) =>
        Box(width: 48, height: 48, color: bg, radius: radius, border: line, borderWidth: 2, label: label, onTap: onTap, child: WebIc(icon, size: size, color: ink));
    final ltr = _q.text.isNotEmpty && !RegExp(r'[\u0600-\u06FF]').hasMatch(_q.text);
    return Container(
      color: wBarBg,
      height: 64,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Row(children: [
        Expanded(child: _field(_q, key: const Key('sale-search'), hint: 'باركود أو اسم', ltr: ltr, padding: 14, onChanged: (_) => setState(() => _heldOpen = false), onSubmitted: _enter)),
        const SizedBox(width: 8),
        square(label: 'معاينة الفاتورة', icon: 'p2_eye', size: 22, bg: Colors.white, line: wControl, ink: wNavy, radius: 12, onTap: _peek),
        const SizedBox(width: 8),
        square(label: 'فتح الكاميرا تلقائياً', icon: 'p2_auto', size: 22, bg: _auto ? wNavy : Colors.white, line: _auto ? wNavy : wSoftLine, ink: _auto ? Colors.white : wMute, radius: 14, onTap: _toggleAuto),
        const SizedBox(width: 8),
        square(label: 'مسح باركود', icon: 'p2_cam', size: 24, bg: wNavy, ink: Colors.white, radius: 14, onTap: _scan),
      ]),
    );
  }

  /// The web's input: 48 high, 2px border, 12 radius.
  Widget _field(TextEditingController c,
      {Key? key, String? hint, bool ltr = false, double padding = 12, TextAlign? align, TextInputType? keyboard, ValueChanged<String>? onChanged, ValueChanged<String>? onSubmitted, double hintSize = 16}) {
    OutlineInputBorder line(Color color) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: color, width: 2));
    return SizedBox(
      key: key,
      height: 48,
      child: TextField(
        controller: c,
        keyboardType: keyboard,
        textDirection: ltr ? TextDirection.ltr : null,
        textAlign: align ?? TextAlign.start,
        textAlignVertical: TextAlignVertical.center,
        expands: true,
        maxLines: null,
        minLines: null,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: onSubmitted == null ? TextInputAction.done : TextInputAction.search,
        style: css(16, FontWeight.w400, Colors.black),
        contextMenuBuilder: arabicMenu,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          hintText: hint,
          hintMaxLines: 1,
          hintStyle: css(hintSize, FontWeight.w400, const Color(0xFF757575)),
          filled: true,
          fillColor: Colors.white,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: padding),
          enabledBorder: line(wControl),
          focusedBorder: line(wNavy),
        ),
      ),
    );
  }

  Widget _results(AppState s) {
    final found = s.search(_q.text.trim()).take(8).toList();
    final miss = Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 2),
      child: GestureDetector(
        key: const Key('miss-link'),
        onTap: _missed,
        child: CustomPaint(
          foregroundPainter: const _Dashed(),
          child: SizedBox(height: 39.5, child: Center(child: Text('لم تجد المادة؟ سجّل أنها مطلوبة وغير متوفرة', maxLines: 1, style: css(13, FontWeight.w400, wSec, 19.5)))),
        ),
      ),
    );
    return Container(
      constraints: const BoxConstraints(maxHeight: 320),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: wSoftLine), boxShadow: [cssShadow(const Color(0x240F1C38), 0, 6, 18)]),
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.all(1),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (found.isEmpty) SizedBox(height: 56, child: Center(child: Text('لا توجد نتائج', style: css(16, FontWeight.w400, wMute, 24)))),
          for (final p in found) _result(s, p),
          miss,
        ]),
      ),
    );
  }

  Widget _result(AppState s, Json p) {
    final dates = [for (final b in getBatches(p)) if (truthy(b['e']) && !billExpired(b['e'], s.today)) str(b['e'])]..sort();
    final price = floatOf(p['price']);
    final here = isInStock(p);
    final parts = s.forms.dispName(p).split(' | ');
    return InkWell(
      key: Key('result-${p['id']}'),
      onTap: () => _add(jsStr(p['id'])),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF2F6)))),
        child: Row(children: [
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                for (var i = 0; i < parts.length; i++) ...[
                  if (i > 0) TextSpan(text: ' | ', style: css(16, FontWeight.w700, wMute, 19)),
                  TextSpan(text: parts[i]),
                ],
              ]),
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.left,
              style: css(16, FontWeight.w800, Colors.black, 19),
            ),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(price > 0 ? '${money(price)} د.ع' : 'بلا سعر', style: css(15.2, FontWeight.w700, wNavy, 18)),
            const SizedBox(height: 2),
            Text(here ? 'المتوفر ${stockLabel(p)}' : 'غير متوفر', style: css(12.48, here ? FontWeight.w400 : FontWeight.w700, here ? wSec : wRed, 14)),
            if (dates.isNotEmpty) ...[const SizedBox(height: 2), Text('ينتهي ${expLabel(dates.first)}', style: css(12.48, FontWeight.w400, wSec, 14))],
          ]),
        ]),
      ),
    );
  }

  // ---- cards ----
  Widget _card(AppState s, Group g) {
    final cart = _cart;
    final p = s.product('${g.pid}');
    final unit = p != null && hasRetail(p) && !sellLocked(p);
    final batches = p == null ? const <({String e, num pr, int av})>[] : cart.batchesFor(p, g.unit);
    final prices = {for (final l in g.lines) l.price};
    final canStock = s.isOwner || s.can('stockEdit') || s.can('invList');
    final showStock = canStock || s.can('stockView');
    Future<void> act(AddResult? r) async {
      _changed();
      await _report(r, g.pid);
      if (mounted) _changed();
    }

    final qtyKey = '${g.pid}-${g.unit}';
    final qty = _qty.putIfAbsent(qtyKey, TextEditingController.new);
    final shown = money(g.qty).replaceAll(',', '');
    if (!_typed.containsKey(qtyKey) && qty.text != shown) qty.text = shown;

    Widget step(String icon, String label, int d) => Box(width: 44, height: 48, color: wNavy, radius: 12, label: label, onTap: () => act(cart.step(g.pid, g.unit, d)), child: Text(icon, style: css(27.2, FontWeight.w400, Colors.white, 27.2)));
    Widget unitButton(String u, String label) => GestureDetector(
          onTap: g.unit == u ? null : () => act(cart.setUnit(g.pid, g.unit, u)),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            color: g.unit == u ? wNavy : Colors.white,
            child: Center(widthFactor: 1, child: Text(label, style: css(13.3333, FontWeight.w400, g.unit == u ? Colors.white : wNavy))),
          ),
        );

    return Container(
      key: Key('line-${g.pid}-${g.unit}'),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(const Color(0x1A0F1C38), 0, 1, 4)]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // name (left to right, wraps) and ✕ on its left
        Row(textDirection: TextDirection.ltr, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Box(
            width: 40,
            height: 40,
            color: wRedSoft,
            radius: 10,
            label: 'حذف المادة',
            onTap: () async {
              if (await webSheet(context, kind: SheetKind.danger, title: 'حذف هذه المادة من الفاتورة؟', text: g.lines.first.name, confirm: 'حذف', cancel: 'رجوع') != 'ok' || !mounted) return;
              cart.remove(g.pid, g.unit);
              _changed();
            },
            child: const WebIc('lu_x', size: 19.19, color: wRed),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(g.lines.first.name, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(16.8, FontWeight.w700, wText, 25.2))),
        ]),
        if (p != null && showStock)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: GestureDetector(
              key: Key('stock-${g.pid}'),
              behavior: HitTestBehavior.opaque,
              onTap: canStock ? () => _stockWindow(g.pid) : null,
              child: SizedBox(
                height: 18.52,
                child: Row(children: [
                  const Padding(padding: EdgeInsets.symmetric(horizontal: .96), child: WebIc('lu_package', size: 14.39, color: wMute)),
                  Text(' بالمخزن: ', style: css(12, FontWeight.w400, wMute, 18)),
                  Flexible(child: Text(stockLabel(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w700, wNavy, 18))),
                  if (setupSkip(p, cart.env)) Text(' (غير مجرودة)', style: css(12, FontWeight.w400, const Color(0xFFB45309), 18)),
                  if (canStock) ...[Text(' ', style: css(12, FontWeight.w400, wMute, 18)), const Padding(padding: EdgeInsets.symmetric(horizontal: .96), child: WebIc('lu_pencil', size: 14.39, color: wMute))],
                ]),
              ),
            ),
          ),
        // off unless the manager asks for it on the web (scanner.js posCount)
        if (p != null && canStock && truthy(s.scan['posCount']) && setupSkip(p, cart.env))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Box(
              key: Key('count-${g.pid}'),
              height: 44,
              color: wAmberSoft,
              radius: 12,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              onTap: () => _stockWindow(g.pid),
              child: Row(children: [
                const Padding(padding: EdgeInsets.symmetric(horizontal: .96), child: WebIc('lu_triangle_alert', size: 16, color: wAmber)),
                Expanded(child: Text(' المادة لم تُجرد بعد — اضغط لإدخال العدد والسعر', maxLines: 2, style: css(13.3333, FontWeight.w400, wAmber, 20))),
              ]),
            ),
          ),
        if (p != null)
          for (var i = 0; i < g.lines.length; i++) _batchRow(s, g, i, batches),
        const SizedBox(height: 6),
        LayoutBuilder(builder: (context, box) {
          final price = prices.length == 1 && prices.first != 0 ? '${money(prices.first)} ×' : null;
          final controls = <Widget>[
            if (unit) ...[
              Container(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: wNavy, width: 2)),
                child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Row(mainAxisSize: MainAxisSize.min, children: [unitButton('pack', 'علبة'), unitButton('part', subTypeOf(p))])),
              ),
              const SizedBox(width: 10),
            ],
            step('−', 'إنقاص', -1),
            const SizedBox(width: 6),
            SizedBox(
              width: 64,
              child: Focus(
                onFocusChange: (on) {
                  if (!on && mounted) unawaited(_flushQty());
                },
                child: _field(qty, key: Key('qty-${g.pid}'), padding: 4, align: TextAlign.center, keyboard: TextInputType.number, onChanged: (v) {
                  if (v == shown) {
                    _typed.remove(qtyKey);
                  } else {
                    _typed[qtyKey] = (pid: g.pid, unit: g.unit, v: v);
                  }
                }, onSubmitted: (_) => unawaited(_flushQty())),
              ),
            ),
            const SizedBox(width: 6),
            step('+', 'زيادة', 1),
          ];
          final sum = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            if (price != null) Text(price, maxLines: 1, style: css(12, FontWeight.w400, wMute, 18)),
            Text(money(g.total), maxLines: 1, style: css(20, FontWeight.w700, wNavy, 30)),
          ]);
          double wide(String t, TextStyle st) => (TextPainter(text: TextSpan(text: t, style: st), textDirection: TextDirection.rtl, maxLines: 1)..layout()).width;
          final unitWidth = unit ? 4 + 56 + wide('علبة', css(13.3333, FontWeight.w400, wNavy)) + wide(subTypeOf(p), css(13.3333, FontWeight.w400, wNavy)) + 10 : 0.0;
          final sumWidth = max(wide(money(g.total), css(20, FontWeight.w700, wNavy, 30)), price == null ? 0.0 : wide(price, css(12, FontWeight.w400, wMute, 18)));
          // unit, stepper (164) and sum on one line, with 10 between them
          if (unitWidth + 164 + 10 + sumWidth <= box.maxWidth) {
            return SizedBox(height: 48, child: Row(children: [...controls, const SizedBox(width: 10), Expanded(child: Align(alignment: Alignment.centerLeft, child: sum))]));
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(height: 48, child: Row(children: controls)),
            const SizedBox(height: 10),
            SizedBox(height: 48, child: Align(alignment: Alignment.centerLeft, child: sum)),
          ]);
        }),
      ]),
    );
  }

  Widget _batchRow(AppState s, Group g, int i, List<({String e, num pr, int av})> batches) {
    final it = g.lines[i];
    final at = batches.indexWhere((b) => b.e == it.exp && b.pr == it.bpr);
    final days = it.exp.isEmpty ? null : expiryDaysOf(it.exp, s.today);
    final (bg, ink) = days == null ? (wLine, wLabel) : (days <= 0 ? (wRedSoft, wRed) : (days <= 90 ? (wAmberSoft, wAmber) : (wOkSoft, wOkText)));
    final warn = days != null && days <= 90;
    final arrows = batches.length > 1 && at >= 0;
    void move(int d) {
      if (_cart.batchStep(g.pid, g.unit, i, d)) {
        beep(Beep.ok);
      } else {
        _warn('لا يوجد متاح في هذه الدفعة');
      }
      _changed();
    }

    Widget arrow(String icon, String label, bool on, int d) => Box(width: 40, height: 40, color: on ? wNavy : wSoftLine, radius: 10, label: label, onTap: on ? () => move(d) : null, child: WebIc(icon, size: 20, color: on ? Colors.white : const Color(0xFF94A3B8)));
    Widget icon(String n) => Padding(padding: const EdgeInsets.symmetric(horizontal: 1.408), child: WebIc(n, size: 18, color: ink));

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        if (arrows) ...[arrow('lu_chevron_right', 'الدفعة السابقة', at > 0, -1), const SizedBox(width: 6)],
        Expanded(
          child: GestureDetector(
            key: Key('batch-${g.pid}-$i'),
            onTap: () => _split(g),
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (warn) ...[icon('lu_triangle_alert'), const SizedBox(width: 6)],
                  Text(expLabel(it.exp), style: css(18.4, FontWeight.w800, ink, 23, .2)),
                  const SizedBox(width: 6),
                  Opacity(opacity: .85, child: Text(g.lines.length == 1 && at >= 0 ? 'متاح ${batches[at].av}' : '× ${money(it.qty)}', style: css(13.6, FontWeight.w700, ink, 17))),
                  const SizedBox(width: 6),
                  icon('lu_pencil'),
                ]),
              ),
            ),
          ),
        ),
        if (arrows) ...[const SizedBox(width: 6), arrow('lu_chevron_left', 'الدفعة التالية', at < batches.length - 1, 1)],
      ]),
    );
  }

  /// A line typed by hand on the web: shown, kept as it is.
  Widget _fixedCard(Map line) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(const Color(0x1A0F1C38), 0, 1, 4)]),
        child: Row(children: [
          Expanded(child: Text(str(line['name']), maxLines: 2, overflow: TextOverflow.ellipsis, style: css(16.8, FontWeight.w700, wText, 25.2))),
          const SizedBox(width: 8),
          Text('${money(num0(line['qty']))} × ${money(num0(line['price']))}', style: css(12, FontWeight.w400, wMute, 18)),
        ]),
      );

  /// pos2.js p2EditFold: the data of an issued invoice, folded under the items.
  bool _fold = false;
  Widget _editBox() {
    final inv = _edit!;
    Widget labelled(String label, Widget field) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(label, maxLines: 1, style: css(13.12, FontWeight.w800, wLabel, 19.68)),
            const SizedBox(height: 4),
            field,
          ]),
        );
    final sm = [for (final c in [_customer, _company, _doctor]) if (c.text.trim().isNotEmpty) c.text.trim()].join(' · ');
    final date = str(inv['date']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      GestureDetector(
        key: const Key('edit-fold'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _fold = !_fold),
        child: CustomPaint(
          foregroundPainter: const _Dashed(color: Color(0xFF94A3B8)),
          child: SizedBox(
            height: 44,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 1.067), child: WebIc(_fold ? 'lu_chevron_up' : 'lu_chevron_down', size: 13.33, color: const Color(0xFF475569))),
              Text(_fold ? ' إخفاء بيانات الفاتورة' : ' بيانات الفاتورة', style: css(13.33, FontWeight.w400, const Color(0xFF475569))),
            ]),
          ),
        ),
      ),
      if (!_fold)
        Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 0), child: Text(sm.isEmpty ? 'لا توجد بيانات' : sm, style: css(13.12, FontWeight.w700, const Color(0xFF5B6B82), 19.68)))
      else ...[
        const SizedBox(height: 8),
        labelled('إلى شركة', _field(_company, key: const Key('edit-to'), hint: 'اختياري')),
        labelled('اسم الزبون', _field(_customer, key: const Key('edit-customer'), hint: 'اختياري')),
        labelled('اسم الطبيب المعالج', _field(_doctor, key: const Key('edit-doctor'), hint: 'اختياري')),
        labelled('التاريخ (ثابت)', Container(height: 48, padding: const EdgeInsets.symmetric(horizontal: 12), decoration: BoxDecoration(color: const Color(0x4DEFEFEF), borderRadius: BorderRadius.circular(12), border: Border.all(color: wControl, width: 2)), child: Row(textDirection: TextDirection.ltr, children: [Text(webDate(date), textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, const Color(0xFF545454))), const Spacer(), Opacity(opacity: .4, child: SvgPicture.string(_calendarSvg, width: 16, height: 16))]))),
        labelled('ملاحظات', _field(_notesField, key: const Key('edit-notes'))),
      ],
    ]);
  }

  // ---- the eye: the receipt as it would look, to check only ----
  Future<void> _peek() async {
    await _flushQty();
    if (!mounted) return;
    if (_bill.isEmpty) return webToast(context, 'أضف مادة أولاً', ms: 1500);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _heldOpen = false);
    final app = _app, bill = _bill;
    final draft = <String, dynamic>{
      'no': _no,
      'date': dateIso(app.today),
      'items': [for (final it in bill.items) it.toJson()],
      'sub': tidy(bill.sub),
      'discount': bill.discount,
      'total': tidy(bill.total),
      'customer': _customer.text.trim(),
      'doctor': fmtDoctor(_doctor.text),
      'notes': _notesField.text.trim(),
    };
    final settings = await app.printSettings();
    if (!mounted) return;
    Rendered? shown;
    await Navigator.push(context, PageRouteBuilder<void>(
      pageBuilder: (c, _, _) => _Peek(
        a4: settings.a4,
        width: settings.width,
        load: () async {
          final r = shown = await renderInvoice(draft, app.invMeta, (id) => app.product('$id'), a4: settings.a4, width: settings.width, now: app.today, signature: app.signature, stamp: app.stamp);
          return [for (final p in r.preview) await p.image()];
        },
        share: () async {
          final r = shown;
          if (r == null) return;
          final path = await app.printer.write(_no.isEmpty ? 'invoice' : _no, await r.pdf());
          await app.printer.share(path, 'معاينة الفاتورة');
        },
      ),
    ));
  }

  bool _mayCancel(AppState s, Json inv) {
    final r = s.role;
    return r != null && s.sellingOn && (r.owner || (r.can('cancelOwn') && inv['byUid'] == r.uid)) && !s.outbox.hasOpFor(str(inv['id']));
  }

  // ---- the bottom: total, section, buttons ----
  Widget _sumBar() {
    final bill = _bill;
    final n = groupsOf(bill, _cart.env).length + (_edit == null ? 0 : fixedLines(_edit!).length);
    return Container(
      height: 58.8,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(color: wNavy, border: const Border(top: BorderSide(color: wGoldLine, width: 2)), boxShadow: [cssShadow(const Color(0x2E0F1C38), 0, -6, 14)]),
      child: Row(children: [
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text('الصافي ', style: css(16.8, FontWeight.w800, Colors.white, 25.2)),
            const SizedBox(width: 6),
            Flexible(child: Text('$n مواد${bill.disc > 0 ? ' · الخصم ${money(bill.disc)} د.ع' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12.48, FontWeight.w700, wTitle, 18.72))),
          ]),
        ),
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(money(bill.total), key: const Key('total'), maxLines: 1, style: css(27.2, FontWeight.w800, wGoldLine, 40.8, .3)),
          Text(' ', style: css(27.2, FontWeight.w800, wGoldLine, 40.8, .3)),
          Text('د.ع', style: css(12.8, FontWeight.w800, const Color(0xFFF5D98A), 19.2, .3)),
        ]),
      ]),
    );
  }

  Widget _sheet() {
    final children = switch (_acc) { 'disc' => _discSection(), 'cr' => _creditSection(), _ => _calcSection() };
    return Container(
      key: const Key('section'),
      constraints: BoxConstraints(maxHeight: max(120, min(MediaQuery.sizeOf(context).height * .52, MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom - 330))),
      decoration: BoxDecoration(color: Colors.white, boxShadow: [cssShadow(const Color(0x2E0F1C38), 0, -8, 24)]),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
  }

  List<Widget> _discSection() {
    final cart = _cart, bill = _bill;
    final sub = bill.sub, disc = bill.disc, limits = cart.limits();
    final owner = cart.env.owner;
    final chips = <(String, String, int)>[
      ('0', '0٪', 0),
      for (final k in [5, 10, 15, 20]) ('$k', '$k٪', cart.discForPct(sub, k)),
      if (cart.costChip) ('cost', 'سعر الكلفة', cart.discForCost(sub)),
    ];
    Widget chip(String k, String label, int d) {
      final enabled = k == '0' || (d > 0 && (owner || d <= limits.allow));
      final on = k == '0' ? disc == 0 : d > 0 && disc == d;
      final (bg, line, ink) = k == '0'
          ? (on ? (const Color(0xFF991B1B), const Color(0xFFFECACA), Colors.white) : (wRedSoft, const Color(0xFFFECACA), const Color(0xFF991B1B)))
          : on
              ? (k == 'cost' ? (wAmber, wAmber, Colors.white) : (wNavy, wNavy, Colors.white))
              : (k == 'cost' ? (wAmberSoft, const Color(0xFFFDE68A), wAmber) : (const Color(0xFFF8FAFC), wSoftLine, wNavy));
      return Opacity(
        opacity: enabled ? 1 : .35,
        child: Box(height: 40, color: bg, radius: 99, border: line, onTap: enabled ? () => _setDiscount(d) : null, child: Text(label, maxLines: 1, style: css(k == 'cost' ? 12.8 : 14.08, FontWeight.w400, ink))),
      );
    }

    Widget labelled(String label, Widget field) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(label, maxLines: 1, style: css(12.48, FontWeight.w800, wLabel, 18.72)),
            const SizedBox(height: 3),
            field,
          ]),
        );
    final pct = sub > 0 ? (limits.allow / sub * 1000).floor() / 10 : 0;
    return [
      Padding(padding: const EdgeInsets.only(bottom: 12), child: Text('الخصم', style: css(13.6, FontWeight.w800, wSec, 20.4))),
      Row(children: [
        labelled('نسبة الخصم ٪', _field(_percent, key: const Key('percent'), ltr: true, padding: 10, align: TextAlign.right, keyboard: TextInputType.number, onChanged: (v) => _setDiscount(cart.discForPct(bill.sub, floatOf(v)), percentToo: false))),
        const SizedBox(width: 8),
        labelled('مبلغ الخصم (د.ع)', _field(_discount, key: const Key('discount'), ltr: true, padding: 10, align: TextAlign.right, keyboard: TextInputType.number, onChanged: (v) {
          cart.setDiscount(max<num>(0, floatOf(v)));
          _syncPercent();
          setState(() {});
        })),
      ]),
      const SizedBox(height: 20),
      Row(children: [
        for (var i = 0; i < chips.length; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Expanded(flex: chips[i].$1 == 'cost' ? 877 : 541, child: chip(chips[i].$1, chips[i].$2, chips[i].$3)),
        ],
      ]),
      const SizedBox(height: 18),
      if (cart.discountShown) ...[
        Box(
          height: 44,
          color: const Color(0xFFE0F2FE),
          radius: 10,
          onTap: () => _setDiscount(cart.discForMax(bill.sub, limits.allow)),
          child: Text(limits.unknown && owner ? 'أعلى خصم غير محسوب لبعض المواد (لا كلفة)' : 'أعلى خصم بدون خسارة: ${tidy(pct)}٪ (${money(limits.allow)} د.ع)', maxLines: 1, style: css(13.3333, FontWeight.w400, const Color(0xFF075985))),
        ),
        const SizedBox(height: 12),
      ],
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 16.89),
        child: disc > 0
            ? Text(disc > limits.allow && !(owner && limits.unknown) ? (owner ? '🔴 خسارة: الخصم أعلى من الحد الآمن' : '🔴 يتجاوز الحد المسموح') : '🟢 خصم آمن',
                style: css(14.08, FontWeight.w800, disc > limits.allow && !(owner && limits.unknown) ? wRed : wGreen))
            : null,
      ),
    ];
  }

  List<Widget> _creditSection() {
    final cart = _cart;
    final total = _bill.total;
    final state = cart.creditState();
    final paid = floatOf(_paid.text);
    final info = state.src.isNotEmpty
        ? 'المتبقي آجل: ${money(total - state.paid)} د.ع${state.src == 'calc' ? ' (من المبلغ المستلم في الحاسبة)' : ''}'
        : (_paid.text.isNotEmpty && paid >= total ? 'المبلغ المدفوع يغطي الصافي كاملاً، فلا يُعدّ البيع آجلاً' : '');
    return [
      Padding(padding: const EdgeInsets.only(bottom: 18), child: Text('بيع آجل', style: css(13.6, FontWeight.w800, wSec, 20.4))),
      Box(
        key: const Key('credit-zero'),
        height: 44,
        color: cart.zero ? wNavy : Colors.white,
        radius: 12,
        border: cart.zero ? wNavy : const Color(0xFFD8DEE9),
        onTap: () => setState(() {
          cart.zero = !cart.zero;
          if (cart.zero) {
            cart.paidNow = '';
            _paid.clear();
          }
          cart.credit = cart.zero || cart.paidNow.isNotEmpty;
        }),
        child: Text('لم يُدفع شيء (كامل المبلغ آجل)', style: css(15.2, FontWeight.w800, cart.zero ? Colors.white : wNavy, 22.8)),
      ),
      const SizedBox(height: 22),
      Text('المبلغ المدفوع (د.ع)', style: css(12.8, FontWeight.w800, wLabel, 19.2)),
      const SizedBox(height: 8),
      _field(_paid, key: const Key('paid'), hint: 'اتركه فارغاً إن لم يكن البيع آجلاً', keyboard: TextInputType.number, onChanged: (v) => setState(() {
            cart.paidNow = v;
            if (v.isNotEmpty) cart.zero = false;
            cart.credit = cart.zero || v.isNotEmpty;
          })),
      const SizedBox(height: 12),
      ConstrainedBox(constraints: const BoxConstraints(minHeight: 6), child: info.isEmpty ? null : Text(info, style: css(13, FontWeight.w800, wAmber))),
    ];
  }

  List<Widget> _calcSection() {
    final cart = _cart;
    final net = _bill.total;
    void receive(String v) => setState(() {
          cart.received = v;
          _received.text = v;
        });
    final r = double.tryParse(cart.received.trim());
    final (label, value, bg, ink) = r == null || r < 0
        ? ('الباقي للزبون', '—', wBg, wMute)
        : r >= net
            ? ('الباقي للزبون', '${money(r - net)} د.ع', wOkSoft, wGreen)
            : ('ناقص', '${money(net - r)} د.ع', wRedSoft, wRed);
    Widget note(int n) => Box(
          height: 56,
          color: Colors.white,
          radius: 12,
          border: const Color(0xFFD5DBE6),
          label: money(n),
          onTap: () => receive(jsStr(tidy((double.tryParse(cart.received) ?? 0) + n))),
          child: ClipRRect(borderRadius: BorderRadius.circular(11), child: Image.asset('assets/notes/n$n.jpg', width: double.infinity, height: 54, fit: BoxFit.cover, filterQuality: FilterQuality.medium)),
        );
    Widget act(String text, Color fill, Color color, VoidCallback onTap) => Align(alignment: Alignment.topCenter, child: Box(height: 48, color: fill, radius: 12, onTap: onTap, child: Text(text, style: css(16, FontWeight.w400, color))));
    final cells = <Widget>[for (final n in _notes) note(n), act('مطابق', wOkSoft, wOkText, () => receive(jsStr(tidy(jsRound(net))))), act('مسح', wRedSoft, wRed, () => receive(''))];
    return [
      SizedBox(
        height: 32,
        child: Row(children: [
          Expanded(child: Text('حاسبة الباقي (بيع نقدي)', style: css(13.6, FontWeight.w800, wSec, 20.4))),
          WebSwitch(key: const Key('calc-switch'), on: _calcOn, onTap: _toggleCalc),
        ]),
      ),
      if (_calcOn) ...[
        const SizedBox(height: 12),
        Text('المبلغ المستلم (د.ع)', style: css(12.8, FontWeight.w800, wLabel, 19.2)),
        const SizedBox(height: 8),
        _field(_received, key: const Key('received'), keyboard: TextInputType.number, onChanged: (v) => setState(() => cart.received = v)),
        const SizedBox(height: 12),
        for (var row = 0; row < 3; row++)
          Padding(
            padding: EdgeInsets.only(top: row == 0 ? 0 : 6),
            child: SizedBox(
              height: 56,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (var i = 0; i < 3; i++) ...[if (i > 0) const SizedBox(width: 6), Expanded(child: cells[row * 3 + i])],
              ]),
            ),
          ),
        const SizedBox(height: 14),
        Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            Row(children: [
              Expanded(child: Text(label, style: css(16, FontWeight.w800, ink, 24))),
              Text(value, style: css(24, FontWeight.w800, ink, 36)),
            ]),
            if (label == 'ناقص') Text('سيُسجَّل المتبقي آجلاً عند الإصدار.', style: css(13, FontWeight.w700, ink)),
          ]),
        ),
      ],
    ];
  }

  Widget _actions(AppState s) {
    final cart = _cart, bill = _bill;
    final edit = _edit;
    Widget big(String label, Color bg, Color ink, VoidCallback? onTap, {Key? key, Color? line, int lines = 1}) => Opacity(
          opacity: onTap == null || _issuing ? .55 : 1,
          child: Box(key: key, height: 56, color: bg, radius: 16, border: line, onTap: onTap, child: Text(label, maxLines: lines, softWrap: lines > 1, textAlign: TextAlign.center, overflow: TextOverflow.fade, style: css(18.4, FontWeight.w800, ink, lines == 1 ? null : 22))),
        );
    final canIssue = s.sellingOn && s.canSell && !_issuing;
    final rnd = cart.roundEligible().isNotEmpty;
    final pills = <Widget>[
      _pill('خصم', on: _acc == 'disc', badge: bill.disc > 0 ? money(bill.disc) : null, onTap: () => _toggle('disc')),
      if (rnd) _pill(cart.roundActive ? 'إلغاء التسوية' : 'تسوية السعر', settled: cart.roundActive, onTap: () {
        cart.roundToggle();
        _discount.text = bill.discount;
        _changed();
      }),
      _pill('بيع آجل', on: _acc == 'cr', badge: cart.creditState().src.isNotEmpty ? '' : null, onTap: () => _toggle('cr')),
      _pill('حاسبة الباقي', on: _acc == 'calc', badge: _calcOn ? '' : null, onTap: () => _toggle('calc')),
    ];
    return Container(
      padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(color: Colors.white, border: const Border(top: BorderSide(color: wLine)), boxShadow: [cssShadow(const Color(0x140F1C38), 0, -4, 14)]),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [for (var i = 0; i < pills.length; i++) ...[if (i > 0) const SizedBox(width: 5), Expanded(child: pills[i])]]),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (c, box) {
          // flex: 1 for print, .8 for issue, .55 (and its border) for cancel
          final go = (box.maxWidth - 16 - 2) / 2.35;
          return Row(
              children: edit == null
                  ? [
                      SizedBox(width: go * .8, child: big('إصدار', wLine, wNavy, canIssue ? () => _issue() : null, key: const Key('issue'))),
                      const SizedBox(width: 8),
                      SizedBox(width: go, child: big('إصدار وطباعة', wGreen, Colors.white, canIssue ? () => _issue(print: true) : null, key: const Key('issue-print'))),
                      const SizedBox(width: 8),
                      SizedBox(width: go * .55 + 2, child: big('إلغاء', Colors.white, wRed, _issuing ? null : _clear, key: const Key('cancel-sale'), line: const Color(0xFFFECACA))),
                    ]
                  : [
                      // .p2-btns while editing: the same three places
                      SizedBox(width: go * .8, child: big('حفظ التعديل', wLine, wNavy, s.ready && s.mayEdit(edit) && !_issuing ? () => _save() : null, key: const Key('save-edit'))),
                      const SizedBox(width: 8),
                      SizedBox(width: go, child: big('حفظ وطباعة', wGreen, Colors.white, s.ready && s.mayEdit(edit) && !_issuing ? () => _save(print: true) : null, key: const Key('save-print'))),
                      if (_mayCancel(s, edit)) ...[
                        const SizedBox(width: 8),
                        SizedBox(width: go * .55 + 2, child: big('إلغاء الفاتورة', Colors.white, wRed, _issuing ? null : _cancelInvoice, key: const Key('cancel-invoice-edit'), line: const Color(0xFFFECACA), lines: 2)),
                      ],
                    ]);
        }),
      ]),
    );
  }

  void _toggle(String k) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _acc = _acc == k ? null : k;
      _heldOpen = false;
    });
  }

  /// .p2-pill; [badge] is the green mark: '' a tick, else a number.
  Widget _pill(String label, {bool on = false, bool settled = false, String? badge, required VoidCallback onTap}) => Stack(clipBehavior: Clip.none, children: [
        Box(
          height: 44,
          color: on ? wNavy : (settled ? wAmberSoft : Colors.white),
          radius: 12,
          border: on ? wNavy : (settled ? const Color(0xFFF59E0B) : wPillLine),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3.5), child: Text(label, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w800, on ? Colors.white : (settled ? wAmber : wNavy), 18))),
        ),
        if (badge != null)
          Positioned(
            top: -6,
            right: -2,
            child: IgnorePointer(
              child: Container(
                height: 18.52,
                constraints: const BoxConstraints(minWidth: 18.52),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(color: const Color(0xFF16A34A), borderRadius: BorderRadius.circular(999)),
                child: Center(widthFactor: 1, child: badge.isEmpty ? const Padding(padding: EdgeInsets.symmetric(horizontal: .96), child: WebIc('lu_check', size: 14.39, color: Colors.white)) : Text(badge, style: css(12, FontWeight.w800, Colors.white, 18))),
              ),
            ),
          ),
      ]);

  // ---- issued ----
  Widget _doneView(Json inv) {
    Widget big(String label, Color bg, Color ink, VoidCallback onTap, {Key? key, String? icon}) => Box(
          key: key,
          width: 360,
          height: 56,
          color: bg,
          radius: 16,
          onTap: onTap,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Padding(padding: const EdgeInsets.symmetric(horizontal: 1.472), child: WebIc(icon, size: 22.08, color: ink)), const SizedBox(width: 5)],
            Text(label, style: css(18.4, FontWeight.w800, ink)),
          ]),
        );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Box(width: 90, height: 90, color: wOkSoft, radius: 45, child: WebIc('lu_check', size: 57.6, color: wGreen)),
          const SizedBox(height: 14),
          Text('صدرت الفاتورة', style: css(24, FontWeight.w700, wText, 36)),
          const SizedBox(height: 14),
          Text(str(inv['no']), textDirection: TextDirection.ltr, style: css(19.2, FontWeight.w800, wNavy, 28.8)),
          const SizedBox(height: 14),
          Text('${money(num0(inv['total']))} د.ع', style: css(25.6, FontWeight.w800, wText, 38.39)),
          const SizedBox(height: 14),
          big('فاتورة جديدة', wGreen, Colors.white, () {
            setState(() => _done = null);
            if (_auto && ScannerScreen.camera) unawaited(_scan());
          }, key: const Key('done-new')),
          const SizedBox(height: 14),
          big('طباعة', wLine, wNavy, () async {
            final mode = await webPrintModes(context);
            if (mode != null && mounted) await printInvoiceBy(context, inv, mode);
          }, key: const Key('done-print'), icon: 'lu_printer'),
          const SizedBox(height: 14),
          big('مشاركة PDF', wLine, wNavy, () => exportInvoice(context, inv, PrintAction.share), key: const Key('done-share'), icon: 'lu_upload'),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final done = _done;
    final cart = _cart;
    final searching = _q.text.trim().isNotEmpty;
    final groups = groupsOf(cart.bill, cart.env);
    final edit = _edit;
    final fixed = edit == null ? const <(int, Map)>[] : fixedLines(edit);
    final cards = <Widget>[for (final g in groups) _card(s, g), for (final f in fixed) _fixedCard(f.$2)];
    final held = _holdVisible;
    return PopScope(
      // back is one step: close what is open first; nothing while issuing; an
      // unsaved edit is asked about
      canPop: !searching && !_heldOpen && _acc == null && !_issuing && (_leaving || !_dirty),
      onPopInvokedWithResult: (popped, _) {
        if (popped || _issuing) return;
        if (_heldOpen || _acc != null) {
          setState(() {
            _heldOpen = false;
            _acc = null;
          });
        } else if (searching) {
          setState(_q.clear);
        } else {
          _abandon();
        }
      },
      child: Scaffold(
        backgroundColor: wBg,
        body: AbsorbPointer(
          absorbing: _issuing,
          child: Stack(children: [
            // bottom to top, so the header is painted last and casts its shadow on the body
            Column(verticalDirection: VerticalDirection.up, children: [
            if (done != null)
              Expanded(child: _doneView(done))
            else
              Expanded(
                child: Stack(children: [
                  Positioned.fill(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (held) _holdBar(),
                      const SizedBox(height: 64),   // the search row, painted below
                      Expanded(
                        child: !s.ready
                            ? Center(child: Text('بانتظار اكتمال المزامنة', style: css(14, FontWeight.w700, wMute)))
                            : NotificationListener<ScrollStartNotification>(
                                onNotification: (_) {
                                  FocusManager.instance.primaryFocus?.unfocus();
                                  return false;
                                },
                                child: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 210), children: [
                                  if (searching) ...[_results(s), const SizedBox(height: 10)],
                                  if (cards.isEmpty)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 12),
                                      child: Column(children: [
                                        const SizedBox(height: 75.08, child: Align(alignment: Alignment.topCenter, child: WebIc('lu_shopping_cart', size: 57.6, color: wMute))),
                                        const SizedBox(height: 8),
                                        Text('امسح باركود أو اكتب اسم المادة للبدء', textAlign: TextAlign.center, style: css(16.8, FontWeight.w700, wMute, 25.2)),
                                      ]),
                                    ),
                                  for (var i = 0; i < cards.length; i++) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 10), child: cards[i]),
                                  if (edit != null) Padding(padding: const EdgeInsets.only(top: 10), child: _editBox()),
                                ]),
                              ),
                      ),
                    ]),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _sumBar(),
                      if (_acc != null) _sheet(),
                      _actions(s),
                    ]),
                  ),
                  // as on the web the search row stays above a tall section
                  Positioned(top: held ? 32 : 0, left: 0, right: 0, child: _searchBar()),
                  if (held && _heldOpen) ...[
                    // a touch outside closes the list
                    Positioned(top: 32, left: 0, right: 0, bottom: 0, child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => setState(() => _heldOpen = false))),
                    Positioned(top: 32, left: 0, right: 0, child: _heldList()),
                  ],
                ]),
              ),
            if (!s.sellingOn)
              Container(
                width: double.infinity,
                height: 30,
                alignment: Alignment.center,
                color: wLine,
                child: Text('البيع غير مفعّل على هذا الهاتف (للتجربة فقط)', maxLines: 1, style: css(13, FontWeight.w800, wNavy)),
              ),
            const PendingBar(),
            _header(s),
          ]),
            // the web's closed bottom sheets wait just under the screen: their shadows show
            const Positioned(left: 0, right: 0, bottom: 0, height: 48, child: IgnorePointer(child: CustomPaint(painter: _BottomShade()))),
          ]),
        ),
      ),
    );
  }
}
