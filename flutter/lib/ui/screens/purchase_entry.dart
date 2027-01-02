// «وارد جديد» (admin.html #puPane-new, purchase.js puInitNew…puSave0,
// purchase2.js the quick table), laid out and measured from the web's own page
// (parity/audit/states.js in_*, gated by parity/audit/gate.py). The one change
// is Saad's: the section's tabs sit at the bottom (purchases.dart), so the page
// begins under the header. A list is saved online only, in one transaction;
// the draft stays on the phone until the server has it.
import 'followups.dart' show fuAfterPurchase;
import '../web/date_pick.dart';
import '../web/drop_list.dart';
import 'dart:async';
import 'dart:convert' show jsonEncode;
import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/quick.dart';
import '../../core/customers.dart' show parseAmount;
import '../../core/js.dart';
import '../../core/purchase_entry.dart';
import '../../core/purchases.dart';
import '../../core/stock.dart' show stockLabel, hasRetail;
import '../../core/pricing.dart' show markupCalc, syndCalc, subPriceCalc;
import '../../core/stock_edit.dart' show canonJson;
import '../../data/remote_source.dart';
import '../app_state.dart';
import '../selling.dart';
import '../web/css.dart';
import '../web/header.dart';
import '../web/dialogs.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../widgets/common.dart';
import 'scanner.dart' show scanCode, ScannerScreen;
import 'stock_forms.dart' show EditItemScreen, NewItemScreen, pickMonth;
import '../../core/new_item.dart' show deptList, subsFor;
import '../../core/barcode.dart' show parseGS1, cleanBarcode;
import 'calc.dart' show syndBookText;
import '../stock_changes.dart';
import '../list_edits.dart';
import '../web/tools.dart' show headerTools;
import 'purchase_return_new.dart' show showReturnNew;
import 'purchase_import.dart';
import '../../core/imp_core.dart' show impApplyRows;
import '../web/card_count.dart';
import '../web/tab_strip.dart';

/// Digits as typed (Arabic too) for the web's parsers.
String _digits(String text) => String.fromCharCodes([
      for (final c in text.trim().runes) c >= 0x660 && c <= 0x669 ? 48 + c - 0x660 : (c >= 0x6F0 && c <= 0x6F9 ? 48 + c - 0x6F0 : (c == 0x66B ? 46 : c)),
    ]);

String _amount(TextEditingController c) {
  if (c.text.trim().isEmpty) return '';
  final v = parseAmount(c.text);
  return v >= 0 ? jsStr(tidy(v)) : _digits(c.text);
}

/// parseInt, as the web reads its number fields: «1.5» is 1, words are nothing.
String _count(TextEditingController c) {
  final m = RegExp(r'^\s*(\d+)').firstMatch(_digits(c.text));
  return m == null ? '' : '${int.parse(m[1]!)}';
}

TextEditingController _text(Object? v) => TextEditingController(text: str(v));

/// ptExpParse: 0627, 06/27 or 6/2027 → 2027-06.
String expParse(String text) {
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

/// ptExpShow: 2029-03 → 03/29.
String expShow(String e) => RegExp(r'^\d{4}-\d{2}$').hasMatch(e) ? '${e.substring(5)}/${e.substring(2, 4)}' : '';

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// An <input type="month"> as Chrome draws it: «March 2029», or dashes.
String monthShow(String e) => RegExp(r'^\d{4}-\d{2}$').hasMatch(e) ? '${_months[int.parse(e.substring(5)) - 1]} ${e.substring(0, 4)}' : '--------- ----';

class _Batch {
  _Batch([Json? b])
      : qty = _text(b?['q']),
        batch = _text(b?['batch']),
        expiry = str(b?['expiry']);
  final TextEditingController qty, batch;
  String expiry;
}

class _Line {
  _Line(this.pid, [Json? it])
      : qty = _text(it == null ? '' : ((it['xb'] as List?)?.isNotEmpty == true ? it['q0'] : it['qty'])),
        bonus = _text(it?['bonus']),
        cost = _text(it?['cost']),
        batch = _text(it?['batch']),
        price = _text(it?['pprice']),
        markup = _text(it?['pmarkup']),
        expiry = str(it?['expiry']),
        mode = truthy(it?['pmode']) ? jsStr(it!['pmode']) : null,
        bc = truthy(it?['bc']),
        ret = intOf(it?['ret']),
        open = truthy(it?['open']),
        ropen = truthy(it?['ropen']),
        rsc = it != null && it.containsKey('rsc') ? _text(it['rsc']) : null,
        rst = it != null && it.containsKey('rst') ? _text(it['rst']) : null,
        rsp = it != null && it.containsKey('rsp') ? _text(it['rsp']) : null,
        name = str(it?['name']),
        mkSet = it != null && it['pmarkup'] != null && str(it['pmarkup']).isNotEmpty,
        extra = [for (final b in (it?['xb'] as List? ?? const [])) _Batch((b as Map).cast<String, dynamic>())];
  final int pid;
  final TextEditingController qty, bonus, cost, batch, price, markup;

  /// it.name: the item's full name for a card add, its bare name for a table add.
  String name;

  /// it.pmarkup was set (typed, or the mode turned to percent); the box shows
  /// the item's own markup until then (puMk), the hint only what was set.
  bool mkSet;
  String expiry;

  /// Chosen here; null: the item's own.
  String? mode;
  final List<_Batch> extra;

  /// «احتساب البونص من الكلفة», the «مردود» count, open in the table and the
  /// cards, the parts open, marked for a missing date.
  bool bc, open, ropen, expAsk = false;
  int ret;

  /// The parts as typed on the card (null: the item's own).
  TextEditingController? rsc, rst, rsp;

  Json toJson() => {
        'pid': pid,
        if (name.isNotEmpty) 'name': name,
        if (extra.isEmpty) 'qty': _count(qty) else 'q0': _count(qty),
        'bonus': _count(bonus),
        'cost': _amount(cost),
        'expiry': expiry,
        'batch': batch.text.trim(),
        if (extra.isNotEmpty) 'xb': [for (final b in extra) {'q': _count(b.qty), 'expiry': b.expiry, 'batch': b.batch.text.trim()}],
        if (mode != null) 'pmode': mode,
        if (mkSet && markup.text.trim().isNotEmpty) 'pmarkup': _amount(markup),
        if (price.text.trim().isNotEmpty) 'pprice': _amount(price),
        if (bc) 'bc': true,
        if (ret > 0) 'ret': ret,
        if (open) 'open': true,
        if (ropen) 'ropen': true,
        if (rsc != null) 'rsc': _digits(rsc!.text),
        if (rst != null) 'rst': rst!.text.trim(),
        if (rsp != null) 'rsp': _amount(rsp!),
      };
}

/// The end of [text] that fits [width], «…» before it: CSS text-overflow in an
/// RTL box over LTR words clips their start.
String _cutStart(String text, TextStyle style, double width) {
  double w(String t) => (TextPainter(text: TextSpan(text: t, style: style), textDirection: TextDirection.ltr, maxLines: 1)..layout()).width;
  if (w(text) <= width) return text;
  var i = 0;
  while (i < text.length && w('…${text.substring(i)}') > width) {
    i++;
  }
  return '…${text.substring(i)}';
}

/// ptRet: how many of a line go back to the supplier. Null: «رجوع».
Future<int?> _askReturn(BuildContext context, String name, int now, int max) async {
  final v = await webInput(context,
      title: 'مردود «$name»',
      label: 'العدد المراد إرجاعه للمذخر (0 = إلغاء الإرجاع)',
      value: '$now',
      confirm: 'تعيين',
      cancel: 'رجوع',
      keyPrefix: 'ret',
      check: (t) => (int.tryParse(_digits(t)) ?? 0) > max ? 'أكبر من عدد الفاتورة' : null);
  if (v == null) return null;
  final n = int.tryParse(_digits(v)) ?? 0;
  return n < 0 ? 0 : n;
}

class PurchaseEntryScreen extends StatefulWidget {
  const PurchaseEntryScreen({super.key, this.embedded = false, this.onEdited, this.onGift, this.swap, this.onSwapSaved});

  /// The list of a replacement received for «الاستبدال» (fuloan.js): it starts
  /// from this, has no bonus or returns, and leaves the page's own draft alone.
  final Json? swap;

  /// It was saved (or kept on the phone to go up): its id, number and total.
  final void Function(String id, String no, num net)? onSwapSaved;

  /// The pane of the incoming section's «وارد جديد», under its header and
  /// above its bar; otherwise a page of its own.
  final bool embedded;

  /// An edited list was saved: back to «الفواتير» (puTab('log')).
  final VoidCallback? onEdited;

  /// A gift list saved, cancelled or its edit dropped: to «البونص» (puTab('bonus')).
  final VoidCallback? onGift;
  @override
  State<PurchaseEntryScreen> createState() => _PurchaseEntryState();
}

class _PurchaseEntryState extends State<PurchaseEntryScreen> {
  final _supplier = TextEditingController(), _no = TextEditingController(), _paid = TextEditingController(), _notes = TextEditingController(), _find = TextEditingController();
  final _lines = <_Line>[];
  final _ret = TextEditingController(), _ptName = TextEditingController(), _ptBrand = TextEditingController(), _ptQty = TextEditingController(), _ptBonus = TextEditingController(), _ptCost = TextEditingController(), _ptExp = TextEditingController();
  final _supplierFocus = FocusNode(), _findFocus = FocusNode(), _ptNameFocus = FocusNode(), _ptBrandFocus = FocusNode(), _ptQtyFocus = FocusNode(), _ptBonusFocus = FocusNode(), _ptCostFocus = FocusNode(), _ptExpFocus = FocusNode();
  final _items = ScrollController();
  bool _cash = false, _stmt = false, _useEntry = false, _saving = false, _loaded = false, _totalsOpen = false;

  /// «قائمة بونص (إدخال كامل)» (pu.gift): free items only, in the stock and
  /// the bonus record, not in the purchases nor their accounts.
  bool _gift = false;

  /// The quick table's chosen item, or «مادة جديدة» (ptNewMode).
  Json? _ptPick;
  bool _ptNew = false;
  late String _uid;
  late String _date;

  /// «تعديل الفاتورة» (puEdit): the list being edited, and its paid amount
  /// when the edit began.
  String? _editId;
  Object? _paidWas;

  /// «استيراد فاتورة المذخر»: the draft was read (a shared file waits for it),
  /// and a shared file kept until a supplier is typed.
  bool _draftRead = false;
  String? _held;

  String _newUid() {
    final r = Random.secure();
    const abc = '0123456789abcdefghijklmnopqrstuvwxyz';
    return 'u${AppScope.read(context).clock().millisecondsSinceEpoch.toRadixString(36)}${[for (var i = 0; i < 4; i++) abc[r.nextInt(36)]].join()}';
  }

  void _fill(Json? d) {
    // an emptied replacement list keeps its warehouse, number and «نقدي»
    d ??= widget.swap;
    final s = AppScope.read(context);
    final t = s.today;
    _uid = str(d?['uid']).isEmpty ? _newUid() : str(d!['uid']);
    _editId = str(d?['editId']).isEmpty ? null : str(d!['editId']);
    _paidWas = d?['paidWas'];
    _gift = truthy(d?['gift']);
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
    // back on screen: a shared file may be waiting
    if (_loaded && ImportShare.file.value != null) _shared();
    if (_loaded && app.savedList == 'pu$_uid') {
      // the answer came late, with this screen open: nothing of it is kept
      _fill(null);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) appToast(context, 'تأكد حفظ القائمة السابقة');
      });
    }
    if (_loaded) return;
    _loaded = true;
    _fill(widget.swap);
    if (widget.swap != null) return;
    ImportShare.file.addListener(_shared);
    final s = AppScope.read(context);
    s.purchases.readDraft().then((d) {
      if (!mounted) return;
      _draftRead = true;
      // saved after all (the answer was lost): nothing of it is kept
      if (d != null && str(d['editId']).isEmpty && s.purchases.data?.list(purchaseId(d)) != null) {
        _keep(s, null);
      } else if (d != null) {
        setState(() => _fill(d));
      }
      _shared();
    });
  }

  /// A picture or PDF shared to the app: imported here once this page is on
  /// screen with its draft read.
  void _shared() {
    if (!mounted || !_draftRead || ModalRoute.of(context)?.isCurrent == false) return;
    final path = ImportShare.file.value;
    if (path == null) return;
    ImportShare.file.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _import(AppScope.read(context), file: path);
    });
  }

  Json _draft() => {
        'uid': _uid,
        if (_editId != null) ...{'editId': _editId, 'paidWas': _paidWas},
        if (_gift) 'gift': true,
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

  Future<void> _keep(AppState s, Json? draft) async {
    if (widget.swap == null) await s.purchases.writeDraft(draft);
  }

  /// puChanged: the figures again, and the draft kept on the phone.
  void _changed() {
    setState(() {});
    _keep(AppScope.read(context), _draft());
  }

  void _warn(String t) => webToast(context, t, kind: SheetKind.warning, ms: 1800);

  Future<bool> _ask(String title, String? text, String confirm, {SheetKind kind = SheetKind.question, String cancel = 'رجوع'}) async =>
      await webSheet(context, kind: kind, title: title, text: text, confirm: confirm, cancel: cancel) == 'ok';

  /// «＋ جديد» (puNew): asked only when something was typed.
  Future<void> _clear() async {
    // puNew: an edit is dropped without a question
    final has = _editId == null && (_lines.isNotEmpty || _supplier.text.trim().isNotEmpty || _no.text.trim().isNotEmpty);
    if (has && (!await _ask('وارد جديد؟', 'سيتم مسح البيانات الحالية.', 'نعم', cancel: 'إلغاء') || !mounted)) return;
    // a new gift list stays a gift list
    final gift = _gift && _editId == null;
    await _keep(AppScope.read(context), gift ? {'gift': true} : null);
    if (mounted) setState(() => _fill(gift ? {'gift': true} : null));
  }

  /// puGiftToNormal: «وارد عادي».
  Future<void> _toNormal() async {
    if (_lines.isNotEmpty && (!await _ask('الرجوع للوارد العادي؟', 'ستُمسح قائمة البونص الحالية غير المحفوظة.', 'نعم', kind: SheetKind.danger) || !mounted)) return;
    await _keep(AppScope.read(context), null);
    if (mounted) setState(() => _fill(null));
  }

  /// puGiftCancel: «حذف القائمة» of a gift list being edited (puCancel).
  Future<void> _giftCancel() async {
    final s = AppScope.read(context);
    final id = _editId;
    final r = id == null ? null : s.purchases.data?.list(id);
    if (r == null || truthy(r['cancelled'])) return;
    if (!await _ask('إلغاء الوارد؟', 'ستُنقص الكميات المضافة من المخزن ويُلغى مبلغها من المستحقات.', 'نعم، إلغاء', kind: SheetKind.danger) || !mounted) return;
    final blocked = s.listEditBlocked;
    if (blocked != null) return webAlert(context, blocked);
    // lgGuardClosed
    final m = puMonthOf(r);
    if (s.purchases.data?.closed.contains(m) == true) {
      final p = m.split('-');
      if (!await _ask('الشهر مُغلق', 'شهر ${p.length == 2 ? '${p[1]}/${p[0]}' : m} مُغلق (أُرسل للحسابات). تعديله يغيّر ما أُرسل. هل تريد المتابعة؟', 'متابعة', kind: SheetKind.warning, cancel: 'إلغاء') || !mounted) return;
    }
    final why = await s.busy(() => s.listCancel(id!));
    if (!mounted) return;
    if (why != null) return webAlert(context, why);
    await _keep(s, null);
    if (!mounted) return;
    setState(() => _fill(null));
    widget.onGift?.call();
  }

  /// puCancelEdit.
  Future<void> _cancelEdit() async {
    if (!await _ask('إلغاء التعديل؟', 'ستضيع كل التغييرات غير المحفوظة على هذه الفاتورة.', 'إلغاء التعديل', kind: SheetKind.danger) || !mounted) return;
    final gift = _gift;
    await _keep(AppScope.read(context), null);
    if (!mounted) return;
    setState(() => _fill(null));
    if (gift) widget.onGift?.call();
  }

  String? _blocked(AppState s) {
    if (!s.isOwner) return 'إدخال القوائم للمدير فقط';
    if (!s.outbox.sellingEnabled) return 'الكتابة متوقفة. فعّلها من الإعدادات.';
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

  double _net(Json draft) {
    final n = entryTotal(draft) - floatOf(draft['returnAmt']);
    return n > 0 ? n : 0;
  }

  /// puNoExpOf: an item that has a date, none typed, and a count or bonus.
  bool _noExp(AppState s, _Line l) {
    final p = s.product('${l.pid}');
    final bonus = (int.tryParse(_count(l.bonus)) ?? 0) > 0;
    return p != null && !truthy(p['noExp']) && l.expiry.trim().isEmpty && (_gift ? bonus : (int.tryParse(_count(l.qty)) ?? 0) > 0 || bonus);
  }

  /// puExpAsk: null to go back, else the items ticked «بلا تاريخ فعلاً».
  Future<List<int>?> _askNoExp(AppState s, List<_Line> miss) async {
    final ticked = <int>{};
    final shown = miss.take(8).toList(), more = miss.length - shown.length;
    final v = await webSheet(
      context,
      kind: SheetKind.warning,
      title: 'مواد بلا تاريخ نفاذ',
      body: StatefulBuilder(
        builder: (c, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('هذه المواد لا تحمل تاريخ نفاذ. إن كانت فعلاً بلا تاريخ فعّل «بلا تاريخ فعلاً» ولن يُسأل عنها مرة أخرى.', style: css(14, FontWeight.w400, wSub, 24.5)),
          const SizedBox(height: 12),
          // .pu-ne-row: a line under each, 8 px between them (the box's gap)
          for (final (i, l) in shown.indexed)
            Container(
              margin: EdgeInsets.only(top: i == 0 ? 0 : 8),
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: wLine))),
              child: Row(children: [
                // it.name: the item's full name for a card add, its bare name for a table add
                Expanded(child: Text(l.name.isNotEmpty ? l.name : str(s.product('${l.pid}')?['name']), maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(14, FontWeight.w700, wSub, 24.5))),
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                  Text('بلا تاريخ فعلاً', style: css(12.8, FontWeight.w800, _labelInk, 19.2)),
                  const SizedBox(height: 8.2),
                  WebSwitch(key: Key('ne-${l.pid}'), on: ticked.contains(l.pid), onTap: () => set(() => ticked.contains(l.pid) ? ticked.remove(l.pid) : ticked.add(l.pid))),
                ]),
              ]),
            ),
          if (more > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('و$more مواد أخرى.', style: css(12.8, FontWeight.w400, wMute, 19))),
        ]),
      ),
      confirm: 'حفظ كما هي',
      deny: 'رجوع لإكمال التواريخ',
    );
    return v == 'ok' ? ticked.toList() : null;
  }

  /// puPriceReview: keep the old stock at its price, or move all of it to the
  /// new one. Null: go back.
  Future<Map<int, String>?> _reviewPrices(AppState s, List<({int pid, Json product, num oldPrice, num newPrice})> rows) async {
    final choice = {for (final r in rows) r.pid: 'keep'};
    final v = await webSheet(
      context,
      kind: SheetKind.question,
      title: 'مراجعة أسعار الوارد',
      body: StatefulBuilder(
        builder: (c, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final t in const ['إبقاء: القديم بسعره والوارد بالجديد', 'استبدال: كل المخزون بالسعر الجديد']) Text(t, style: css(14, FontWeight.w400, wMute, 25.5)),
          for (final r in rows) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12), border: Border.all(color: wControl)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                LayoutBuilder(builder: (c, box) {
                  final st = css(14, FontWeight.w700, wSub, 24.5);
                  return Text(_cutStart(s.forms.dispName(r.product), st, box.maxWidth), maxLines: 1, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: st);
                }),
                const SizedBox(height: 4),
                Text('${batchWords({'q': intOf(r.product['qty']), 'l': intOf(r.product['loose'])}, r.product)} قديمة • ${fmtNum(r.oldPrice)} ← ${fmtNum(r.newPrice)}',
                    // the arrow's font is taller: the line keeps the web's 21.2
                    strutStyle: const StrutStyle(fontSize: 12.48, height: 21.2 / 12.48, forceStrutHeight: true, leadingDistribution: TextLeadingDistribution.even),
                    style: css(12.48, FontWeight.w600, wMute, 21.2)),
                const SizedBox(height: 4),
                Row(children: [
                  for (final (m, t) in const [('keep', 'إبقاء القديم'), ('replace', 'استبدال بالجديد')]) ...[
                    if (m == 'replace') const SizedBox(width: 6),
                    Expanded(
                      child: Box(
                        key: Key('$m-${r.pid}'),
                        height: 48,
                        radius: 12,
                        color: choice[r.pid] == m ? wPop : Colors.white,
                        border: choice[r.pid] == m ? wPop : wControl,
                        onTap: () => set(() => choice[r.pid] = m),
                        child: Text(t, style: css(14, FontWeight.w800, choice[r.pid] == m ? Colors.white : wPop, 21)),
                      ),
                    ),
                  ],
                ]),
              ]),
            ),
          ],
        ]),
      ),
      confirm: 'اعتماد',
      cancel: 'رجوع',
    );
    return v == 'ok' ? choice : null;
  }

  Future<void> _trySave() async {
    // the page may leave once saved: the return form opens over the app
    final s = AppScope.read(context);
    final draft = _draft();
    final gift = _gift;
    // puSave0: the lines with a count or a bonus (a gift: with a bonus)
    draft['items'] = [for (final it in draftItems(draft)) if (gift ? intOf(it['bonus']) > 0 : entryQty(it) > 0 || intOf(it['bonus']) > 0) it];
    // a gift's number, when none is typed: BONUS-<date>-<the clock's last 4 digits>
    if (gift && str(draft['no']).isEmpty) {
      final ms = '${s.clock().millisecondsSinceEpoch}';
      draft['no'] = 'BONUS-$_date-${ms.substring(ms.length - 4)}';
    }
    final items = draftItems(draft);
    final supplier = str(draft['supplier']), no = str(draft['no']);
    if (supplier.isEmpty) return webAlert(context, gift ? 'اكتب اسم المذخر أو المندوب' : 'اكتب اسم المذخر');
    if (no.isEmpty) return webAlert(context, 'اكتب رقم فاتورة المذخر');
    if (items.isEmpty) return webAlert(context, gift ? 'أضف مادة واحدة على الأقل مع عدد البونص' : 'أضف مادة واحدة على الأقل بعدد صحيح');
    if (widget.swap != null && items.any((it) => intOf(it['bonus']) > 0 || intOf(it['ret']) > 0)) return webAlert(context, 'وارد الاستبدال بلا بونص ولا مردود');
    final unreadable = entryProblem(draft, (pid) => str(s.product('$pid')?['name']));
    if (unreadable != null) return webAlert(context, unreadable);
    if (items.any((it) => entryQty(it) > 0 && !(floatOf(it['cost']) > 0))) {
      if (!await _ask('بعض المواد بلا سعر شراء', 'لن يُحسب لها ربح ولن يتغير سعر شرائها. متابعة؟', 'متابعة') || !mounted) return;
    }
    var noExpiry = <int>[];
    final kept = {for (final it in items) intOf(it['pid'])};
    final miss = [for (final l in _lines) if (kept.contains(l.pid) && _noExp(s, l)) l];
    if (miss.isNotEmpty) {
      final r = await _askNoExp(s, miss);
      if (!mounted) return;
      if (r == null) {
        // back to the dates: those cards open, marked, the first in view
        setState(() {
          for (final l in miss) {
            l.open = true;
            l.expAsk = true;
          }
        });
        _changed();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final box = _cardKeys[miss.first.pid]?.currentContext;
          if (mounted && box != null) Scrollable.ensureVisible(box, alignment: .5, duration: const Duration(milliseconds: 250));
        });
        return;
      }
      noExpiry = r;
    }
    // what the server holds now, or with no connection the phone's copy
    await s.busy(() => s.purchases.refresh(soon: true));
    if (!mounted) return;
    final d = s.purchases.data;
    if (d == null) return webAlert(context, 'تعذّر الاتصال', text: 'لم تُحمَّل المشتريات على هذا الهاتف بعد. اتصل بالإنترنت مرة واحدة.');
    final id = purchaseId(draft);
    final root = Navigator.of(context, rootNavigator: true);
    final editing = _editId == null ? null : d.list(id);
    if (_editId != null && (editing == null || truthy(editing['cancelled']))) {
      await _keep(s, null);
      if (!mounted) return;
      setState(() => _fill(null));
      return webAlert(context, 'القائمة غير موجودة أو ملغاة');
    }
    if (editing == null && d.list(id) != null) {
      await _keep(s, null);
      if (!mounted) return;
      setState(() => _fill(null));
      return webAlert(context, 'القائمة محفوظة سلفاً');
    }
    // lists that still wait on the phone count too
    final waiting = s.outbox.ops.any((o) => o.isPurchase && !o.failed && o.data['intent'] is Map && puKey((o.data['intent'] as Map)['draft']['supplier']) == puKey(supplier) && puKey(o.data['no']) == puKey(no));
    if (!gift && (waiting || d.purchases.any((r) => jsStr(r['id']) != _editId && !truthy(r['cancelled']) && !puIsBonusOnly(r) && puKey(r['supplier']) == puKey(supplier) && puKey(r['no']) == puKey(no)))) {
      if (!await _ask('رقم الفاتورة مسجّل سابقاً لهذا المذخر', 'هل تريد تسجيلها مرة أخرى؟', 'تسجيل', kind: SheetKind.warning) || !mounted) return;
    }
    // writesAllowed, after the question on the number as the web asks it
    final why = _blocked(s);
    if (why != null) return webAlert(context, why);
    final oldPids = editing == null ? const <int>[] : [for (final l in puLines(editing)) intOf(l['pid'])];
    if ([...items.map((it) => intOf(it['pid'])), ...oldPids].any(s.outbox.blocksPurchase)) return webAlert(context, 'لبعض المواد عمليات لم تُرسل بعد', text: 'انتظر وصولها ثم احفظ.');
    // puMonthOf: «اعتماد تاريخ الإدخال» puts the list in this month (an
    // edited one in the month it was entered)
    final today = s.today;
    final month = editing != null
        ? puMonthOf({...editing, 'date': _date, 'useEntry': _useEntry})
        : (_useEntry ? '${today.year}-${'${today.month}'.padLeft(2, '0')}' : _date.substring(0, 7));
    // lgGuardClosed: the month it goes to, and the one it was in
    final months = {month, if (editing != null) puMonthOf({...editing, 'useEntry': _useEntry})};
    final closed = [for (final m in months) if (d.closed.contains(m)) m];
    if (closed.isNotEmpty) {
      final names = [for (final m in closed) '${m.substring(5)}/${m.substring(0, 4)}'].join('، ');
      if (!await _ask('الشهر مُغلق', 'شهر $names مُغلق (أُرسل للحسابات). تعديله يغيّر ما أُرسل. هل تريد المتابعة؟', 'متابعة', kind: SheetKind.warning, cancel: 'إلغاء') || !mounted) return;
    }
    if (floatOf(draft['returnAmt']) > entryTotal(draft) + 1e-6) return webAlert(context, 'مبلغ الاسترجاع أكبر من مجموع الفاتورة');
    // an edit is not asked: the price set before stays
    // «مراجعة السعر عند الوارد» can be switched off in «الإدخال السريع»
    final ask = quickConfig(await s.pref('qk'))['prrev']!;
    if (!mounted) return;
    final review = editing != null || !ask ? const <({int pid, Json product, num oldPrice, num newPrice})>[] : priceCandidates(draft, (pid) => s.product('$pid'), s.pricing, s.engine.setupMode);
    var keepOrReplace = <int, String>{};
    if (review.isNotEmpty) {
      final chosen = await _reviewPrices(s, review);
      if (chosen == null || !mounted) return;
      keepOrReplace = chosen;
    }

    final now = s.outbox.serverNow.millisecondsSinceEpoch;
    final createdTs = DateTime.fromMillisecondsSinceEpoch(now, isUtc: true).toIso8601String();
    final supplierId = d.suppliers.any((x) => puKey(x['name']) == puKey(supplier)) ? null : 's$now${10 + Random.secure().nextInt(89)}';
    final actor = s.actor(), forms = s.forms;
    // puNextSeq: the edited list itself does not count
    final seq = editing == null
        ? nextSeq(d, month)
        : d.purchases.where((r) => jsStr(r['id']) != id && !puIsBonusOnly(r) && !truthy(r['cash']) && puMonthOf(r) == month).fold(0, (a, r) => intOf(r['seq']) > a ? intOf(r['seq']) : a) + 1;
    final pids = {for (final it in items) intOf(it['pid']), ...oldPids};
    final day = '${today.year}-${'${today.month}'.padLeft(2, '0')}-${'${today.day}'.padLeft(2, '0')}';
    final returns = [for (final it in items) if (intOf(it['ret']) > 0) it];
    await _keep(s, _draft());
    bool saved;
    try {
      saved = await s.busy(() => s.outbox.purchase(
            by: s.role!,
            listId: id,
            no: no,
            move: purchaseMove(draft),
            items: pids,
            reads: entryReads(draft, supplierId: supplierId, oldPids: oldPids),
            refresh: entryItemPaths(draft, oldPids),
            intent: {
              'draft': draft,
              'prices': {for (final e in keepOrReplace.entries) '${e.key}': e.value},
              'month': month,
              'closedOk': closed,
              'basis': editing == null ? '' : canonJson(editing),
              'newSupplierId': 's$now${10 + Random.secure().nextInt(89)}',
              'oldPids': oldPids,
              'createdTs': createdTs,
              'mt': now,
              'actor': {'uid': actor.uid, 'owner': actor.owner, 'name': actor.name, 'email': actor.email, 'perms': actor.perms.toList()},
              'noExpiry': noExpiry,
              'today': day,
            },
            plan: (docs) => buildPurchase(
                draft: draft,
                docs: docs,
                keepOrReplace: keepOrReplace,
                seq: seq,
                supplierId: supplierId,
                createdTs: createdTs,
                mt: now,
                actor: actor,
                dispName: (p) => forms.dispName(p),
                dispPart: (p) => forms.dispName(p, part: true),
                noExpiry: noExpiry,
                today: day),
          ));
    } on EntryExists catch (e) {
      await _keep(s, null);
      if (!mounted) return;
      setState(() => _fill(null));
      return webAlert(context, e.message);
    } on EntryBlocked catch (e) {
      return mounted ? webAlert(context, e.message) : null;
    } on RemoteError catch (e) {
      return mounted ? webAlert(context, 'لم يُحفظ الوارد', text: e.isPermission ? 'رفض الخادم الحفظ.' : 'رفض الخادم الحفظ. أعد المحاولة.') : null;
    } on StateError {
      return mounted ? webAlert(context, 'لبعض المواد عمليات لم تُرسل بعد', text: 'انتظر وصولها ثم احفظ.') : null;
    } catch (_) {
      return mounted ? webAlert(context, 'تعذّر الحفظ') : null;
    }
    if (widget.swap != null) {
      // recorded on «الاستبدال» whether the list is up already or still waits
      widget.onSwapSaved?.call(id, no, _net(draft));
      if (!mounted) return;
      if (saved) unawaitedRefresh(s);
      webToast(context, saved ? 'حُفظ وارد البديل' : 'محفوظ على الهاتف وبانتظار الرفع', kind: SheetKind.info);
      Navigator.pop(context);
      return;
    }
    // open promises on what this list brought (not on an edit)
    void promises() {
      if (editing == null && root.mounted) unawaited(fuAfterPurchase(root.context, s, items, gift: gift));
    }

    if (!saved) {
      // kept whole on the phone: it goes up by itself, a new list can start
      await _keep(s, null);
      if (!mounted) return;
      webToast(context, returns.isEmpty ? 'محفوظ على الهاتف وبانتظار الرفع' : 'محفوظ على الهاتف. سجّل المردود بعد رفع القائمة', kind: SheetKind.info, ms: 3500);
      setState(() => _fill(null));
      promises();
      if (!widget.embedded) Navigator.pop(context);
      return;
    }
    await _keep(s, null);
    unawaitedRefresh(s);
    if (!mounted) return;
    promises();
    if (gift) {
      // puTab('bonus'): the list is there now; «وارد جديد» starts a normal list
      webToast(context, editing != null ? 'حُفظت التعديلات وصُحّح المخزن' : 'حُفظ البونص وأُضيف للمخزن', kind: SheetKind.info, ms: 2500);
      if (widget.onGift != null) {
        setState(() => _fill(null));
        widget.onGift!();
      } else if (widget.embedded) {
        setState(() => _fill(null));
      } else {
        Navigator.pop(context);
      }
      return;
    }
    final bonusOnly = s.purchases.data?.list(id)?['autoBonus'] == true ||
        entryLooksBonus({'stmt': draft['stmt'], 'returnAmt': draft['returnAmt'], 'items': [for (final it in items) {'qty': entryQty(it), 'bonus': it['bonus'], 'ret': it['ret']}]});
    webToast(context, bonusOnly ? 'حُفظت كقائمة بونص وأُضيفت للمخزن (سجل البونص فقط)' : editing != null ? 'حُفظت التعديلات وصُحّح المخزن' : 'حُفظ الوارد وأُضيفت الكميات للمخزن', kind: SheetKind.info, ms: 2500);
    // the pane starts a new list, as the web's does; a page of its own leaves
    if (editing != null && widget.onEdited != null) {
      setState(() => _fill(null));
      widget.onEdited!();
    } else if (widget.embedded) {
      setState(() => _fill(null));
    } else {
      Navigator.pop(context);
    }
    if (returns.isNotEmpty && root.mounted) {
      // ptOpenReturnFor: the return form with the list's lines, the counts marked «مردود»
      final pre = <int, int>{for (final it in returns) intOf(it['pid']): puNum(it['ret']).toInt()};
      final shown = showReturnNew(root.context, listId: id, pre: pre);
      webToast(root.context, 'راجع المردود واضغط حفظ', kind: SheetKind.info, ms: 3500);
      await shown;
    }
  }

  void unawaitedRefresh(AppState s) => s.purchases.refresh(soon: true);

  @override
  void dispose() {
    ImportShare.file.removeListener(_shared);
    for (final c in [_supplier, _no, _paid, _notes, _find, _ret, _ptName, _ptBrand, _ptQty, _ptBonus, _ptCost, _ptExp]) {
      c.dispose();
    }
    for (final f in [_supplierFocus, _findFocus, _ptNameFocus, _ptBrandFocus, _ptQtyFocus, _ptBonusFocus, _ptCostFocus, _ptExpFocus]) {
      f.dispose();
    }
    _items.dispose();
    super.dispose();
  }

  // ---- «استيراد فاتورة المذخر» (impui.js impOpen, apply) ----

  /// impOpen: a gift list has no import; the supplier first (its memory is
  /// its own). [file]: a picture or PDF shared to the app, read without the sheet.
  Future<void> _import(AppState s, {String? file}) async {
    if (_gift) return webAlert(context, 'غير متاح هنا', text: 'استيراد الفاتورة للوارد العادي فقط.', info: true, measured: true);
    final sup = _supplier.text.trim();
    if (sup.isEmpty) {
      if (file != null) _held = file;
      await webAlert(context, 'اختر المذخر أولاً', text: 'يحفظ التطبيق ما تعلّمه لكل مذخر على حدة، لذا اكتب اسم المذخر ثم استورد فاتورته.', info: true, measured: true);
      if (mounted) _supplierFocus.requestFocus();
      return;
    }
    file ??= _held;
    _held = null;
    FocusScope.of(context).unfocus();
    final done = await importInvoice(context, supplier: sup, file: file);
    if (done == null || !mounted) return;
    _applyImport(s, sup, done);
  }

  /// apply(): the reviewed rows into the lines (core/imp_core.dart
  /// impApplyRows), then what was linked by hand or by memory kept for the
  /// supplier. An archived item leaves the archive when the list is saved
  /// (buildPurchase), not before.
  void _applyImport(AppState s, String supplier, ImportDone done) {
    final items = [for (final l in _lines) l.toJson()];
    final res = impApplyRows(items, done.map, done.rows, s.products, name: (p) => s.forms.dispName(p), hasRetail: hasRetail, now: s.outbox.serverNow.millisecondsSinceEpoch);
    final out = [for (final x in res['items'] as List) (x as Map).cast<String, dynamic>()];
    setState(() {
      final next = <_Line>[];
      for (final (i, it) in out.indexed) {
        // a line the rows did not touch keeps its own boxes
        next.add(i < _lines.length && jsonEncode(items[i]) == jsonEncode(it) ? _lines[i] : _Line(intOf(it['pid']), it));
      }
      _lines
        ..clear()
        ..addAll(next);
    });
    _changed();
    webToast(context, 'أُضيفت ${res['added']} مادة إلى الوارد', sub: 'راجع البنود ثم احفظ الوارد كالمعتاد.', ms: 3500);
    if (res['learned'] == true) {
      final map = (res['map'] as Map).cast<String, dynamic>();
      final changes = <String, Json?>{
        for (final e in map.entries)
          if (jsonEncode(done.map[e.key]) != jsonEncode(e.value)) e.key: (e.value as Map).cast<String, dynamic>()
      };
      // the memory is a help only: a failure changes nothing here (as the web's)
      if (changes.isNotEmpty) unawaited(s.busy(() => s.impMapSave(supplier, changes)));
    }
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
      // a gift counts its free pieces
      if (_gift) {
        ex.bonus.text = '${(int.tryParse(_count(ex.bonus)) ?? 0) + 1}';
      } else {
        ex.qty.text = '${(int.tryParse(_count(ex.qty)) ?? 0) + 1}';
      }
      ex.open = true;
    } else {
      if (_lines.length >= maxEntryLines) return _warn('بلغت القائمة حدها من المواد');
      _lines.add(_Line(pid, _gift ? {'name': AppScope.read(context).forms.dispName(p), 'qty': '0', 'bonus': '1', 'cost': ''} : {'name': AppScope.read(context).forms.dispName(p), 'qty': '1', 'cost': floatOf(p['costPrice']) > 0 ? jsStr(p['costPrice']) : ''})
        ..open = true
        ..ropen = hasRetail(p));
    }
    _changed();
    // the cards: down to the line added
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_items.hasClients) return;
      final i = _lines.indexWhere((l) => l.pid == pid);
      final key = _cardKeys[pid];
      final box = key?.currentContext;
      if (i >= 0 && box != null) Scrollable.ensureVisible(box, alignment: .5, duration: const Duration(milliseconds: 250));
    });
  }

  final _cardKeys = <int, GlobalKey>{};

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

  /// puAddByBarcode: a GS1 code brings its expiry and batch; the same item
  /// with another expiry becomes another batch of the line.
  void _byCode(AppState s, String raw) {
    final gs1 = parseGS1(raw);
    final code = gs1 != null ? str(gs1['gtin']) : cleanBarcode(raw);
    final hit = s.barcodes.find(code);
    if (hit == null) {
      _unknownCode(s, code);
      return;
    }
    final p = s.product(jsStr(hit['id'])) ?? hit;
    final pid = intOf(p['id']), exp = str(gs1?['exp']), batch = str(gs1?['batch']);
    final ex0 = _lines.where((l) => l.pid == pid).firstOrNull;
    // another expiry of a line: another batch (a gift list has none: one more free piece)
    if (!_gift && ex0 != null && exp.isNotEmpty && ex0.expiry.isNotEmpty && ex0.expiry != exp) {
      final b = ex0.extra.where((x) => x.expiry == exp).firstOrNull;
      if (b != null) {
        b.qty.text = '${(int.tryParse(_count(b.qty)) ?? 0) + 1}';
      } else {
        ex0.extra.add(_Batch({'q': 1, 'expiry': exp, 'batch': batch}));
      }
      for (final l in _lines) {
        l.open = false;
      }
      ex0.open = true;
      _changed();
      webToast(context, 'دفعة جديدة بانتهاء $exp: ${str(p['name'])}', kind: SheetKind.info, ms: 1600);
      return;
    }
    _add(p);
    final it = _lines.where((l) => l.pid == pid).firstOrNull;
    if (it != null && gs1 != null) {
      if (batch.isNotEmpty && it.batch.text.trim().isEmpty) it.batch.text = batch;
      if (exp.isNotEmpty && it.expiry.isEmpty) it.expiry = exp;
      _changed();
    }
    webToast(context, 'أُضيف: ${str(p['name'])}', kind: SheetKind.info, ms: 1200);
  }

  /// data.js offerUnknownBarcode: link the code to an item, or a new one.
  Future<void> _unknownCode(AppState s, String code) async {
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(code, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(14, FontWeight.w800, wSub, 24.5)),
      const SizedBox(height: 6),
      Text(s.can('newItem') ? 'لا يوجد صنف بهذا الباركود. ماذا تريد؟' : 'لا يوجد صنف بهذا الباركود في المخزن.', style: css(14.4, FontWeight.w400, wSub, 25.2)),
    ]);
    if (!s.can('newItem')) {
      await webSheet(context, kind: SheetKind.info, title: 'باركود غير مسجّل', body: body, confirm: 'حسناً');
      return;
    }
    final v = await webSheet(context, kind: SheetKind.question, title: 'باركود غير مسجّل', body: body, confirm: 'إضافته لمادة موجودة', confirmIcon: 'lu_link', deny: 'صنف جديد', denyIcon: 'lu_plus', cancel: 'إغلاق');
    if (!mounted || v == null) return;
    String? id;
    if (v == 'deny') {
      final made = await Navigator.push<int>(context, MaterialPageRoute<int>(builder: (_) => NewItemScreen(barcode: code, fromPurchase: true)));
      id = made == null ? null : '$made';
    } else {
      id = await Navigator.push<String>(context, MaterialPageRoute<String>(builder: (_) => ScannerScreen(offerNew: true, attach: code)));
    }
    final p = id == null ? null : s.product(id);
    if (p != null && mounted) _add(p);
  }

  Future<void> _scan(AppState s) async {
    FocusScope.of(context).unfocus();
    final code = await scanCode(context);
    if (code != null && mounted) _byCode(s, code);
  }

  /// puCreateProduct: the item form with the name typed; the item, once saved,
  /// comes into the list (onProductSaved).
  Future<void> _newItem(AppState s, String name) async {
    FocusScope.of(context).unfocus();
    final made = await Navigator.push<int>(context, MaterialPageRoute<int>(builder: (_) => NewItemScreen(name: name, fromPurchase: true)));
    final p = made == null ? null : s.product('$made');
    if (p == null || !mounted) return;
    _add(p);
    webToast(context, 'أُضيف الصنف الجديد إلى الوارد', kind: SheetKind.info, ms: 2200);
  }

  /// «＋ أضف للقائمة» (ptCommit).
  Future<void> _ptCommit(AppState s) async {
    final name = _ptName.text.trim();
    if (name.isEmpty) return _warn('اكتب اسم المادة');
    final qty = int.tryParse(_count(_ptQty)) ?? 0;
    if (qty < 1) {
      _ptQtyFocus.requestFocus();
      return _warn('اكتب العدد');
    }
    final bonus = int.tryParse(_count(_ptBonus)) ?? 0, cost = _amount(_ptCost), expRaw = _ptExp.text.trim(), expiry = expParse(expRaw);
    if (expRaw.isNotEmpty && expiry.isEmpty) {
      _ptExpFocus.requestFocus();
      return _warn('الانتهاء غير صحيح — اكتبه بصيغة 0627');
    }
    var p = _ptPick;
    if (p == null && _ptNew) {
      // made here, as the web does: the name and company, incomplete, no price yet
      final why = _blocked(s);
      if (why != null) return webAlert(context, why);
      final depts = deptList(s.engine.settings, s.products);
      final dept = depts.isEmpty ? '' : depts.first, subs = subsFor(s.engine.settings, dept);
      try {
        final done = await s.busy(() => s.saveNewItem(id: s.outbox.serverNow.millisecondsSinceEpoch, item: {
              'name': name,
              'brand': _ptBrand.text.trim(),
              'department': dept,
              'category': subs.isEmpty ? '' : subs.first,
              'price': 0,
              'pricing': 'manual',
              'incomplete': true,
              'rows': const [],
            }));
        if (!mounted) return;
        p = s.product('${done.id}');
        if (p == null) {
          await webAlert(context, 'حُفظت المادة على الهاتف وتنتظر الإرسال', text: 'أضفها للقائمة بعد وصولها.');
          return;
        }
      } on Refused catch (e) {
        if (mounted) await webAlert(context, e.title, text: e.message);
        return;
      }
    }
    if (p == null) return _warn('اختر مادة من القائمة أو اضغط «مادة جديدة»');
    final pid = intOf(p['id']);
    final ex = _lines.where((l) => l.pid == pid).firstOrNull;
    if (ex != null) {
      ex.qty.text = '${(int.tryParse(_count(ex.qty)) ?? 0) + qty}';
      final b = (int.tryParse(_count(ex.bonus)) ?? 0) + bonus;
      ex.bonus.text = b > 0 ? '$b' : '';
      if (cost.isNotEmpty) ex.cost.text = cost;
      if (expiry.isNotEmpty) ex.expiry = expiry;
    } else {
      if (_lines.length >= maxEntryLines) return _warn('بلغت القائمة حدها من المواد');
      _lines.add(_Line(pid, {'name': str(p['name']), 'qty': '$qty', 'bonus': bonus > 0 ? '$bonus' : '', 'cost': cost.isNotEmpty ? cost : (floatOf(p['costPrice']) > 0 ? jsStr(p['costPrice']) : ''), 'expiry': expiry}));
    }
    for (final c in [_ptName, _ptBrand, _ptQty, _ptBonus, _ptCost, _ptExp]) {
      c.clear();
    }
    _ptPick = null;
    _ptNew = false;
    _changed();
    _ptNameFocus.requestFocus();
  }

  void _ptChoose(Json p) {
    _ptPick = p;
    _ptNew = false;
    _ptName.text = str(p['name']);
    if (floatOf(p['costPrice']) > 0 && _ptCost.text.trim().isEmpty) _ptCost.text = jsStr(p['costPrice']);
    _ptQtyFocus.requestFocus();
    setState(() {});
  }

  /// ptKey: Enter goes name → (company) → count → bonus → cost → expiry → add.
  void _ptNext(AppState s, String from, List<Json> found) {
    switch (from) {
      case 'name':
        if (_ptPick != null || _ptNew) return (_ptNew ? _ptBrandFocus : _ptQtyFocus).requestFocus();
        if (found.isNotEmpty) return _ptChoose(found.first);
        if (_ptName.text.trim().isEmpty) return;
        setState(() => _ptNew = true);
        _ptBrandFocus.requestFocus();
      case 'brand':
        _ptQtyFocus.requestFocus();
      case 'qty':
        _ptBonusFocus.requestFocus();
      case 'bonus':
        _ptCostFocus.requestFocus();
      case 'cost':
        _ptExpFocus.requestFocus();
      default:
        _ptCommit(s);
    }
  }

  Future<void> _remove(_Line l, String name) async {
    if (!await _ask('حذف هذه المادة من الفاتورة؟', name, 'حذف', kind: SheetKind.danger) || !mounted) return;
    _lines.remove(l);
    _changed();
  }

  /// ptRet: how many go back to the supplier, recorded once the list is saved.
  Future<void> _setReturn(_Line l, String name) async {
    final n = await _askReturn(context, name, l.ret > 0 ? l.ret : (entryQty(l.toJson()) > 0 ? entryQty(l.toJson()) : 1), entryQty(l.toJson()));
    if (n == null || !mounted) return;
    l.ret = n;
    _changed();
  }

  /// puEditProduct: the item's edit form, for who may edit items; the line's
  /// name follows the item after.
  Future<void> _editItem(AppState s, _Line l) async {
    if (!s.canEditStock) {
      await webSheet(context, kind: SheetKind.info, title: 'غير مصرّح', text: 'تعديل المادة يحتاج صلاحية تعديل المواد.', confirm: 'حسناً');
      return;
    }
    final p0 = s.product('${l.pid}');
    final auto = p0 != null && (l.name.isEmpty || l.name == str(p0['name']) || l.name == s.forms.dispName(p0));
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => EditItemScreen(l.pid)));
    if (!mounted) return;
    final p = s.product('${l.pid}');
    if (auto && p != null) l.name = s.forms.dispName(p);
    _changed();
  }

  // ---- the web's pieces ----

  static const _ink = Color(0xFF111111), _labelInk = Color(0xFF475569), _ptBg = Color(0xFFF8FAFC), _green = Color(0xFF065F46), _amber = Color(0xFFB45309);

  OutlineInputBorder _border(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: w));

  Widget _input(TextEditingController c, String key,
      {bool ltr = false,
      bool number = false,
      String hint = '',
      bool enabled = true,
      TextAlign? align,
      double size = 16,
      Color ink = _ink,
      FocusNode? focus,
      ValueChanged<String>? onSubmitted,
      ValueChanged<String>? onChanged,
      bool bad = false,
      int lines = 1,
      double? height = 48,
      Color line = wControl}) {
    final field = TextField(
      controller: c,
      focusNode: focus,
      scrollPadding: focus == null ? const EdgeInsets.all(20) : const EdgeInsets.only(bottom: 280),
      enabled: enabled,
      // one line fills the web's 48px box, the words in its middle
      expands: lines == 1 && height != null,
      maxLines: lines == 1 && height != null ? null : lines,
      minLines: lines == 1 && height != null ? null : lines,
      textAlignVertical: TextAlignVertical.center,
      textAlign: align ?? (ltr ? TextAlign.left : TextAlign.start),
      textDirection: ltr ? TextDirection.ltr : null,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
      textInputAction: onSubmitted != null ? TextInputAction.next : null,
      style: css(size, FontWeight.w400, ink),
      onChanged: onChanged ?? (_) => _changed(),
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        filled: true,
        fillColor: bad ? const Color(0xFFFEF2F2) : (enabled ? Colors.white : const Color(0xFFF1F5F9)),
        isDense: true,
        hintText: hint,
        hintMaxLines: 1,
        // the web's placeholder is never cut with «…»: it runs into the padding
        hintStyle: css(size, FontWeight.w400, const Color(0xFF757575)).copyWith(overflow: TextOverflow.visible),
        contentPadding: EdgeInsets.symmetric(horizontal: 13, vertical: lines > 1 ? 13 : 0),
        enabledBorder: _border(bad ? const Color(0xFFDC2626) : line),
        disabledBorder: _border(line),
        focusedBorder: _border(wNavy, 1.5),
      ),
    );
    return KeyedSubtree(key: Key(key), child: height == null ? field : SizedBox(height: height, child: field));
  }

  /// label > span: the words over a field.
  Widget _label(String text, Widget field, {double gap = 4, double line = 18.2, Color color = _labelInk, double size = 12.16, FontWeight weight = FontWeight.w800, TextAlign align = TextAlign.start}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        SizedBox(height: line, child: Align(alignment: align == TextAlign.center ? Alignment.center : AlignmentDirectional.centerStart, child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: align, style: css(size, weight, color, line)))),
        SizedBox(height: gap),
        field,
      ]);

  /// .pu-chk: the switch, then the words.
  Widget _check(String key, String text, bool on, VoidCallback onTap, {bool mark = false, double gap = 4, double size = 12.16, Color color = _labelInk, FontWeight weight = FontWeight.w800, double line = 18.24, TextAlign align = TextAlign.start}) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(children: [
            WebSwitch(key: Key(key), on: on, onTap: onTap),
            SizedBox(width: gap),
            if (mark) ...[WebIc('lu_check', size: 14.6, color: color), const SizedBox(width: 4)],
            // the table's words sit by the switch, as wide as they need (a shrinking span)
            if (align == TextAlign.center) Flexible(child: Text(text, textAlign: align, style: css(size, weight, color, line))) else Expanded(child: Text(text, textAlign: align, style: css(size, weight, color, line))),
          ]),
        ),
      );

  Widget _card(List<Widget> children, {Key? key, EdgeInsets padding = const EdgeInsets.all(12)}) => Container(
        key: key,
        padding: padding,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(const Color(0x140F1C38), 0, 1, 3)]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  /// <input type="date"> in Chrome: 12/26/2026.
  String _mdy(String iso) => iso.length == 10 ? '${iso.substring(5, 7)}/${iso.substring(8)}/${iso.substring(0, 4)}' : iso;

  Future<void> _pickDate(AppState s) async {
    FocusScope.of(context).unfocus();
    final today = s.today.toLocal();
    final d = await regPickDate(context, initial: DateTime.tryParse(_date) ?? today, first: DateTime(today.year - 2), last: DateTime(today.year + 1, 12, 31));
    if (d == null || !mounted) return;
    _date = '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
    _changed();
  }

  InlineSpan _name(AppState s, Json p, TextStyle style) => dispNameSpan(s, p, style);

  Widget _pick(AppState s, Json p, String key, VoidCallback onTap) =>
      pickRow(s, p, key, 'بالمخزن ${stockLabel(p)}${floatOf(p['costPrice']) > 0 ? ' · آخر شراء ${fmtNum(p['costPrice'])}' : ''}', onTap);

  /// .bill-results under a field: over the page, below the field.
  Widget _results(List<Widget> rows) => Container(
        constraints: const BoxConstraints(maxHeight: 280),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: wSoftLine), boxShadow: [cssShadow(const Color(0x240F1C38), 0, 8, 24)]),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows)),
      );

  /// «➕ …» in a list of results (.pu-newprod).
  Widget _newProd(String key, String text, VoidCallback onTap) => Box(
        key: Key(key),
        height: 44,
        color: Colors.white,
        radius: 10,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          const WebIc('lu_plus', size: 16.3, color: wText),
          const SizedBox(width: 8),
          // the words keep to the far end, as the web's button lays them
          Expanded(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.left, style: css(13.6, FontWeight.w700, wText, 20))),
        ]),
      );

  /// A list that hangs under [field] and over the page, as the web's absolute box.
  Widget _hanging(LayerLink link, OverlayPortalController ctl, bool show, Widget field, Widget Function() list, {required double width}) {
    BuildContext? at;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (show && !ctl.isShowing) ctl.show();
      if (!show && ctl.isShowing) ctl.hide();
    });
    return OverlayPortal(
      controller: ctl,
      overlayChildBuilder: (c) => Positioned(
        width: width,
        child: CompositedTransformFollower(link: link, showWhenUnlinked: false, targetAnchor: Alignment.bottomLeft, followerAnchor: Alignment.topLeft, child: Material(type: MaterialType.transparency, child: underField(at ?? context, list()))),
      ),
      child: CompositedTransformTarget(
        link: link,
        child: Builder(builder: (c) {
          at = c;
          return field;
        }),
      ),
    );
  }

  final _findLink = LayerLink(), _ptLink = LayerLink();
  final _findCtl = OverlayPortalController(), _ptCtl = OverlayPortalController();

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
            constraints: const BoxConstraints(maxHeight: 220, maxWidth: 260),
            child: ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
              for (final o in options)
                InkWell(key: Key('pe-sup-$o'), onTap: () => select(o), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: Text(o, style: css(15, FontWeight.w400, _ink)))),
            ]),
          ),
        ),
      ),
    );
    // puGiftUi: a gift list has no import, no statement nor accounts
    return _card(key: const Key('pe-form'), [
      _label(_gift ? 'المذخر / المندوب' : 'المذخر المجهز', Row(children: [
        Expanded(child: supplier),
        if (!_gift) const SizedBox(width: 8),
        if (!_gift) Box(key: const Key('pe-import'), width: 48, height: 48, color: Colors.white, border: wControl, radius: 12, label: 'استيراد فاتورة المذخر', onTap: () => _import(s), child: const WebIc('lu_file_text', size: 22, color: wNavy)),
      ])),
      const SizedBox(height: 10),
      _label(_gift ? 'رقم القائمة (اختياري)' : 'رقم فاتورة المذخر', _input(_no, 'pe-no', ltr: true)),
      const SizedBox(height: 10),
      _label(
        'تاريخ فاتورة المذخر',
        Box(
          key: const Key('pe-date'),
          height: 48,
          color: Colors.white,
          border: wControl,
          radius: 12,
          padding: const EdgeInsets.symmetric(horizontal: 15),
          onTap: () => _pickDate(s),
          child: Row(textDirection: TextDirection.ltr, children: [
            Text(_mdy(_date), textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, _ink)),
            const Spacer(),
            const WebIc('lu_calendar_days', size: 18, color: _ink),
          ]),
        ),
      ),
      if (!_gift) ...[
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
      ],
    ]);
  }

  /// .bill-add: the search and the gold barcode button (sticky under the header).
  Widget _search(AppState s, double width) {
    final q = _find.text.trim();
    final field = _input(_find, 'pe-find', hint: 'ابحث عن الدواء أو امسح الباركود...', size: 14.4, ink: Colors.black, focus: _findFocus, onChanged: (_) => setState(() {}), onSubmitted: (_) => _enter(s));
    return Container(
      key: const Key('pe-addrow'),
      color: wBarBg,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Row(children: [
        Expanded(
          child: _hanging(_findLink, _findCtl, q.isNotEmpty, field, width: width - 20 - 98.5, () {
            final q2 = _find.text.trim();
            final rows = q2.isEmpty ? const <Json>[] : s.search(q2).take(8).toList();
            return _results(rows.isNotEmpty
                ? [for (final p in rows) _pick(s, p, 'found-${p['id']}', () => _add(p))]
                : [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text('الصنف غير موجود في المخزن', key: const Key('pe-none'), style: css(13.12, FontWeight.w400, wMute, 19.7)),
                        const SizedBox(height: 8),
                        _newProd('pe-newprod', 'إضافة «$q2» كصنف جديد', () => _newItem(s, q2)),
                      ]),
                    ),
                  ]);
          }),
        ),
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
            const WebIc('lu_scan_barcode', size: 16.3, color: wNavy),
            const SizedBox(width: 6),
            Text('باركود', style: css(13.6, FontWeight.w800, wNavy, 20)),
          ]),
        ),
      ]),
    );
  }

  /// .pu-viewbar: «⚡ جدول سريع» and «🗂️ بطاقات».
  Widget _viewBar(AppState s, bool table) => TabStrip(
        key: const Key('pe-viewbar'),
        tabs: const [('table', 'pe-view-table', 'جدول سريع'), ('cards', 'pe-view-cards', 'بطاقات')],
        icons: const ['lu_zap', 'lu_folders'],
        on: table ? 'table' : 'cards',
        onTap: (v) {
          s.setPurchaseView(v);
          setState(() {});
        },
      );

  Widget _none(String text) => Padding(padding: const EdgeInsets.all(30), child: Text(text, textAlign: TextAlign.center, style: css(16, FontWeight.w700, wMute, 24)));

  Widget _x(VoidCallback onTap, String key, {double size = 30}) => Semantics(
        button: true,
        label: 'حذف',
        child: GestureDetector(
          key: Key(key),
          onTap: onTap,
          child: Container(width: size, height: size, decoration: const BoxDecoration(color: wRedSoft, shape: BoxShape.circle), child: const Center(child: WebIc('lu_x', size: 16, color: wRed))),
        ),
      );

  /// .pt-ret: «↩️» and the count set to go back.
  Widget _retButton(_Line l, String name) => Box(
        key: Key('ret-${l.pid}'),
        height: 30,
        width: l.ret > 0 ? null : 34,
        color: l.ret > 0 ? const Color(0xFFFEF3C7) : Colors.white,
        border: l.ret > 0 ? const Color(0xFFF59E0B) : wSoftLine,
        radius: 8,
        padding: l.ret > 0 ? const EdgeInsets.symmetric(horizontal: 8) : null,
        label: 'مردود لهذه المادة',
        onTap: () => _setReturn(l, name),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const WebIc('lu_undo_2', size: 16, color: Colors.black),
          if (l.ret > 0) ...[const SizedBox(width: 4), Text('${l.ret}', style: css(13.33, FontWeight.w800, _amber, 16))],
        ]),
      );

  /// The quick table (purchase2.js): its add row, then a row per line.
  Widget _table(AppState s) {
    final q = _ptName.text.trim();
    final found = q.isEmpty || _ptPick != null || _ptNew ? const <Json>[] : s.search(q).take(6).toList();
    final showRes = q.isNotEmpty && _ptPick == null && !_ptNew;
    Widget cell(String label, TextEditingController c, String key, FocusNode f, String from, {String hint = '', bool ltr = false}) => Expanded(
          child: _label(label, _input(c, key, number: !ltr, ltr: ltr, hint: hint, ink: Colors.black, focus: f, align: ltr ? TextAlign.left : TextAlign.start, onChanged: (_) {}, onSubmitted: (_) => _ptNext(s, from, found)),
              gap: 3, line: 18, size: 12, weight: FontWeight.w700, color: wMute, align: TextAlign.center),
        );
    final name = _input(_ptName, 'pt-name', hint: 'اسم المادة...', ink: Colors.black, focus: _ptNameFocus, onChanged: (_) => setState(() {
          _ptPick = null;
          _ptNew = false;
        }), onSubmitted: (_) => _ptNext(s, 'name', found));
    final add = Container(
      key: const Key('pt-add'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: _ptBg, borderRadius: BorderRadius.circular(14), border: Border.all(color: wControl)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LayoutBuilder(
          builder: (c, box) => _hanging(_ptLink, _ptCtl, showRes, name, width: box.maxWidth, () {
            final q2 = _ptName.text.trim();
            final rows = q2.isEmpty ? const <Json>[] : s.search(q2).take(6).toList();
            return Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _results([
                for (final p in rows) _pick(s, p, 'pt-found-${p['id']}', () => _ptChoose(p)),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: _newProd('pt-new', 'مادة جديدة «$q2»${rows.isNotEmpty ? ' (تأكد أنها ليست من المواد أعلاه)' : ''}', () {
                    setState(() {
                      _ptPick = null;
                      _ptNew = true;
                    });
                    _ptBrandFocus.requestFocus();
                  }),
                ),
              ]),
            );
          }),
        ),
        if (_ptNew) ...[const SizedBox(height: 8), _input(_ptBrand, 'pt-brand', hint: 'الشركة (للمادة الجديدة)', ink: Colors.black, focus: _ptBrandFocus, onChanged: (_) {}, onSubmitted: (_) => _ptNext(s, 'brand', found))],
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          cell('عدد', _ptQty, 'pt-qty', _ptQtyFocus, 'qty'),
          const SizedBox(width: 6),
          cell('بونص', _ptBonus, 'pt-bonus', _ptBonusFocus, 'bonus', hint: '0'),
          const SizedBox(width: 6),
          cell('سعر الشراء', _ptCost, 'pt-cost', _ptCostFocus, 'cost'),
          const SizedBox(width: 6),
          cell('انتهاء', _ptExp, 'pt-exp', _ptExpFocus, 'exp', hint: 'MMYY', ltr: true),
        ]),
        const SizedBox(height: 8),
        Box(
          key: const Key('pt-commit'),
          height: 44,
          color: wNavy,
          radius: 12,
          onTap: () => _ptCommit(s),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const WebIc('lu_plus', size: 14, color: Colors.white),
            const SizedBox(width: 4),
            Padding(padding: const EdgeInsets.only(top: 1.6), child: Text('أضف للقائمة', style: css(13.33, FontWeight.w400, Colors.white, 20))),
          ]),
        ),
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      add,
      const SizedBox(height: 10),
      if (_lines.isEmpty) _none('اكتب اسم المادة فوق، وبعدها العدد والسعر، واضغط Enter.'),
      for (final l in _lines) ...[_tableRow(s, l), const SizedBox(height: 8)],
    ]);
  }

  String _sumOf(_Line l) => fmtNum(entryQty(l.toJson()) * floatOf(_amount(l.cost)));

  /// «12 × 2,000 = 24,000» (.pt-mini, .pu-bar-sum).
  Widget _mini(_Line l, {double size = 12.48, double sum = 14.08, FontWeight sumWeight = FontWeight.w800, String noCost = '⚠'}) {
    final cost = floatOf(_amount(l.cost));
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '${entryQty(l.toJson())} × ${cost > 0 ? fmtNum(cost) : noCost} = '),
        TextSpan(text: _sumOf(l), style: css(sum, sumWeight, wNavy)),
      ]),
      maxLines: 1,
      style: css(size, FontWeight.w400, wSec),
    );
  }

  /// «احتساب البونص من الكلفة» and the cost of a piece once it is on.
  List<Widget> _bc(_Line l, {bool card = false}) {
    final it = l.toJson(), bonus = intOf(it['bonus']), cost = floatOf(it['cost']);
    return [
      _check('bc-${l.pid}', card ? 'احتساب البونص من الكلفة (يخفّض سعر القطعة ولا يُسجَّل في سجل البونص)' : 'احتساب البونص من الكلفة (لا يُسجَّل في سجل البونص)', l.bc, () {
        l.bc = !l.bc;
        _changed();
      }, gap: card ? 8 : 3, size: card ? 13.12 : 12, weight: FontWeight.w700, color: card ? wLabel : wMute, line: card ? 16.4 : 15, align: card ? TextAlign.start : TextAlign.center),
      if (l.bc && bonus > 0 && cost > 0)
        Container(
          key: Key('bch-${l.pid}'),
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(10)),
          child: Text.rich(TextSpan(children: [
            const TextSpan(text: 'الكلفة الفعلية للقطعة: '),
            TextSpan(text: fmtNum(jsRound(entryEffCost(it))), style: const TextStyle(fontWeight: FontWeight.w900)),
            TextSpan(text: ' (${fmtNum(entryQty(it))} + ${fmtNum(bonus)} مجاناً) — يُسعَّر البيع وتُقيَّد كلفة المخزن على هذا الأساس'),
          ]), style: css(12, FontWeight.w400, wLabel, 18)),
        ),
    ];
  }

  Widget _tableRow(AppState s, _Line l) {
    final p = s.product('${l.pid}');
    final name = l.name.isNotEmpty ? l.name : (p == null ? 'مادة غير موجودة' : str(p['name']));
    final exp = TextEditingController(text: expShow(l.expiry));
    Widget cell(String label, Widget field) => Expanded(child: _label(label, field, gap: 3, line: 18, size: 12, weight: FontWeight.w700, color: wMute, align: TextAlign.center));
    return Container(
      key: Key('line-${l.pid}'),
      padding: l.open ? const EdgeInsets.all(8) : const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: l.open ? wNavy : wLine)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          key: Key('ptr-${l.pid}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => l.open = !l.open),
          child: SizedBox(
            height: 30,
            child: Row(children: [
              SizedBox(width: 14, height: 24, child: OverflowBox(maxWidth: 16, maxHeight: 24, child: WebIc(l.open ? 'lu_chevron_down' : 'lu_chevron_left', size: 16, color: _green))),
              const SizedBox(width: 8),
              Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(16, FontWeight.w700, wText, 24))),
              const SizedBox(width: 8),
              _mini(l),
              const SizedBox(width: 8),
              _retButton(l, name),
              const SizedBox(width: 8),
              _x(() => _remove(l, name), 'del-${l.pid}'),
            ]),
          ),
        ),
        if (l.open) ...[
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            cell('عدد', _input(l.qty, 'ptq-${l.pid}', number: true, ink: Colors.black)),
            const SizedBox(width: 6),
            cell('بونص', _input(l.bonus, 'ptb-${l.pid}', number: true, hint: '0', ink: Colors.black)),
            const SizedBox(width: 6),
            cell('سعر الشراء', _input(l.cost, 'ptc-${l.pid}', number: true, ink: Colors.black)),
            const SizedBox(width: 6),
            cell(
              'انتهاء',
              _input(exp, 'ptx-${l.pid}', ltr: true, hint: 'MMYY', ink: Colors.black, bad: exp.text.trim().isNotEmpty && expParse(exp.text).isEmpty, onChanged: (v) {
                l.expiry = expParse(v);
                _keep(AppScope.read(context), _draft());
              }),
            ),
          ]),
          const SizedBox(height: 6),
          ..._bc(l),
        ],
      ]),
    );
  }

  /// The cards (puRenderItems): a scroll of their own, 52% of the screen high.
  Widget _cards(AppState s) {
    final high = MediaQuery.sizeOf(context).height * .52;
    if (_lines.isEmpty) return Padding(padding: const EdgeInsets.only(bottom: 4), child: _none('ابحث عن دواء أو امسح باركوده لإضافته إلى الفاتورة الواردة.'));
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: high),
      child: SingleChildScrollView(
        key: const Key('pe-items'),
        controller: _items,
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final l in _lines) ...[_cardOf(s, l), const SizedBox(height: 8)],
        ]),
      ),
    );
  }

  /// <input type="month">: «March 2029» and the calendar.
  Widget _month(String value, String key, ValueChanged<String> set) => Box(
        key: Key(key),
        height: 48,
        color: Colors.white,
        border: wControl,
        radius: 12,
        padding: const EdgeInsets.symmetric(horizontal: 15),
        onTap: () async {
          FocusScope.of(context).unfocus();
          final e = await pickMonth(context, value, AppScope.read(context).today);
          if (e == null || !mounted) return;
          set(e);
          _changed();
        },
        child: Row(textDirection: TextDirection.ltr, children: [
          Expanded(child: Text(monthShow(value), maxLines: 1, textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, _ink))),
          const WebIc('lu_calendar_days', size: 18, color: _ink),
        ]),
      );

  /// A <select> as the web's: the chosen words, the arrow at the end.
  Widget _select(String key, String value, List<(String, String)> options, ValueChanged<String> onPicked) {
    final label = options.where((o) => o.$1 == value).firstOrNull?.$2 ?? '';
    return Box(
      key: Key(key),
      height: 48,
      color: Colors.white,
      border: wControl,
      radius: 12,
      padding: const EdgeInsets.symmetric(horizontal: 13),
      onTap: () async {
        FocusScope.of(context).unfocus();
        final v = await dropList(context, options, value, 'pick');
        if (v != null && mounted) onPicked(v.$1);
      },
      child: Row(children: [
        Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(16, FontWeight.w400, _ink, 24))),
        const WebIc('lu_chevron_down', size: 16, color: _ink),
      ]),
    );
  }

  /// The two columns of .pu-grid: the rest, and the month field's 187px.
  Widget _grid(List<Widget> cells, {List<bool> wide = const []}) {
    final rows = <Widget>[];
    var i = 0;
    while (i < cells.length) {
      final full = i < wide.length && wide[i];
      rows.add(Padding(
        padding: EdgeInsets.only(top: rows.isEmpty ? 0 : 8),
        child: full
            ? cells[i]
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // the second column is as wide as Chrome draws a month field
                Expanded(child: cells[i]),
                const SizedBox(width: 8),
                SizedBox(width: 187, child: i + 1 < cells.length && !(i + 1 < wide.length && wide[i + 1]) ? cells[i + 1] : const SizedBox()),
              ]),
      ));
      i += full || i + 1 >= cells.length || (i + 1 < wide.length && wide[i + 1]) ? 1 : 2;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }

  static const _modes = [('manual', 'تسعيرة وزارة الصحة (الملصق)'), ('free', 'يدوي'), ('syndicate', 'حسب كتاب نقابة الصيادلة'), ('percent', 'بنسبة مئوية أدخلها (سعر الشراء + %)')];

  Widget _cardOf(AppState s, _Line l) {
    final p = s.product('${l.pid}');
    final name = l.name.isNotEmpty ? l.name : (p == null ? 'مادة غير موجودة' : str(p['name']));
    // the box shows puMk: what was set, else the item's own markup
    if (!l.mkSet && l.markup.text.isEmpty && p != null) l.markup.text = str(entryMarkup(const {}, p));
    final it = l.toJson();
    final mode = p == null ? 'manual' : entryMode(it, p);
    final ecost = entryEffCost(it);
    final sell = p == null
        ? 0.0
        : (mode == 'percent' && ecost > 0
            ? floatOf(markupCalc(ecost, floatOf(entryMarkup(it, p)), s.pricing))
            : mode == 'syndicate' && ecost > 0
                ? floatOf(syndCalc(ecost, s.pricing)?['price'])
                : (floatOf(_amount(l.price)) > 0 ? floatOf(_amount(l.price)) : floatOf(p['price'])));
    final sub = p == null ? '' : [str(p['brand']), str(p['meta']), 'بالمخزن ${stockLabel(p)}'].where((x) => x.isNotEmpty).join(' · ');
    final bar = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: l.open ? const BoxDecoration(color: Color(0xFFECFDF5), border: Border(bottom: BorderSide(color: Color(0xFFD1FAE5)))) : null,
      child: SizedBox(
        height: 30,
        child: Row(children: [
          SizedBox(width: 14, height: 24, child: OverflowBox(maxWidth: 16, maxHeight: 24, child: WebIc(l.open ? 'lu_chevron_down' : 'lu_chevron_left', size: 16, color: _green))),
          const SizedBox(width: 8),
          Expanded(child: p == null ? Text(name) : Text.rich(_name(s, p, css(14.08, FontWeight.w800, _ink, 21.1)), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.left)),
          const SizedBox(width: 8),
          if (_gift) _giftSum(l) else _mini(l, size: 12.16, sum: 13.76, sumWeight: FontWeight.w700, noCost: '⚠ بلا سعر'),
          const SizedBox(width: 8),
          _retButton(l, name),
          const SizedBox(width: 8),
          _x(() => _remove(l, name), 'del-${l.pid}', size: 28),
        ]),
      ),
    );
    final key = _cardKeys.putIfAbsent(l.pid, GlobalKey.new);
    // .pu-noexp: marked only with batches or a count (a gift's free-only line never is)
    final marked = l.expAsk && _noExp(s, l) && (l.extra.isNotEmpty || (int.tryParse(_count(l.qty)) ?? 0) > 0);
    return Container(
      key: key,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: marked ? const Color(0xFFFFFBEB) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: BorderDirectional(start: BorderSide(color: marked ? const Color(0xFFF59E0B) : const Color(0xFF10B981), width: 4)),
        boxShadow: [cssShadow(const Color(0x140F1C38), 0, 1, 3)],
      ),
      child: Column(key: Key('card-${l.pid}'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(key: Key('card-bar-${l.pid}'), behavior: HitTestBehavior.opaque, onTap: () => setState(() => l.open = !l.open), child: bar),
        if (l.open)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Container(width: 44, height: 44, decoration: BoxDecoration(color: const Color(0xFFEEF2F8), borderRadius: BorderRadius.circular(10), border: Border.all(color: wLine)), child: const Center(child: WebIc('lu_pill', size: 20, color: wMute))),
                const SizedBox(width: 8),
                Expanded(
                  child: GestureDetector(
                    key: Key('card-edit-${l.pid}'),
                    onTap: p == null ? null : () => _editItem(s, l),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (p != null) Text.rich(_name(s, p, css(15.2, FontWeight.w700, wMute, 22.8)), textDirection: TextDirection.ltr, textAlign: TextAlign.left),
                      if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w400, wMute, 18)),
                    ]),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              _grid([
                if (!_gift) _label('العدد (عبوة)', _input(l.qty, 'qty-${l.pid}', number: true), line: 16.4),
                _label(_gift ? 'عدد البونص (مجاني)' : 'بونص (مجاني)', _input(l.bonus, 'bonus-${l.pid}', number: true, hint: '0'), line: 16.4),
                if (!_gift) _label('سعر الشراء', _input(l.cost, 'cost-${l.pid}', number: true), line: 16.4),
                _label('تاريخ الانتهاء', _month(l.expiry, 'expm-${l.pid}', (e) {
                  l.expiry = e;
                  l.expAsk = false;
                }), line: 16.4),
                _label('رقم الدفعة (اختياري)', _input(l.batch, 'batch-${l.pid}', ltr: true), line: 16.4),
              ]),
              // a gift list has no batches, no counted bonus
              if (!_gift)
              for (var j = 0; j < l.extra.length; j++)
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 8),
                  child: CustomPaint(
                  key: Key('xb-${l.pid}-$j'),
                  foregroundPainter: const _DashedBox(Color(0xFFDFE4EE), 10),
                  child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text('دفعة ${j + 2}', style: css(13.12, FontWeight.w700, _ink, 19.7))),
                      _x(() async {
                        final b = l.extra[j];
                        if ((int.tryParse(_count(b.qty)) ?? 0) > 0 || b.expiry.isNotEmpty || b.batch.text.trim().isNotEmpty) {
                          if (!await _ask('حذف هذه الدفعة؟', 'دفعة ${j + 2}', 'حذف', kind: SheetKind.danger) || !mounted) return;
                        }
                        l.extra.removeAt(j);
                        _changed();
                      }, 'xdel-${l.pid}-$j', size: 28),
                    ]),
                    const SizedBox(height: 6),
                    _grid([
                      _label('العدد (عبوة)', _input(l.extra[j].qty, 'xq-${l.pid}-$j', number: true), line: 16.4),
                      _label('تاريخ الانتهاء', _month(l.extra[j].expiry, 'xe-${l.pid}-$j', (e) => l.extra[j].expiry = e), line: 16.4),
                      _label('رقم الدفعة (اختياري)', _input(l.extra[j].batch, 'xbn-${l.pid}-$j', ltr: true), line: 16.4),
                    ], wide: const [false, false, true]),
                  ]),
                ),
                ),
                ),
              if (!_gift) ...[
              const SizedBox(height: 6),
              GestureDetector(
                key: Key('xb-add-${l.pid}'),
                onTap: () {
                  l.extra.add(_Batch());
                  l.open = true;
                  _changed();
                },
                child: CustomPaint(
                  foregroundPainter: const _DashedBox(wNavy, 10),
                  child: SizedBox(
                    height: 42,
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [const WebIc('lu_plus', size: 14, color: wNavy), const SizedBox(width: 4), Text('دفعة بانتهاء آخر لنفس المادة', style: css(13.33, FontWeight.w800, wNavy, 20))]),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              ..._bc(l, card: true),
              ],
              const SizedBox(height: 10),
              Container(
                key: Key('price-box-${l.pid}'),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFF6F8FC), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE5EAF2))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // a gift: no way of pricing (no cost), the printed price always
                  if (!_gift)
                  _label(
                      'طريقة تسعير البيع',
                      _select('mode-${l.pid}', mode, _modes, (v) {
                        l.mode = v;
                        if (v == 'percent' && !l.mkSet) {
                          l.mkSet = true;
                          if (p != null) l.markup.text = str(entryMarkup(const {}, p));
                        }
                        _changed();
                      })),
                  if (mode == 'percent') ...[if (!_gift) const SizedBox(height: 8), _label('نسبة الإضافة على سعر الشراء (%)', _input(l.markup, 'markup-${l.pid}', number: true, hint: 'مثال: 25', onChanged: (_) {
                            l.mkSet = true;
                            _changed();
                          }), gap: 0)],
                  if (_gift || mode == 'manual' || mode == 'free') ...[
                    if (!_gift || mode == 'percent') const SizedBox(height: 8),
                    _label('سعر البيع المطبوع على الملصق${p != null && floatOf(p['price']) > 0 ? ' (الحالي ${fmtNum(p['price'])})' : ''}', _input(l.price, 'price-${l.pid}', number: true, hint: 'اتركه فارغاً للإبقاء على السعر الحالي'), gap: 0),
                  ],
                  if (mode == 'syndicate' || mode == 'percent') ...[const SizedBox(height: 8), _hint(s, l, it, p, mode, ecost, sell)],
                  if (!_gift && sell > 0 && ecost > 0)
                    Container(
                      key: Key('margin-${l.pid}'),
                      margin: const EdgeInsets.only(top: 16),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(color: sell < ecost ? const Color(0xFFFEE2E2) : const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(10)),
                      child: Text.rich(
                        TextSpan(children: [
                          const TextSpan(text: 'الربح للقطعة: '),
                          TextSpan(text: '${fmtNum(jsRound(sell - ecost))} د.ع (${((sell - ecost) / sell * 100).toStringAsFixed(1)}٪)', style: const TextStyle(fontWeight: FontWeight.w900)),
                        ]),
                        style: css(13.44, FontWeight.w700, sell < ecost ? const Color(0xFF991B1B) : _green, 14.2),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 10),
              _retail(s, l, p),
              if (!_gift) const SizedBox(height: 6),
              if (!_gift)
              Text.rich(
                TextSpan(children: [const TextSpan(text: 'المجموع: '), TextSpan(text: _sumOf(l), style: css(15.2, FontWeight.w700, wNavy, 22.8)), const TextSpan(text: ' د.ع')]),
                key: Key('linesum-${l.pid}'),
                textAlign: TextAlign.left,
                style: css(13.12, FontWeight.w400, wSec, 22.8),
              ),
            ]),
          ),
      ]),
    );
  }

  /// syndHintHtml / markupHintHtml under the pricing.
  Widget _hint(AppState s, _Line l, Json it, Json? p, String mode, double ecost, double sell) {
    final bold = const TextStyle(fontWeight: FontWeight.w900);
    final InlineSpan span;
    if (mode == 'percent') {
      final pct = it['pmarkup'] ?? '';
      span = !(ecost > 0)
          ? const TextSpan(text: 'أدخل سعر الشراء لتُحسب الإضافة.')
          : str(pct).isEmpty
              ? const TextSpan(text: 'أدخل نسبة الإضافة (%).')
              : TextSpan(children: [TextSpan(text: 'سعر الشراء ${fmtNum(ecost)} + ${tidy(floatOf(pct))}% ← '), TextSpan(text: '${fmtNum(sell)} د.ع', style: bold)]);
    } else {
      final r = syndCalc(ecost, s.pricing);
      span = r == null
          ? const TextSpan(text: 'أدخل سعر الشراء (سعر المذخر) ليُحسب السعر تلقائياً.')
          : TextSpan(children: [
              TextSpan(text: 'سعر المذخر ${fmtNum(ecost)} د.ع ≈ \$${(r['usd'] as num).toStringAsFixed(2)} ← نسبة ${r['pct']}% ← '),
              TextSpan(text: '${fmtNum(r['price'])} د.ع', style: bold),
              TextSpan(text: '\n${syndBookText(s.pricing)} · الصرف ${fmtNum(s.pricing['rate'])}', style: const TextStyle(fontSize: 11.2)),
            ]);
    }
    return Text.rich(span, key: Key('computed-${l.pid}'), style: css(12.8, FontWeight.w400, wLabel, 21.76));
  }

  /// «🧩 التجزئة وتسعيرها» (puRetailHtml): folded; the parts, their size and price.
  Widget _retail(AppState s, _Line l, Json? p) {
    final it = l.toJson();
    final item = p ?? const <String, dynamic>{};
    final parts = floatOf(entryParts(it, item)), on = parts > 1;
    // puRetailPriceAuto: from the sell price this list sets
    num auto() {
      final ecost = entryEffCost(it), mode = entryMode(it, item);
      var sell = floatOf(item['price']);
      if (mode == 'percent' && ecost > 0) {
        sell = floatOf(markupCalc(ecost, floatOf(entryMarkup(it, item)), s.pricing));
      } else if (mode == 'syndicate' && ecost > 0) {
        sell = floatOf(syndCalc(ecost, s.pricing)?['price']);
      } else if (floatOf(it['pprice']) > 0) {
        sell = floatOf(it['pprice']);
      }
      return subPriceCalc(sell, parts.truncate());
    }

    num price() {
      final typed = floatOf(entryPartPrice(it, item));
      return typed > 0 ? typed : auto();
    }

    // puRetailWarn: a saved hand price that differs from the one worked out now
    final warn = on && it['rsp'] == null && p != null && entrySubManual(p) && auto() > 0 && auto().round() != floatOf(p['subPrice']).round();

    final size = entryPartSize(it, item);
    final summary = on ? '${tidy(parts)} أجزاء • حجم الجزء ${size.isEmpty ? '—' : size} • سعر الجزء ${fmtNum(price())} د.ع' : 'غير مفعّلة';
    l.rsc ??= null;
    final rsc = l.rsc ?? TextEditingController(text: str(entryParts(const {}, item)));
    final rst = l.rst ?? TextEditingController(text: size);
    final rsp = l.rsp ?? TextEditingController(text: str(entryPartPrice(const {}, item)));
    return Container(
      key: Key('retail-${l.pid}'),
      decoration: BoxDecoration(color: const Color(0xFFF6F8FC), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE5EAF2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          key: Key('retail-bar-${l.pid}'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            l.ropen = !l.ropen;
            _changed();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: LayoutBuilder(builder: (c, box) {
              // the title and the summary share the row as CSS flex does: each
              // gives up room in proportion to its own width
              final titleStyle = css(13.44, FontWeight.w800, wLabel, 21.1), smallStyle = css(12, FontWeight.w700, wMute, 18);
              double wide(String t, TextStyle st) => (TextPainter(text: TextSpan(text: t, style: st), textDirection: TextDirection.rtl, maxLines: 1)..layout()).width;
              final room = box.maxWidth - 14 - 8 - 8;
              var tw = 16 + 5.6 + wide('التجزئة وتسعيرها', titleStyle), sw = wide(summary, smallStyle) + 1;
              if (tw + sw > room) {
                final over = tw + sw - room, sum = tw + sw;
                tw -= over * tw / sum;
                sw -= over * sw / sum;
              }
              return Row(children: [
                SizedBox(width: 14, height: 20.2, child: OverflowBox(maxWidth: 16, maxHeight: 20.2, child: WebIc(l.ropen ? 'lu_chevron_down' : 'lu_chevron_left', size: 16, color: _green))),
                const SizedBox(width: 8),
                SizedBox(
                  width: tw,
                  // the icon goes with the first line of the words, as an inline svg
                  child: Text.rich(TextSpan(children: [
                    const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsetsDirectional.only(end: 5.6), child: WebIc('lu_puzzle', size: 16, color: wLabel))),
                    TextSpan(text: 'التجزئة وتسعيرها', style: titleStyle),
                  ]), style: titleStyle),
                ),
                const Spacer(),
                SizedBox(width: sw, child: Text(summary, key: Key('retail-sum-${l.pid}'), style: smallStyle)),
              ]);
            }),
          ),
        ),
        if (l.ropen)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _label(
                  'عدد الأجزاء في العبوة',
                  _input(rsc, 'rsc-${l.pid}', number: true, hint: 'مثال: 10', onChanged: (_) {
                    l.rsc = rsc;
                    _changed();
                  })),
              const SizedBox(height: 8),
              _label(
                  'حجم الجزء',
                  _input(rst, 'rst-${l.pid}', hint: 'تلقائي', onChanged: (_) {
                    l.rst = rst;
                    _changed();
                  })),
              const SizedBox(height: 8),
              _label(
                  'سعر الجزء (فارغ = يُحسب تلقائياً)',
                  _input(rsp, 'rsp-${l.pid}', number: true, hint: 'تلقائي', onChanged: (_) {
                    l.rsp = rsp;
                    _changed();
                  })),
              const SizedBox(height: 8),
              Text.rich(
                on
                    ? TextSpan(children: [
                        const TextSpan(text: 'سعر الجزء المتوقع: '),
                        TextSpan(text: fmtNum(price()), style: const TextStyle(fontWeight: FontWeight.w900)),
                        const TextSpan(text: ' د.ع'),
                        if (warn)
                          TextSpan(
                              text: '\n⚠ سعر الجزء اليدوي المحفوظ (${fmtNum(p['subPrice'])} د.ع) يختلف عن المحسوب من السعر الجديد (${fmtNum(auto())} د.ع). امسح الخانة ليُحسب تلقائياً.',
                              style: const TextStyle(color: Color(0xFFC0392B))),
                      ])
                    : const TextSpan(text: 'اتركه فارغاً إذا كانت المادة لا تُباع بالتجزئة.'),
                key: Key('retail-hint-${l.pid}'),
                style: css(12, FontWeight.w400, wLabel, 18),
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
    // .pu-tcell: flex 1 each, 10 apart, the 16px chevron at the end
    Widget cell(String label, num value, String key, [Color color = Colors.black]) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, maxLines: 1, style: css(10, FontWeight.w700, wMute, 12)),
            const SizedBox(height: 2),
            Text(fmtNum(value), key: Key(key), maxLines: 1, style: css(16, FontWeight.w800, color, 19)),
          ]),
        );
    Widget row(String label, Widget end, {Color color = _ink}) => Row(children: [Expanded(child: Text(label, style: css(14.4, FontWeight.w800, color, 21.6))), const SizedBox(width: 10), end]);
    return _card(key: const Key('pe-totals'), [
      GestureDetector(
        key: const Key('pe-totals-open'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _totalsOpen = !_totalsOpen),
        child: SizedBox(
          height: 33,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            cell('مجموع الفاتورة', total, 'pe-total'),
            const SizedBox(width: 10),
            cell('المتبقي للمذخر (دين)', rem, 'pe-rem', _amber),
            const SizedBox(width: 10),
            SizedBox(width: 16, height: 33, child: OverflowBox(maxWidth: 16, child: Center(child: WebIc(_totalsOpen ? 'lu_chevron_up' : 'lu_chevron_down', size: 16, color: Colors.black)))),
          ]),
        ),
      ),
      if (_totalsOpen) ...[
        const SizedBox(height: 14),
        const DottedLine(),
        const SizedBox(height: 8),
        row('مبلغ الاسترجاع', SizedBox(width: 140, child: _input(_ret, 'pe-return', number: true, hint: '0', size: 15.2))),
        const SizedBox(height: 6),
        row('الصافي بعد الاسترجاع', Text(fmtNum(net), key: const Key('pe-net'), style: css(14.4, FontWeight.w900, wNavy, 21.6)), color: wNavy),
        const SizedBox(height: 6),
        row('المبلغ المدفوع الآن', SizedBox(width: 140, child: _cash ? _input(cashPaid, 'pe-paid', number: true, enabled: false, size: 15.2) : _input(_paid, 'pe-paid', number: true, hint: '0', size: 15.2))),
      ],
    ]);
  }

  /// #puEditBar: the list being edited, and the way out of it.
  /// The card bar of a gift line: «🎁 N مجاناً».
  Widget _giftSum(_Line l) => Text.rich(
        TextSpan(children: [
          const WidgetSpan(alignment: PlaceholderAlignment.middle, child: WebIc('lu_gift', size: 14.58, color: wSec)),
          const TextSpan(text: ' '),
          TextSpan(text: fmtNum(int.tryParse(_count(l.bonus)) ?? 0), style: css(13.76, FontWeight.w700, wNavy)),
          const TextSpan(text: ' مجاناً'),
        ]),
        key: Key('gsum-${l.pid}'),
        maxLines: 1,
        style: css(12.16, FontWeight.w400, wSec),
      );

  /// .pu-giftbar: what a gift list is, back to a normal list, and (editing) its delete.
  Widget _giftBar() {
    const ink = Color(0xFF92400E);
    Widget button(String key, String text, VoidCallback onTap, {bool danger = false}) => Box(
          key: Key(key),
          height: 29,
          radius: 8,
          color: danger ? const Color(0xFFB91C1C) : Colors.white,
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(text, style: css(13.333, FontWeight.w800, danger ? Colors.white : ink, 14)),
        );
    final text = Text.rich(
      const TextSpan(children: [
        WidgetSpan(alignment: PlaceholderAlignment.middle, child: WebIc('lu_gift', size: 15.73, color: ink)),
        TextSpan(text: ' قائمة بونص مجاني من مذخر — تُضاف للمخزن ولا تدخل سجل الوارد ولا حساباته.'),
      ]),
      style: css(13.12, FontWeight.w800, ink, 20.49),
    );
    return Container(
      key: const Key('pe-giftbar'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: text), const SizedBox(width: 8), button('pe-gift-normal', 'وارد عادي', _toNormal)]),
        if (_editId != null) ...[const SizedBox(height: 8), Row(children: [button('pe-gift-del', 'حذف القائمة', _giftCancel, danger: true)])],
      ]),
    );
  }

  Widget _editBar() => Container(
        key: const Key('pe-editbar'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: const Color(0xFFE0F2FE), border: Border.all(color: const Color(0xFF38BDF8)), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsetsDirectional.only(end: 4), child: WebIc('lu_pencil', size: 16.1, color: Color(0xFF075985)))),
                const TextSpan(text: 'أنت تعدّل فاتورة مسجّلة — سيُصحَّح المخزن تلقائياً بالفرق.'),
              ]),
              style: css(13.44, FontWeight.w800, const Color(0xFF075985), 20.6),
            ),
          ),
          const SizedBox(width: 10),
          Box(
            key: const Key('pe-edit-cancel'),
            // flex-shrink beside the text: 66 px at 360, a sixth of every px more
            width: 66 + max(0, MediaQuery.sizeOf(context).width - 360) * .163,
            height: 42,
            radius: 8,
            color: const Color(0xFF0369A1),
            onTap: _cancelEdit,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text('إلغاء التعديل', textAlign: TextAlign.center, style: css(13.333, FontWeight.w400, Colors.white, 15.5)),
          ),
        ]),
      );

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
    final table = s.purchaseView != 'cards';
    final width = MediaQuery.sizeOf(context).width;
    final page = CustomScrollView(
      key: const Key('pe-list'),
      slivers: [
        SliverPadding(padding: const EdgeInsets.fromLTRB(10, 10, 10, 10), sliver: SliverToBoxAdapter(child: _form(s, names))),
        SliverPersistentHeader(pinned: true, delegate: _Sticky(64, _search(s, width))),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(10, 0, 10, 73.9 + (widget.embedded ? 0 : MediaQuery.paddingOf(context).bottom)),
          sliver: SliverToBoxAdapter(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_lines.isNotEmpty)
                Padding(padding: const EdgeInsets.fromLTRB(2, 4, 2, 0), child: Text(key: const Key('pe-count'), 'عدد المواد في الفاتورة: ${_lines.length}', style: css(14.4, FontWeight.w900, _green, 21.6))),
              const SizedBox(height: 8),
              if (_gift) ...[_giftBar(), const SizedBox(height: 8)],
              if (_editId != null) ...[_editBar(), const SizedBox(height: 8)],
              // puGiftUi: a gift list has no quick table nor totals (the web's
              // table view would hide its cards too: they show)
              if (!_gift) ...[_viewBar(s, table), const SizedBox(height: 8)],
              if (table && !_gift) _table(s) else _cards(s),
              if (!_gift) ...[_totals(), const SizedBox(height: 10)],
              _label('ملاحظات', _input(_notes, 'pe-notes', lines: 2, height: 48)),
              const SizedBox(height: 2),
              Container(
                color: const Color(0xFFE8ECF3),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Opacity(
                    opacity: _saving ? .5 : 1,
                    child: Box(
                      key: const Key('pe-save'),
                      height: 44,
                      color: wGold,
                      border: wGold,
                      radius: 12,
                      onTap: _saving ? null : _save,
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        if (_gift && _editId == null) const WebIc('lu_gift', size: 14.97, color: wNavy) else WebIc(_editId != null ? 'lu_save' : 'lu_circle_check', size: 15, color: wNavy),
                        SizedBox(width: _gift && _editId == null ? 7 : 6),
                        Padding(padding: const EdgeInsets.only(top: 1.6), child: Text(_editId != null ? 'حفظ التعديلات' : (_gift ? 'حفظ البونص وإضافته للمخزن' : 'حفظ الوارد وإضافته للمخزن'), style: css(12.48, FontWeight.w800, wNavy, 18.7))),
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
                      const WebIc('lu_plus', size: 12, color: wNavy),
                      const SizedBox(width: 3),
                      Padding(padding: const EdgeInsets.only(top: 2.4), child: Text('جديد', style: css(12.48, FontWeight.w800, wNavy, 18.7))),
                    ]),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ],
    );
    // nothing on the page answers while the save is in flight, the header too
    final body = AbsorbPointer(absorbing: _saving, child: page);
    if (widget.embedded) return PopScope(canPop: !_saving, child: body);
    return AbsorbPointer(
      absorbing: _saving,
      child: PopScope(canPop: !_saving, child: Scaffold(backgroundColor: wBarBg, body: Column(children: [header, Expanded(child: page)]))),
    );
  }
}

/// The search row stays under the header once the page goes past it.
/// dispNameHtml: the name, the pack and the company, «|» between them.
InlineSpan dispNameSpan(AppState s, Json p, TextStyle style) {
    final full = s.forms.dispName(p), name = str(p['name']).trim(), brand = str(p['brand']).trim();
    var mid = full;
    if (name.isNotEmpty && mid.startsWith(name)) mid = mid.substring(name.length).replaceFirst(RegExp(r'^ \| '), '');
    if (brand.isNotEmpty && mid.endsWith(brand)) mid = mid.substring(0, mid.length - brand.length).replaceFirst(RegExp(r' \| $'), '');
    final parts = [name, mid, brand].where((x) => x.isNotEmpty).toList();
    // " <span class=dn-sep>|</span> ": a space, the bar with 2 px each side (margin: 0 2px), a space
    final gap = style.copyWith(letterSpacing: 2);
    final sep = style.copyWith(color: wMute, fontWeight: FontWeight.w700);
    return TextSpan(style: style, children: [
      for (var i = 0; i < parts.length; i++) ...[
        if (i > 0) ...[TextSpan(text: ' ', style: gap), TextSpan(text: '|', style: sep.copyWith(letterSpacing: 2)), const TextSpan(text: ' ')],
        TextSpan(text: parts[i]),
      ],
    ]);
  }

/// .pk-row (productPickHtml): the item's picture (or the pill), its name and [sub].
Widget pickRow(AppState s, Json p, String key, String sub, VoidCallback onTap) {
    final img = str(p['img']);
    return InkWell(
      key: Key(key),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF2F6)))),
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: const Color(0xFFEEF2F8), borderRadius: BorderRadius.circular(10), border: Border.all(color: wLine)),
            child: img.startsWith('http') ? Image.network(img, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()) : const Center(child: WebIc('lu_pill', size: 20.8, color: wText)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text.rich(dispNameSpan(s, p, css(14.4, FontWeight.w900, wText, sub.isEmpty ? 21 : 17)), textDirection: TextDirection.ltr, textAlign: TextAlign.right),
              // <i class="pk-arch">مؤرشفة</i>
              if (truthy(p['arch'])) ...[
                const SizedBox(height: 1),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    margin: const EdgeInsetsDirectional.only(start: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                    decoration: BoxDecoration(color: wAmberSoft, borderRadius: BorderRadius.circular(999)),
                    child: Text('مؤرشفة', style: css(12, FontWeight.w800, const Color(0xFF92400E), 18)),
                  ),
                ),
              ],
              if (sub.isNotEmpty) ...[
                const SizedBox(height: 1),
                Text(sub, style: css(12, FontWeight.w800, const Color(0xFFB45309), 14)),
              ],
            ]),
          ),
        ]),
      ),
    );
  }


class _Sticky extends SliverPersistentHeaderDelegate {
  _Sticky(this.height, this.child);
  final double height;
  final Widget child;
  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => SizedBox.expand(child: child);
  @override
  bool shouldRebuild(_Sticky old) => true;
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
  const DottedLine({super.key, this.color = wSoftLine});
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(height: 1, width: double.infinity, child: CustomPaint(painter: _Dash(color)));
}

class _Dash extends CustomPainter {
  _Dash(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 3, 1), p);
    }
  }

  @override
  bool shouldRepaint(_Dash old) => false;
}
