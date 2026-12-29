// «وارد جديد» (admin.html #puPane-new, purchase.js puInitNew…puSave0,
// purchase2.js the quick table): a new purchase list, as the web lays it out
// on a phone. Manager only, saved online only; the draft is kept on the phone
// until the list is known to be on the server. Editing a saved list, a bonus
// list, returns per line, the supplier's file import and a new item made from
// here stay in the current app: their buttons say so.
import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/customers.dart' show parseAmount;
import '../../core/js.dart';
import '../../core/purchase_entry.dart';
import '../../core/purchases.dart';
import '../../core/stock_edit.dart' show wholeNumber;
import '../../data/remote_source.dart';
import '../app_state.dart';
import '../selling.dart';
import '../../core/stock.dart' show stockLabel;
import '../theme.dart';
import '../web/css.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../web/tools.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';
import 'purchases.dart';
import 'scanner.dart' show scanCode;
import 'stock_forms.dart' show pickMonth;

/// Digits as typed (Arabic too) for the web's parsers.
String _digits(String text) => String.fromCharCodes([
      for (final c in text.trim().runes) c >= 0x660 && c <= 0x669 ? 48 + c - 0x660 : (c >= 0x6F0 && c <= 0x6F9 ? 48 + c - 0x6F0 : (c == 0x66B ? 46 : c)),
    ]);

String _amount(TextEditingController c) {
  if (c.text.trim().isEmpty) return '';
  final v = parseAmount(c.text);
  return v >= 0 ? jsStr(tidy(v)) : _digits(c.text);
}

String _count(TextEditingController c) {
  final n = wholeNumber(c.text);
  // what is not a whole number stays as typed: the save refuses it by name
  return n == null ? '' : (n < 0 ? _digits(c.text) : '$n');
}

TextEditingController _text(Object? v) => TextEditingController(text: str(v));

class _Batch {
  _Batch([Json? b])
      : qty = _text(b?['q']),
        batch = _text(b?['batch']),
        expiry = str(b?['expiry']);
  final TextEditingController qty, batch;
  String expiry;
}

class _Line {
  /// Open in the table and in the cards (the web's `it.open`).
  bool open = false;

  _Line(this.pid, [Json? it])
      : qty = _text(it == null ? '' : ((it['xb'] as List?)?.isNotEmpty == true ? it['q0'] : it['qty'])),
        bonus = _text(it?['bonus']),
        cost = _text(it?['cost']),
        batch = _text(it?['batch']),
        price = _text(it?['pprice']),
        markup = _text(it?['pmarkup']),
        expiry = str(it?['expiry']),
        mode = truthy(it?['pmode']) ? jsStr(it!['pmode']) : null,
        extra = [for (final b in (it?['xb'] as List? ?? const [])) _Batch((b as Map).cast<String, dynamic>())];
  final int pid;
  final TextEditingController qty, bonus, cost, batch, price, markup;
  String expiry;

  /// Chosen here; null: the item's own.
  String? mode;
  final List<_Batch> extra;

  Json toJson() => {
        'pid': pid,
        if (extra.isEmpty) 'qty': _count(qty) else 'q0': _count(qty),
        'bonus': _count(bonus),
        'cost': _amount(cost),
        'expiry': expiry,
        'batch': batch.text.trim(),
        if (extra.isNotEmpty) 'xb': [for (final b in extra) {'q': _count(b.qty), 'expiry': b.expiry, 'batch': b.batch.text.trim()}],
        if (mode != null) 'pmode': mode,
        if (markup.text.trim().isNotEmpty) 'pmarkup': _amount(markup),
        if (price.text.trim().isNotEmpty) 'pprice': _amount(price),
      };
}

/// puPriceReview: keep the old stock at its price, or move all of it to the new
/// one. Null: go back.
Future<Map<int, String>?> _reviewPrices(BuildContext context, List<({int pid, Json product, num oldPrice, num newPrice})> rows) {
  final choice = {for (final r in rows) r.pid: 'keep'};
  return showDialog<Map<int, String>>(
    context: context,
    barrierDismissible: false,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('مراجعة أسعار الوارد', style: ts(17, FontWeight.w800, navy)),
            const SizedBox(height: 8),
            for (final line in const ['إبقاء: القديم بسعره والوارد بالجديد', 'استبدال: كل المخزون بالسعر الجديد'])
              FittedBox(fit: BoxFit.scaleDown, child: Text(line, maxLines: 1, style: ts(12.5, FontWeight.w700, textSub))),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final r in rows) ...[
                  Text(str(r.product['name']), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: ts(14, FontWeight.w800, navy)),
                  pair('السعر الحالي', money(r.oldPrice)),
                  pair('السعر الجديد', money(r.newPrice)),
                  Row(children: [
                    Expanded(child: ChoiceBox('إبقاء القديم', key: Key('keep-${r.pid}'), height: 40, on: choice[r.pid] == 'keep', onTap: () => set(() => choice[r.pid] = 'keep'))),
                    const SizedBox(width: 8),
                    Expanded(child: ChoiceBox('استبدال بالجديد', key: Key('replace-${r.pid}'), height: 40, on: choice[r.pid] == 'replace', onTap: () => set(() => choice[r.pid] = 'replace'))),
                  ]),
                  const SizedBox(height: 10),
                ],
              ]),
            ),
            Row(children: [
              Expanded(child: AppButton('اعتماد', key: const Key('review-ok'), onTap: () => Navigator.pop(c, choice))),
              const SizedBox(width: 10),
              Expanded(child: AppButton('رجوع', color: soft, textColor: navy, onTap: () => Navigator.pop(c))),
            ]),
          ]),
        ),
      ),
    ),
  );
}

class PurchaseEntryScreen extends StatefulWidget {
  const PurchaseEntryScreen({super.key, this.embedded = false});

  /// The pane of the incoming section's «وارد جديد», under its header and
  /// above its bar; otherwise a page of its own.
  final bool embedded;
  @override
  State<PurchaseEntryScreen> createState() => _PurchaseEntryState();
}

class _PurchaseEntryState extends State<PurchaseEntryScreen> {
  final _supplier = TextEditingController(), _no = TextEditingController(), _paid = TextEditingController(), _notes = TextEditingController(), _find = TextEditingController();
  final _lines = <_Line>[];
  final _ret = TextEditingController(), _ptName = TextEditingController(), _ptQty = TextEditingController(), _ptBonus = TextEditingController(), _ptCost = TextEditingController(), _ptExp = TextEditingController();
  bool _cash = false, _stmt = false, _useEntry = false, _saving = false, _loaded = false, _totalsOpen = false;
  Json? _ptPick;
  bool _ptBad = false;
  late String _uid;
  late String _date;

  String _newUid() {
    final r = Random.secure();
    const abc = '0123456789abcdefghijklmnopqrstuvwxyz';
    return 'u${AppScope.read(context).clock().millisecondsSinceEpoch.toRadixString(36)}${[for (var i = 0; i < 4; i++) abc[r.nextInt(36)]].join()}';
  }

  void _fill(Json? d) {
    final s = AppScope.read(context);
    final t = s.today;
    _uid = str(d?['uid']).isEmpty ? _newUid() : str(d!['uid']);
    _date = str(d?['date']).isEmpty ? '${t.year}-${'${t.month}'.padLeft(2, '0')}-${'${t.day}'.padLeft(2, '0')}' : str(d!['date']);
    _supplier.text = str(d?['supplier']);
    _no.text = str(d?['no']);
    _paid.text = str(d?['paid']);
    _ret.text = str(d?['returnAmt']);
    _notes.text = str(d?['notes']);
    _find.clear();
    _cash = truthy(d?['cash']);
    _stmt = truthy(d?['stmt']);
    _useEntry = truthy(d?['useEntry']);
    _lines
      ..clear()
      ..addAll([for (final it in d == null ? const <Json>[] : draftItems(d)) _Line(intOf(it['pid']), it)]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = AppScope.of(context);
    if (_loaded && app.savedList == 'pu$_uid') {
      // the answer came late, with this screen open: nothing of it is kept
      _fill(null);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) appToast(context, 'تأكد حفظ القائمة السابقة');
      });
    }
    if (_loaded) return;
    _loaded = true;
    _fill(null);
    final s = AppScope.read(context);
    s.purchases.readDraft().then((d) {
      if (!mounted || d == null) return;
      // saved after all (the answer was lost): nothing of it is kept
      if (s.purchases.data?.list(purchaseId(d)) != null) {
        s.purchases.writeDraft(null);
        return;
      }
      setState(() => _fill(d));
    });
  }

  Json _draft() => {
        'uid': _uid,
        'supplier': _supplier.text.trim(),
        'no': _no.text.trim(),
        'date': _date,
        'stmt': _stmt,
        'useEntry': _useEntry,
        'cash': _cash,
        'returnAmt': _amount(_ret),
        'paid': _cash ? '' : _amount(_paid),
        'notes': _notes.text.trim(),
        'items': [for (final l in _lines) l.toJson()],
      };

  void _changed() {
    setState(() {});
    AppScope.read(context).purchases.writeDraft(_draft());
  }

  Future<void> _refuse(String text) => appNotice(context, title: 'لم تُحفظ القائمة', text: text);

  Future<bool> _ask(String title, String text, [String confirm = 'متابعة']) => appConfirm(context, title: title, text: text, confirm: confirm, cancel: 'رجوع');

  /// «＋ جديد» (puNew): asked only when something was typed.
  Future<void> _clear() async {
    final has = _lines.isNotEmpty || _supplier.text.trim().isNotEmpty || _no.text.trim().isNotEmpty;
    if (has && (!await appConfirm(context, title: 'وارد جديد؟', text: 'سيتم مسح البيانات الحالية.', confirm: 'نعم', cancel: 'إلغاء') || !mounted)) return;
    await AppScope.read(context).purchases.writeDraft(null);
    if (mounted) setState(() => _fill(null));
  }

  String? _blocked(AppState s) {
    if (!s.isOwner) return 'إدخال القوائم للمدير فقط';
    if (!s.outbox.sellingEnabled) return 'الكتابة متوقفة. فعّلها من الإعدادات.';
    if (s.outbox.ops.any((o) => o.isPurchase && !o.failed)) return 'قائمة سابقة قيد التأكد. انتظر قليلاً.';
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _trySave();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _trySave() async {
    final s = AppScope.read(context);
    final why = _blocked(s);
    if (why != null) return _refuse(why);
    final draft = _draft();
    final items = draftItems(draft);
    if (str(draft['supplier']).isEmpty) return _refuse('اكتب اسم المذخر');
    if (str(draft['no']).isEmpty) return _refuse('اكتب رقم فاتورة المذخر');
    if (items.isEmpty) return _refuse('أضف مادة واحدة على الأقل');
    final unreadable = entryProblem(draft, (pid) => str(s.product('$pid')?['name']));
    if (unreadable != null) return _refuse(unreadable);
    if (items.any((it) => !(entryQty(it) > 0 || intOf(it['bonus']) > 0))) return _refuse('اكتب عدد كل مادة');
    final ret = floatOf(draft['returnAmt']);
    if (ret > entryTotal(draft) + 1e-6) return _refuse('مبلغ الاسترجاع أكبر من مجموع الفاتورة');
    if (!_cash && floatOf(draft['paid']) > _net(draft) + 1e-6) return _refuse('المدفوع أكبر من صافي القائمة');
    if (items.any((it) => s.outbox.hasOpForItem(intOf(it['pid'])))) return _refuse('لبعض المواد عمليات لم تُرسل بعد. انتظر وصولها.');

    // online only, on what the server holds now
    await s.busy(() => s.purchases.refresh(soon: true));
    if (!mounted) return;
    final d = s.purchases.data;
    if (d == null || s.purchases.offline || s.purchases.failed) return _refuse('تعذّر الاتصال. يحتاج الحفظ إلى الإنترنت.');
    final id = purchaseId(draft);
    if (d.list(id) != null) {
      await s.purchases.writeDraft(null);
      if (!mounted) return;
      setState(() => _fill(null));
      return appNotice(context, title: 'القائمة محفوظة سلفاً');
    }
    final supplier = str(draft['supplier']), no = str(draft['no']);
    if (d.purchases.any((r) => !truthy(r['cancelled']) && !puIsBonusOnly(r) && puKey(r['supplier']) == puKey(supplier) && puKey(r['no']) == puKey(no))) {
      if (!await _ask('رقم الفاتورة مسجّل سابقاً لهذا المذخر', 'هل تريد تسجيلها مرة أخرى؟', 'تسجيل') || !mounted) return;
    }
    if (items.any((it) => entryQty(it) > 0 && !(floatOf(it['cost']) > 0))) {
      if (!await _ask('بعض المواد بلا سعر شراء', 'لن يُحسب لها ربح ولن يتغير سعر شرائها.') || !mounted) return;
    }
    if (items.any((it) => str(it['expiry']).isEmpty && !truthy(s.product('${it['pid']}')?['noExp']))) {
      if (!await _ask('مواد بلا تاريخ نفاذ', 'هل تحفظ القائمة كما هي؟') || !mounted) return;
    }
    // puMonthOf: «اعتماد تاريخ الإدخال» puts the list in this month
    final today = s.today;
    final month = _useEntry ? '${today.year}-${'${today.month}'.padLeft(2, '0')}' : _date.substring(0, 7);
    if (d.closed.contains(month)) {
      if (!await _ask('الشهر مُغلق', 'أُرسل هذا الشهر إلى الحسابات. هل تريد المتابعة؟') || !mounted) return;
    }
    final review = priceCandidates(draft, (pid) => s.product('$pid'), s.pricing, s.engine.setupMode);
    var keepOrReplace = <int, String>{};
    if (review.isNotEmpty) {
      final chosen = await _reviewPrices(context, review);
      if (chosen == null || !mounted) return;
      keepOrReplace = chosen;
    }
    final total = _net(draft);
    final paid = _cash ? total : floatOf(draft['paid']);
    if (!await _ask('حفظ القائمة؟', '$supplier\nرقم القائمة: $no\nالمواد: ${items.length}\nالمجموع: ${fmtNum(total)} د.ع\nالمدفوع: ${fmtNum(paid)} د.ع', 'حفظ') || !mounted) return;

    final now = s.outbox.serverNow.millisecondsSinceEpoch;
    final createdTs = DateTime.fromMillisecondsSinceEpoch(now, isUtc: true).toIso8601String();
    final supplierId = d.suppliers.any((x) => puKey(x['name']) == puKey(supplier)) ? null : 's$now${10 + Random.secure().nextInt(89)}';
    final actor = s.actor(), forms = s.forms;
    final seq = nextSeq(d, month);
    final pids = {for (final it in items) intOf(it['pid'])};
    await s.purchases.writeDraft(draft);
    bool saved;
    try {
      saved = await s.busy(() => s.outbox.purchase(
            by: s.role!,
            listId: id,
            no: no,
            move: purchaseMove(draft),
            items: pids,
            reads: entryReads(draft, supplierId: supplierId),
            refresh: entryItemPaths(draft),
            plan: (docs) => buildPurchase(draft: draft, docs: docs, keepOrReplace: keepOrReplace, seq: seq, supplierId: supplierId, createdTs: createdTs, mt: now, actor: actor, dispName: (p) => forms.dispName(p)),
          ));
    } on EntryExists catch (e) {
      await s.purchases.writeDraft(null);
      if (!mounted) return;
      setState(() => _fill(null));
      return appNotice(context, title: e.message);
    } on EntryBlocked catch (e) {
      return mounted ? _refuse(e.message) : null;
    } on RemoteError catch (e) {
      return mounted ? _refuse(e.isPermission ? 'رفض الخادم الحفظ.' : 'رفض الخادم الحفظ. أعد المحاولة.') : null;
    } on StateError {
      return mounted ? _refuse('لبعض المواد عمليات لم تُرسل بعد. انتظر وصولها.') : null;
    } catch (_) {
      return mounted ? _refuse('تعذّر الحفظ.') : null;
    }
    if (!saved) {
      if (!mounted) return;
      await appNotice(context, title: 'لم يتأكد حفظ القائمة', text: 'لا تُدخلها مرة ثانية.\nسيتحقق التطبيق منها، وتبقى المسودة.');
      if (mounted && !widget.embedded) Navigator.pop(context);
      return;
    }
    await s.purchases.writeDraft(null);
    await s.busy(() => s.purchases.refresh(soon: true));
    if (!mounted) return;
    await appNotice(context, title: 'حُفظ الوارد وأُضيفت الكميات للمخزن', text: 'لا تُدخل هذه الكميات أيضاً عبر «استلام كمية».');
    if (!mounted) return;
    // the pane starts a new list, as the web's does; a page of its own leaves
    if (widget.embedded) {
      setState(() => _fill(null));
    } else {
      Navigator.pop(context);
    }
  }

  double _net(Json draft) {
    final n = entryTotal(draft) - floatOf(draft['returnAmt']);
    return n > 0 ? n : 0;
  }

  @override
  void dispose() {
    for (final c in [_supplier, _no, _paid, _notes, _find, _ret, _ptName, _ptQty, _ptBonus, _ptCost, _ptExp]) {
      c.dispose();
    }
    super.dispose();
  }

  // ---- adding (puAddProduct, ptCommit) ----

  /// puAddProduct: a new line with one pack at the last cost, or one more of
  /// a line already there. The others fold, the new one opens.
  void _add(Json p) {
    final pid = intOf(p['id']);
    FocusScope.of(context).unfocus();
    _find.clear();
    final ex = _lines.where((l) => l.pid == pid).firstOrNull;
    for (final l in _lines) {
      l.open = false;
    }
    if (ex != null) {
      ex.qty.text = '${(int.tryParse(_count(ex.qty)) ?? 0) + 1}';
      ex.open = true;
    } else {
      if (_lines.length >= maxEntryLines) {
        webToast(context, 'بلغت القائمة حدها من المواد', kind: SheetKind.warning);
        return setState(() {});
      }
      _lines.add(_Line(pid, {'qty': '1', 'cost': floatOf(p['costPrice']) > 0 ? jsStr(p['costPrice']) : ''})..open = true);
    }
    _changed();
  }

  /// The search box's Enter (puSearchEnter): a code adds by barcode, a name
  /// the first item found.
  void _enter(AppState s) {
    final raw = _find.text.trim();
    final code = raw.replaceAll(RegExp(r'\s'), '');
    if (code.length >= 4 && RegExp(r'\d').hasMatch(code)) {
      _find.clear();
      return _byCode(s, code);
    }
    final found = s.search(raw).take(8).toList();
    if (found.isNotEmpty) _add(found.first);
  }

  void _byCode(AppState s, String code) {
    final hit = s.barcodes.find(code);
    if (hit == null) {
      // offerUnknownBarcode: linking or a new item is in the current app
      webToast(context, 'باركود غير مسجّل: اربطه أو أضف المادة من التطبيق الحالي', kind: SheetKind.warning);
      return setState(() {});
    }
    final p = s.product(jsStr(hit['id'])) ?? hit;
    _add(p);
    webToast(context, 'أُضيف: ${str(p['name'])}');
  }

  Future<void> _scan(AppState s) async {
    FocusScope.of(context).unfocus();
    final code = await scanCode(context);
    if (code != null && mounted) _byCode(s, code);
  }

  /// ptExpParse: 0627, 06/27 or 6/2027 → 2027-06.
  static String expParse(String text) {
    final d = _digits(text).replaceAll(RegExp(r'\D'), '');
    String m, y;
    if (d.length == 4) {
      m = d.substring(0, 2);
      y = '20${d.substring(2)}';
    } else if (d.length == 6) {
      m = d.substring(0, 2);
      y = d.substring(2);
    } else if (d.length == 3) {
      m = '0${d[0]}';
      y = '20${d.substring(1)}';
    } else {
      return '';
    }
    final mi = int.parse(m);
    return mi >= 1 && mi <= 12 ? '$y-${'$mi'.padLeft(2, '0')}' : '';
  }

  static String expShow(String e) => RegExp(r'^\d{4}-\d{2}$').hasMatch(e) ? '${e.substring(5)}/${e.substring(2, 4)}' : '';

  /// «＋ أضف للقائمة» (ptCommit).
  void _ptCommit() {
    void warn(String t) => webToast(context, t, kind: SheetKind.warning);
    final name = _ptName.text.trim();
    if (name.isEmpty) return warn('اكتب اسم المادة');
    final qty = int.tryParse(_count(_ptQty)) ?? 0;
    if (qty < 1) return warn('اكتب العدد');
    final bonus = int.tryParse(_count(_ptBonus)) ?? 0, cost = _amount(_ptCost), expRaw = _ptExp.text.trim(), expiry = expParse(expRaw);
    if (expRaw.isNotEmpty && expiry.isEmpty) {
      setState(() => _ptBad = true);
      return warn('الانتهاء غير صحيح — اكتبه بصيغة 0627');
    }
    final p = _ptPick;
    // «مادة جديدة» from this line is made in the current app
    if (p == null) return warn('اختر مادة من القائمة');
    final pid = intOf(p['id']);
    final ex = _lines.where((l) => l.pid == pid).firstOrNull;
    if (ex != null) {
      ex.qty.text = '${(int.tryParse(_count(ex.qty)) ?? 0) + qty}';
      final b = (int.tryParse(_count(ex.bonus)) ?? 0) + bonus;
      ex.bonus.text = b > 0 ? '$b' : '';
      if (cost.isNotEmpty) ex.cost.text = cost;
      if (expiry.isNotEmpty) ex.expiry = expiry;
    } else {
      if (_lines.length >= maxEntryLines) return warn('بلغت القائمة حدها من المواد');
      _lines.add(_Line(pid, {'qty': '$qty', 'bonus': bonus > 0 ? '$bonus' : '', 'cost': cost.isNotEmpty ? cost : (floatOf(p['costPrice']) > 0 ? jsStr(p['costPrice']) : ''), 'expiry': expiry}));
    }
    for (final c in [_ptName, _ptQty, _ptBonus, _ptCost, _ptExp]) {
      c.clear();
    }
    _ptPick = null;
    _ptBad = false;
    _changed();
  }

  void _ptChoose(Json p) {
    _ptPick = p;
    _ptName.text = str(p['name']);
    if (floatOf(p['costPrice']) > 0 && _ptCost.text.trim().isEmpty) _ptCost.text = jsStr(p['costPrice']);
    FocusScope.of(context).unfocus();
    setState(() {});
  }

  Future<void> _remove(_Line l, String name) async {
    if (!await appConfirm(context, title: 'حذف هذه المادة من الفاتورة؟', text: name, confirm: 'حذف', cancel: 'رجوع') || !mounted) return;
    _lines.remove(l);
    _changed();
  }

  // ---- the web's pieces ----

  static const _ink = Color(0xFF111111), _labelInk = Color(0xFF475569), _ptBg = Color(0xFFF8FAFC), _green = Color(0xFF065F46);

  OutlineInputBorder _line(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: w));

  Widget _input(TextEditingController c, String key, {bool ltr = false, bool number = false, String hint = '', bool enabled = true, TextAlign? align, double size = 16, FocusNode? focus, ValueChanged<String>? onSubmitted, ValueChanged<String>? onChanged, bool bad = false, int lines = 1, double? height = 48}) {
    final field = TextField(
      controller: c,
      focusNode: focus,
      enabled: enabled,
      // one line fills the web's 48px box, the words in its middle
      expands: lines == 1 && height != null,
      maxLines: lines == 1 && height != null ? null : lines,
      minLines: lines == 1 && height != null ? null : lines,
      textAlignVertical: TextAlignVertical.center,
      textAlign: align ?? (ltr ? TextAlign.left : TextAlign.start),
      textDirection: ltr ? TextDirection.ltr : null,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
      textInputAction: onSubmitted != null ? TextInputAction.done : null,
      style: css(size, FontWeight.w400, _ink),
      onChanged: onChanged ?? (_) => _changed(),
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        filled: true,
        fillColor: bad ? const Color(0xFFFEF2F2) : (enabled ? Colors.white : const Color(0xFFF1F5F9)),
        isDense: true,
        hintText: hint,
        hintMaxLines: 1,
        hintStyle: css(size, FontWeight.w400, const Color(0xFF757575)),
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: lines > 1 ? 8 : 0),
        enabledBorder: _line(bad ? const Color(0xFFDC2626) : wControl),
        disabledBorder: _line(wSoftLine),
        focusedBorder: _line(wNavy, 1.5),
      ),
    );
    return KeyedSubtree(key: Key(key), child: height == null ? field : SizedBox(height: height, child: field));
  }

  Widget _label(String text, Widget field, {double gap = 4, Color color = _labelInk, double size = 12.16, FontWeight weight = FontWeight.w800, TextAlign align = TextAlign.start}) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: align, style: css(size, weight, color, size * 1.5)),
        SizedBox(height: gap),
        field,
      ]);

  /// .pu-chk: the switch, then the words.
  Widget _check(String key, String text, bool on, VoidCallback onTap, {bool mark = false}) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(children: [
            WebSwitch(key: Key(key), on: on, onTap: onTap),
            const SizedBox(width: 8),
            if (mark) ...[const WebIc('lu_check', size: 14.6, color: _labelInk), const SizedBox(width: 4)],
            Expanded(child: Text(text, style: css(12.16, FontWeight.w800, _labelInk, 18.24))),
          ]),
        ),
      );

  Widget _card(List<Widget> children, {Key? key, EdgeInsets padding = const EdgeInsets.all(12)}) => Container(
        key: key,
        margin: const EdgeInsets.only(bottom: 10),
        padding: padding,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(const Color(0x140F1C38), 0, 1, 3)]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  String _dmy(String iso) => iso.length == 10 ? '${iso.substring(8)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}' : iso;

  Future<void> _pickDate(AppState s) async {
    FocusScope.of(context).unfocus();
    final today = s.today.toLocal();
    final d = await showDatePicker(context: context, initialDate: DateTime.tryParse(_date) ?? today, firstDate: DateTime(today.year - 2), lastDate: DateTime(today.year + 1, 12, 31), cancelText: 'إلغاء', confirmText: 'تعيين');
    if (d == null || !mounted) return;
    _date = '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
    _changed();
  }

  /// .pu-card .pu-form: supplier (with the import button), number, date, the three switches.
  Widget _form(AppState s, List<String> names) {
    final supplier = RawAutocomplete<String>(
      textEditingController: _supplier,
      focusNode: _supplierFocus,
      optionsBuilder: (v) {
        final q = v.text.trim().toLowerCase();
        return q.isEmpty ? const Iterable<String>.empty() : names.where((n) => n.toLowerCase().contains(q) && n.toLowerCase() != q).take(8);
      },
      onSelected: (v) => _changed(),
      fieldViewBuilder: (c, controller, focus, submit) => _input(controller, 'pe-supplier', hint: 'اسم المذخر', focus: focus),
      optionsViewBuilder: (c, select, options) => Align(
        alignment: AlignmentDirectional.topStart,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(12),
          color: Colors.white,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220, maxWidth: 320),
            child: ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
              for (final o in options)
                InkWell(key: Key('pe-sup-$o'), onTap: () => select(o), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: Text(o, style: css(15, FontWeight.w400, _ink)))),
            ]),
          ),
        ),
      ),
    );
    return _card(key: const Key('pe-form'), [
      _label('المذخر المجهز', Row(children: [
        Expanded(child: supplier),
        const SizedBox(width: 8),
        Box(key: const Key('pe-import'), width: 48, height: 48, color: Colors.white, border: wControl, radius: 12, label: 'استيراد فاتورة المذخر', onTap: () => notBuilt(context, 'استيراد فاتورة المذخر'), child: const WebIc('lu_file_text', size: 22)),
      ])),
      const SizedBox(height: 10),
      _label('رقم فاتورة المذخر', _input(_no, 'pe-no', ltr: true)),
      const SizedBox(height: 10),
      _label(
        'تاريخ فاتورة المذخر',
        Box(
          key: const Key('pe-date'),
          height: 48,
          color: Colors.white,
          border: wControl,
          radius: 12,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          onTap: () => _pickDate(s),
          child: Row(textDirection: TextDirection.ltr, children: [
            Text(_dmy(_date), textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, _ink)),
            const Spacer(),
            const WebIc('lu_calendar_days', size: 18, color: _ink),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      _check('pe-stmt', 'استلمتُ كشف المذخر لهذه القائمة', _stmt, () {
        _stmt = !_stmt;
        _changed();
      }, mark: true),
      const SizedBox(height: 10),
      _check('pe-entry', 'اعتماد تاريخ الإدخال (اليوم) لتحديد شهرها بدل تاريخ القائمة', _useEntry, () {
        _useEntry = !_useEntry;
        _changed();
      }),
      const SizedBox(height: 10),
      _check('pe-cash', 'شراء نقدي (مدفوع بالكامل، ولا يدخل سجل الطلبيات)', _cash, () {
        _cash = !_cash;
        _changed();
      }),
    ]);
  }

  final _supplierFocus = FocusNode();

  /// .pk-row: the item's picture (or the pill), its name and what is in stock.
  Widget _pick(AppState s, Json p, String key, VoidCallback onTap) {
    final img = str(p['img']);
    final sub = 'بالمخزن ${stockLabel(p)}${floatOf(p['costPrice']) > 0 ? ' · آخر شراء ${fmtNum(p['costPrice'])}' : ''}';
    return InkWell(
      key: Key(key),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF2F6)))),
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: const Color(0xFFEEF2F8), borderRadius: BorderRadius.circular(10), border: Border.all(color: wLine)),
            child: img.startsWith('http') ? Image.network(img, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()) : const Center(child: WebIc('lu_pill', size: 22, color: wMute)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.forms.dispName(p), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: css(14.4, FontWeight.w800, _ink, 20)),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w400, wMute, 18)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _results(List<Widget> rows, Widget? empty) => Container(
        margin: const EdgeInsets.only(top: 4),
        constraints: const BoxConstraints(maxHeight: 360),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: wSoftLine), boxShadow: [cssShadow(const Color(0x240F1C38), 0, 6, 18)]),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows.isEmpty && empty != null ? [empty] : rows)),
      );

  /// .bill-add: the search and the gold barcode button.
  Widget _search(AppState s) {
    final q = _find.text.trim();
    final found = q.isEmpty ? const <Json>[] : s.search(q).take(8).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        color: wBarBg,
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(child: _input(_find, 'pe-find', hint: 'ابحث عن الدواء أو امسح الباركود...', size: 14.4, onChanged: (_) => setState(() {}), onSubmitted: (_) => _enter(s))),
          const SizedBox(width: 8),
          Box(
            key: const Key('pe-scan'),
            width: 90.5,
            height: 48,
            color: const Color(0xFFF4B73F),
            border: const Color(0xFFF4B73F),
            radius: 12,
            label: 'مسح باركود',
            onTap: () => _scan(s),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const WebIc('lu_scan_barcode', size: 16.3),
              const SizedBox(width: 6),
              Text('باركود', style: css(13.6, FontWeight.w800, wNavy, 20)),
            ]),
          ),
        ]),
      ),
      if (q.isNotEmpty)
        _results(
          [for (final p in found) _pick(s, p, 'found-${p['id']}', () => _add(p))],
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              Text('الصنف غير موجود في المخزن', style: css(14, FontWeight.w700, wMute, 21)),
              const SizedBox(height: 8),
              Box(height: 44, color: wNavy, radius: 10, onTap: () => notBuilt(context, 'إضافة صنف جديد من الوارد'), child: Text('إضافة «$q» كصنف جديد', maxLines: 1, overflow: TextOverflow.ellipsis, style: css(14, FontWeight.w800, Colors.white, 20))),
            ]),
          ),
        ),
    ]);
  }

  /// .pu-viewbar: «⚡ جدول سريع» and «🗂️ بطاقات».
  Widget _viewBar(AppState s, bool table) {
    Widget b(String key, String icon, String label, bool on, String v) => Expanded(
          child: Box(
            key: Key(key),
            height: 44,
            color: on ? wNavy : Colors.white,
            border: on ? wNavy : wSoftLine,
            radius: 12,
            onTap: () {
              s.setPurchaseView(v);
              setState(() {});
            },
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              WebIc(icon, size: 16, color: on ? Colors.white : wNavy),
              const SizedBox(width: 6),
              Text(label, style: css(13.12, FontWeight.w800, on ? Colors.white : wNavy, 20)),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [b('pe-view-table', 'lu_zap', 'جدول سريع', table, 'table'), const SizedBox(width: 6), b('pe-view-cards', 'lu_folders', 'بطاقات', !table, 'cards')]),
    );
  }

  Widget _none(String text) => Padding(padding: const EdgeInsets.all(30), child: Text(text, textAlign: TextAlign.center, style: css(16, FontWeight.w700, wMute, 24)));

  Widget _x(VoidCallback onTap, String key, {double size = 30}) => Semantics(
        button: true,
        label: 'حذف',
        child: GestureDetector(
          key: Key(key),
          onTap: onTap,
          child: Container(width: size, height: size, decoration: const BoxDecoration(color: Color(0xFFFEE2E2), shape: BoxShape.circle), child: const Center(child: WebIc('lu_x', size: 15, color: wRed))),
        ),
      );

  Widget _retButton(String key) => Box(key: Key(key), width: 34, height: 30, color: Colors.white, border: wSoftLine, radius: 8, label: 'مردود لهذه المادة', onTap: () => notBuilt(context, 'مردود السطر'), child: const WebIc('lu_undo_2', size: 15));

  /// The quick table (purchase2.js): its add row, then a row per line.
  Widget _table(AppState s) {
    final q = _ptName.text.trim();
    final found = q.isEmpty || _ptPick != null ? const <Json>[] : s.search(q).take(6).toList();
    Widget cell(String label, TextEditingController c, String key, {String hint = '', bool ltr = false, bool bad = false, VoidCallback? next}) => Expanded(
          child: _label(label, _input(c, key, number: !ltr, ltr: ltr, hint: hint, align: TextAlign.center, bad: bad, onChanged: (_) => setState(() {}), onSubmitted: (_) => (next ?? _ptCommit)()), gap: 3, size: 12, weight: FontWeight.w700, color: wMute, align: TextAlign.center),
        );
    final add = Container(
      key: const Key('pt-add'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: _ptBg, borderRadius: BorderRadius.circular(14), border: Border.all(color: wControl)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _input(_ptName, 'pt-name', hint: 'اسم المادة...', onChanged: (_) => setState(() => _ptPick = null), onSubmitted: (_) {
          if (_ptPick == null && found.isNotEmpty) _ptChoose(found.first);
        }),
        if (found.isNotEmpty || (q.isNotEmpty && _ptPick == null))
          _results([
            for (final p in found) _pick(s, p, 'pt-found-${p['id']}', () => _ptChoose(p)),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Box(height: 44, color: wNavy, radius: 10, onTap: () => notBuilt(context, 'مادة جديدة من الجدول السريع'), child: Text('مادة جديدة «$q»${found.isNotEmpty ? ' (تأكد أنها ليست من المواد أعلاه)' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13.6, FontWeight.w800, Colors.white, 20))),
            ),
          ], null),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          cell('عدد', _ptQty, 'pt-qty'),
          const SizedBox(width: 6),
          cell('بونص', _ptBonus, 'pt-bonus', hint: '0'),
          const SizedBox(width: 6),
          cell('سعر الشراء', _ptCost, 'pt-cost'),
          const SizedBox(width: 6),
          cell('انتهاء', _ptExp, 'pt-exp', hint: 'MMYY', ltr: true, bad: _ptBad),
        ]),
        const SizedBox(height: 8),
        Box(
          key: const Key('pt-commit'),
          height: 44,
          color: wNavy,
          radius: 12,
          onTap: _ptCommit,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const WebIc('lu_plus', size: 18, color: Colors.white),
            const SizedBox(width: 6),
            Text('أضف للقائمة', style: css(15.2, FontWeight.w800, Colors.white, 22)),
          ]),
        ),
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      add,
      if (_lines.isEmpty) _none('اكتب اسم المادة فوق، وبعدها العدد والسعر، واضغط Enter.'),
      for (final l in _lines) _tableRow(s, l),
    ]);
  }

  String _sumOf(_Line l) => fmtNum(entryQty(l.toJson()) * floatOf(_amount(l.cost)));

  Widget _mini(_Line l) {
    final cost = floatOf(_amount(l.cost));
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '${entryQty(l.toJson())} × ${cost > 0 ? fmtNum(cost) : '⚠ بلا سعر'} = '),
        TextSpan(text: _sumOf(l), style: css(13.76, FontWeight.w800, wNavy)),
      ]),
      maxLines: 1,
      style: css(12.48, FontWeight.w400, wSec),
    );
  }

  Widget _tableRow(AppState s, _Line l) {
    final p = s.product('${l.pid}');
    final name = p == null ? 'مادة غير موجودة' : s.forms.dispName(p);
    final exp = TextEditingController(text: expShow(l.expiry));
    Widget cell(String label, Widget field) => Expanded(child: _label(label, field, gap: 3, size: 12, weight: FontWeight.w700, color: wMute, align: TextAlign.center));
    return Container(
      key: Key('line-${l.pid}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: l.open ? const EdgeInsets.all(8) : const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: l.open ? wNavy : wLine)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          key: Key('line-open-${l.pid}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => l.open = !l.open),
          child: Row(children: [
            SizedBox(width: 14, child: WebIc(l.open ? 'lu_chevron_down' : 'lu_chevron_right', size: 14, color: _green)),
            const SizedBox(width: 8),
            Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(16, FontWeight.w700, _ink, 22))),
            const SizedBox(width: 8),
            _mini(l),
            const SizedBox(width: 8),
            _retButton('line-ret-${l.pid}'),
            const SizedBox(width: 8),
            _x(() => _remove(l, name), 'line-del-${l.pid}'),
          ]),
        ),
        if (l.open) ...[
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            cell('عدد', _input(l.qty, 'qty-${l.pid}', number: true, align: TextAlign.center)),
            const SizedBox(width: 6),
            cell('بونص', _input(l.bonus, 'bonus-${l.pid}', number: true, hint: '0', align: TextAlign.center)),
            const SizedBox(width: 6),
            cell('سعر الشراء', _input(l.cost, 'cost-${l.pid}', number: true, align: TextAlign.center)),
            const SizedBox(width: 6),
            cell(
              'انتهاء',
              _input(exp, 'exp-${l.pid}', ltr: true, hint: 'MMYY', align: TextAlign.center, onChanged: (v) {
                l.expiry = expParse(v);
                AppScope.read(context).purchases.writeDraft(_draft());
              }),
            ),
          ]),
          const SizedBox(height: 6),
          _bcRow(l),
        ],
      ]),
    );
  }

  /// «احتساب البونص من الكلفة»: not in this app yet, so always off.
  Widget _bcRow(_Line l, {bool card = false}) => _check('bc-${l.pid}', card ? 'احتساب البونص من الكلفة (يخفّض سعر القطعة ولا يُسجَّل في سجل البونص)' : 'احتساب البونص من الكلفة (لا يُسجَّل في سجل البونص)', false, () => notBuilt(context, 'احتساب البونص من الكلفة'));

  /// The cards (puRenderItems).
  Widget _cards(AppState s) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_lines.isEmpty) _none('ابحث عن دواء أو امسح باركوده لإضافته إلى الفاتورة الواردة.'),
        for (final l in _lines) _cardOf(s, l),
      ]);

  Widget _month(String value, String key, ValueChanged<String> set) => Box(
        key: Key(key),
        height: 48,
        color: Colors.white,
        border: wControl,
        radius: 12,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        onTap: () async {
          FocusScope.of(context).unfocus();
          final e = await pickMonth(context, value, AppScope.read(context).today);
          if (e == null || !mounted) return;
          set(e);
          _changed();
        },
        child: Row(textDirection: TextDirection.ltr, children: [
          Text(value.isEmpty ? '----/--' : value, textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, value.isEmpty ? wMute : _ink)),
          const Spacer(),
          const WebIc('lu_calendar_days', size: 16, color: _ink),
        ]),
      );

  Widget _grid(List<Widget> cells) {
    final rows = <Widget>[];
    for (var i = 0; i < cells.length; i += 2) {
      rows.add(Padding(
        padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: cells[i]), const SizedBox(width: 8), Expanded(child: i + 1 < cells.length ? cells[i + 1] : const SizedBox())]),
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }

  Widget _cardOf(AppState s, _Line l) {
    final p = s.product('${l.pid}');
    final name = p == null ? 'مادة غير موجودة' : s.forms.dispName(p);
    final it = l.toJson();
    final mode = p == null ? 'manual' : entryMode(it, p);
    final computed = p == null ? 0 : entryNewPrice(it, p, s.pricing);
    final cost = floatOf(_amount(l.cost));
    final sell = mode == 'syndicate' || mode == 'percent' ? computed : (floatOf(_amount(l.price)) > 0 ? floatOf(_amount(l.price)) : floatOf(p?['price']));
    final sub = p == null ? '' : [str(p['brand']), str(p['meta']), 'بالمخزن ${stockLabel(p)}'].where((x) => x.isNotEmpty).join(' · ');
    Widget field(String label, Widget f) => _label(label, f);
    const modes = [('manual', 'تسعيرة وزارة الصحة (الملصق)'), ('free', 'يدوي'), ('syndicate', 'حسب كتاب نقابة الصيادلة'), ('percent', 'بنسبة مئوية أدخلها (سعر الشراء + %)')];
    return Container(
      key: Key('line-${l.pid}'),
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: const BorderDirectional(start: BorderSide(color: Color(0xFF10B981), width: 4)),
        boxShadow: [cssShadow(const Color(0x140F1C38), 0, 1, 3)],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          key: Key('line-open-${l.pid}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => l.open = !l.open),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: l.open ? const BoxDecoration(color: Color(0xFFECFDF5), border: Border(bottom: BorderSide(color: Color(0xFFD1FAE5)))) : null,
            child: Row(children: [
              SizedBox(width: 14, child: WebIc(l.open ? 'lu_chevron_down' : 'lu_chevron_right', size: 14, color: _green)),
              const SizedBox(width: 8),
              Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14.08, FontWeight.w800, _ink, 20))),
              const SizedBox(width: 8),
              _mini(l),
              const SizedBox(width: 8),
              _retButton('line-ret-${l.pid}'),
              const SizedBox(width: 8),
              _x(() => _remove(l, name), 'line-del-${l.pid}', size: 28),
            ]),
          ),
        ),
        if (l.open)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Container(width: 44, height: 44, decoration: BoxDecoration(color: const Color(0xFFEEF2F8), borderRadius: BorderRadius.circular(10), border: Border.all(color: wLine)), child: const Center(child: WebIc('lu_pill', size: 22, color: wMute))),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: css(15.2, FontWeight.w700, _ink, 22)),
                    if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w400, wMute, 18)),
                  ]),
                ),
              ]),
              const SizedBox(height: 8),
              _grid([
                field('العدد (عبوة)', _input(l.qty, 'qty-${l.pid}', number: true)),
                field('بونص (مجاني)', _input(l.bonus, 'bonus-${l.pid}', number: true, hint: '0')),
                field('سعر الشراء', _input(l.cost, 'cost-${l.pid}', number: true)),
                field('تاريخ الانتهاء', _month(l.expiry, 'expm-${l.pid}', (e) => l.expiry = e)),
                field('رقم الدفعة (اختياري)', _input(l.batch, 'batch-${l.pid}', ltr: true)),
              ]),
              for (var j = 0; j < l.extra.length; j++)
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: wSoftLine)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text('دفعة ${j + 2}', style: css(13.12, FontWeight.w700, _ink, 20))),
                      _x(() async {
                        final b = l.extra[j];
                        if ((int.tryParse(_count(b.qty)) ?? 0) > 0 || b.expiry.isNotEmpty || b.batch.text.trim().isNotEmpty) {
                          if (!await appConfirm(context, title: 'حذف هذه الدفعة؟', text: 'دفعة ${j + 2}', confirm: 'حذف', cancel: 'رجوع') || !mounted) return;
                        }
                        l.extra.removeAt(j);
                        _changed();
                      }, 'xdel-${l.pid}-$j'),
                    ]),
                    const SizedBox(height: 6),
                    _grid([
                      field('العدد (عبوة)', _input(l.extra[j].qty, 'xq-${l.pid}-$j', number: true)),
                      field('تاريخ الانتهاء', _month(l.extra[j].expiry, 'xe-${l.pid}-$j', (e) => l.extra[j].expiry = e)),
                    ]),
                    const SizedBox(height: 8),
                    field('رقم الدفعة (اختياري)', _input(l.extra[j].batch, 'xb-${l.pid}-$j', ltr: true)),
                  ]),
                ),
              GestureDetector(
                key: Key('line-more-${l.pid}'),
                onTap: () {
                  l.extra.add(_Batch());
                  _changed();
                },
                child: CustomPaint(
                  foregroundPainter: const _DashedBox(wNavy, 10),
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    height: 44,
                    alignment: Alignment.center,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [const WebIc('lu_plus', size: 16), const SizedBox(width: 6), Text('دفعة بانتهاء آخر لنفس المادة', style: css(14, FontWeight.w800, wNavy, 20))]),
                  ),
                ),
              ),
              _bcRow(l, card: true),
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFF6F8FC), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE5EAF2))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  field(
                    'طريقة تسعير البيع',
                    PickField(key: Key('mode-${l.pid}'), label: modes.firstWhere((m) => m.$1 == mode).$2, options: [for (final m in modes) (m.$1, m.$2)], value: mode, onPicked: (v) {
                      l.mode = v;
                      if (v == 'percent' && l.markup.text.isEmpty && p != null) l.markup.text = str(entryMarkup(const {}, p));
                      _changed();
                    }),
                  ),
                  if (mode == 'percent') ...[const SizedBox(height: 8), field('نسبة الإضافة على سعر الشراء (%)', _input(l.markup, 'markup-${l.pid}', number: true, hint: 'مثال: 25'))],
                  if (mode == 'manual' || mode == 'free') ...[
                    const SizedBox(height: 8),
                    field('سعر البيع المطبوع على الملصق${p != null && floatOf(p['price']) > 0 ? ' (الحالي ${fmtNum(p['price'])})' : ''}', _input(l.price, 'price-${l.pid}', number: true, hint: 'اتركه فارغاً للإبقاء على السعر الحالي')),
                  ],
                  if (mode == 'syndicate' || mode == 'percent') ...[const SizedBox(height: 8), Text('سعر البيع: ${fmtNum(computed)} د.ع', key: Key('computed-${l.pid}'), style: css(12.8, FontWeight.w400, wLabel, 21.76))],
                  if (sell > 0 && cost > 0)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(color: sell < cost ? const Color(0xFFFEE2E2) : const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(10)),
                      child: Text('الربح للقطعة: ${fmtNum((sell - cost).round())} د.ع (${((sell - cost) / sell * 100).toStringAsFixed(1)}٪)', style: css(13.44, FontWeight.w700, sell < cost ? const Color(0xFF991B1B) : _green, 20)),
                    ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text.rich(
                  TextSpan(children: [const TextSpan(text: 'المجموع: '), TextSpan(text: _sumOf(l), style: css(15.2, FontWeight.w700, wNavy)), const TextSpan(text: ' د.ع')]),
                  textAlign: TextAlign.left,
                  style: css(13.12, FontWeight.w400, _labelInk, 20),
                ),
              ),
            ]),
          ),
      ]),
    );
  }

  /// .pu-totals: the two figures, opening onto the return, the net and the paid.
  Widget _totals() {
    final d = _draft();
    final total = entryTotal(d), net = _net(d);
    final paid = _cash ? net : floatOf(d['paid']);
    final rem = net - paid > 0 ? net - paid : 0.0;
    final cashPaid = TextEditingController(text: net > 0 ? jsStr(tidy(net)) : '');
    Widget cell(String label, String value, [Color color = _ink]) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w700, wMute, 18)),
            const SizedBox(height: 2),
            Text(fmtNum(value), maxLines: 1, style: css(16, FontWeight.w800, color, 24)),
          ]),
        );
    Widget row(String label, Widget end) => Row(children: [Expanded(child: Text(label, style: css(14.4, FontWeight.w800, _ink, 21))), const SizedBox(width: 10), end]);
    return _card(key: const Key('pe-totals'), [
      GestureDetector(
        key: const Key('pe-totals-open'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _totalsOpen = !_totalsOpen),
        child: Row(children: [
          cell('مجموع الفاتورة', '$total'),
          const SizedBox(width: 10),
          cell('المتبقي للمذخر (دين)', '$rem', const Color(0xFFB45309)),
          const SizedBox(width: 10),
          WebIc(_totalsOpen ? 'lu_chevron_up' : 'lu_chevron_down', size: 16, color: _ink),
        ]),
      ),
      if (_totalsOpen) ...[
        const SizedBox(height: 8),
        const DottedLine(),
        const SizedBox(height: 8),
        row('مبلغ الاسترجاع', SizedBox(width: 140, child: _input(_ret, 'pe-return', number: true, hint: '0', ltr: true))),
        const SizedBox(height: 6),
        row('الصافي بعد الاسترجاع', Text(fmtNum(net), key: const Key('pe-net'), style: css(14.4, FontWeight.w800, wNavy, 21))),
        const SizedBox(height: 6),
        row('المبلغ المدفوع الآن', SizedBox(width: 140, child: _cash ? _input(cashPaid, 'pe-paid', number: true, ltr: true, enabled: false) : _input(_paid, 'pe-paid', number: true, hint: '0', ltr: true))),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final header = WebHeader(title: 'الوارد من المذاخر', icon: const WebIc('lu_truck', size: 20.16, color: wTitle), actions: headerTools(context));
    if (!s.isOwner) {
      final none = _none('إدخال القوائم للمدير فقط');
      return widget.embedded ? none : Scaffold(backgroundColor: wBarBg, body: Column(children: [header, none]));
    }
    final d = s.purchases.data;
    final names = d == null ? const <String>[] : (d.names.values.where((n) => n.trim().isNotEmpty).toSet().toList()..sort());
    final blocked = _blocked(s);
    final table = s.purchaseView != 'cards';
    final children = <Widget>[
      _form(s, names),
      _search(s),
      if (_lines.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(2, 4, 2, 8), child: Text('عدد المواد في الفاتورة: ${_lines.length}', key: const Key('pe-count'), style: css(14.4, FontWeight.w900, _green, 21))),
      _viewBar(s, table),
      if (table) _table(s) else _cards(s),
      _totals(),
      _label('ملاحظات', _input(_notes, 'pe-notes', lines: 2, height: null)),
      const SizedBox(height: 10),
      if (blocked != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(blocked, key: const Key('pe-blocked'), textAlign: TextAlign.center, style: css(13.6, FontWeight.w800, wAmber, 20))),
      Container(
        color: const Color(0xFFE8ECF3),
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Opacity(
            opacity: _saving || blocked != null ? .5 : 1,
            child: Box(
              key: const Key('pe-save'),
              height: 44,
              color: wGold,
              border: wGold,
              radius: 12,
              onTap: _saving || blocked != null ? null : _save,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const WebIc('lu_circle_check', size: 18),
                const SizedBox(width: 6),
                Text('حفظ الوارد وإضافته للمخزن', style: css(13.6, FontWeight.w800, wNavy, 20)),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Box(
            key: const Key('pe-clear'),
            height: 44,
            color: Colors.white,
            border: wSoftLine,
            radius: 12,
            onTap: _saving ? null : _clear,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const WebIc('lu_plus', size: 16),
              const SizedBox(width: 6),
              Text('جديد', style: css(13.6, FontWeight.w800, wNavy, 20)),
            ]),
          ),
        ]),
      ),
    ];
    final list = ListView.builder(
      key: const Key('pe-list'),
      padding: EdgeInsets.fromLTRB(10, 10, 10, 24 + (widget.embedded ? 0 : MediaQuery.paddingOf(context).bottom)),
      itemCount: children.length,
      itemBuilder: (c, i) => children[i],
    );
    // nothing on the page answers while the save is in flight, the header too
    final body = AbsorbPointer(absorbing: _saving, child: list);
    if (widget.embedded) return PopScope(canPop: !_saving, child: body);
    return AbsorbPointer(
      absorbing: _saving,
      child: PopScope(canPop: !_saving, child: Scaffold(backgroundColor: wBarBg, body: Column(children: [header, Expanded(child: list)]))),
    );
  }
}

/// A dashed border of the web's «＋ دفعة بانتهاء آخر» (1.5px dashed).
class _DashedBox extends CustomPainter {
  const _DashedBox(this.color, this.radius);
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(.75, 6.75, size.width - 1.5, size.height - 13.5), Radius.circular(radius));
    final path = Path()..addRRect(r);
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBox old) => false;
}

/// The web's 1px dashed rule.
class DottedLine extends StatelessWidget {
  const DottedLine({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(height: 1, width: double.infinity, child: CustomPaint(painter: _Dash()));
}

class _Dash extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = wSoftLine;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 3, 1), p);
    }
  }

  @override
  bool shouldRepaint(_Dash old) => false;
}
