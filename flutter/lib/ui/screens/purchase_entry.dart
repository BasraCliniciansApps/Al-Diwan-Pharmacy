// A new purchase list (puSave0). Manager only, saved online only; the draft is
// kept on the phone until the list is known to be on the server. Editing,
// cancelling and returns stay in the current app.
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
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';
import 'purchases.dart';
import 'stock_forms.dart' show pickMonth;

const _modes = [('manual', 'تسعيرة الوزارة'), ('free', 'يدوي'), ('syndicate', 'تسعيرة النقابة'), ('percent', 'بنسبة مئوية')];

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
  const PurchaseEntryScreen({super.key});
  @override
  State<PurchaseEntryScreen> createState() => _PurchaseEntryState();
}

class _PurchaseEntryState extends State<PurchaseEntryScreen> {
  final _supplier = TextEditingController(), _no = TextEditingController(), _paid = TextEditingController(), _notes = TextEditingController(), _find = TextEditingController();
  final _lines = <_Line>[];
  bool _cash = false, _saving = false, _loaded = false;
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
    _notes.text = str(d?['notes']);
    _find.clear();
    _cash = truthy(d?['cash']);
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
        'cash': _cash,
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

  Future<void> _clear() async {
    if (!await appConfirm(context, title: 'مسح المسودة؟', text: 'يُمسح كل ما أُدخل في هذه القائمة.', confirm: 'نعم، مسح', cancel: 'رجوع') || !mounted) return;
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
    if (!_cash && floatOf(draft['paid']) > entryTotal(draft) + 1e-6) return _refuse('المدفوع أكبر من مجموع القائمة');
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
    final month = _date.substring(0, 7);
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
    final total = entryTotal(draft);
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
      if (mounted) Navigator.pop(context);
      return;
    }
    await s.purchases.writeDraft(null);
    await s.busy(() => s.purchases.refresh(soon: true));
    if (!mounted) return;
    await appNotice(context, title: 'حُفظت القائمة وأُضيفت الكميات', text: 'لا تُدخل هذه الكميات أيضاً عبر «استلام كمية».');
    if (mounted) Navigator.pop(context);
  }

  void _add(Json p) {
    final pid = intOf(p['id']);
    FocusScope.of(context).unfocus();
    _find.clear();
    if (_lines.any((l) => l.pid == pid)) {
      appToast(context, 'المادة موجودة في القائمة');
      return setState(() {});
    }
    if (_lines.length >= maxEntryLines) {
      appToast(context, 'بلغت القائمة حدها من المواد');
      return setState(() {});
    }
    _lines.add(_Line(pid));
    _changed();
  }

  Widget _box(List<Widget> children, {Key? key, Color color = Colors.white}) => Container(
        key: key,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _labelled(String label, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, FontWeight.w700, textSub)),
        const SizedBox(height: 3),
        field,
      ]);

  Widget _field(String label, TextEditingController c, String key, {bool number = true, String hint = ''}) => _labelled(
        label,
        AppField(key: Key(key), controller: c, hint: hint, ltr: number, keyboard: number ? const TextInputType.numberWithOptions(decimal: true) : null, onChanged: (_) => _changed()),
      );

  Widget _pairRow(Widget a, Widget b) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]));

  Widget _month(String value, String key, ValueChanged<String> set) => _labelled(
        'تاريخ النفاذ',
        ChoiceBox(value.isEmpty ? 'بلا تاريخ' : value, key: Key(key), height: 48, onTap: () async {
          FocusScope.of(context).unfocus();
          final e = await pickMonth(context, value, AppScope.read(context).today);
          if (e == null || !mounted) return;
          set(e);
          _changed();
        }),
      );

  Widget _dateRow(AppState s) {
    final y = intOf(_date.substring(0, 4)), m = intOf(_date.substring(5, 7)), day = intOf(_date.substring(8, 10));
    void set(int yy, int mm, int dd) {
      final last = DateTime(yy, mm + 1, 0).day;
      _date = '$yy-${'$mm'.padLeft(2, '0')}-${'${min(dd, last)}'.padLeft(2, '0')}';
      _changed();
    }

    Widget pick(String key, String label, List<int> values, int value, void Function(int) picked) =>
        Expanded(child: PickField(key: Key(key), label: label, options: [for (final v in values) ('$v', '$v')], value: '$value', onPicked: (v) => picked(intOf(v))));

    return Row(textDirection: TextDirection.ltr, children: [
      pick('pe-day', '$day', [for (var i = 1; i <= DateTime(y, m + 1, 0).day; i++) i], day, (v) => set(y, m, v)),
      const SizedBox(width: 8),
      pick('pe-month', '$m', [for (var i = 1; i <= 12; i++) i], m, (v) => set(y, v, day)),
      const SizedBox(width: 8),
      pick('pe-year', '$y', [for (var i = s.today.year - 2; i <= s.today.year; i++) i], y, (v) => set(v, m, day)),
    ]);
  }

  Widget _line(AppState s, int i) {
    final l = _lines[i];
    final p = s.product('${l.pid}');
    final it = l.toJson();
    final mode = p == null ? 'manual' : entryMode(it, p);
    final computed = p == null ? 0 : entryNewPrice(it, p, s.pricing);
    return _box(key: Key('line-${l.pid}'), [
      Row(children: [
        Expanded(child: Text(p == null ? 'مادة غير موجودة' : s.forms.dispName(p), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: p == null ? null : TextDirection.ltr, style: ts(14, FontWeight.w800, navy))),
        const SizedBox(width: 8),
        SizedBox(
          width: 64,
          child: ChoiceBox('حذف', key: Key('line-del-${l.pid}'), height: 34, onTap: () async {
            if (!await appConfirm(context, title: 'حذف المادة من القائمة؟', text: p == null ? '' : str(p['name']), confirm: 'حذف', cancel: 'رجوع') || !mounted) return;
            _lines.remove(l);
            _changed();
          }),
        ),
      ]),
      const SizedBox(height: 8),
      _pairRow(_field('العدد (علبة)', l.qty, 'qty-${l.pid}', hint: '0'), _field('بونص (مجاني)', l.bonus, 'bonus-${l.pid}', hint: '0')),
      _pairRow(_field('سعر الشراء', l.cost, 'cost-${l.pid}'), _month(l.expiry, 'exp-${l.pid}', (e) => l.expiry = e)),
      _pairRow(
        _field('رقم الدفعة (اختياري)', l.batch, 'batch-${l.pid}', number: false),
        _labelled('طريقة التسعير', PickField(key: Key('mode-${l.pid}'), label: _modes.firstWhere((m) => m.$1 == mode).$2, options: [for (final m in _modes) (m.$1, m.$2)], value: mode, onPicked: (v) {
          l.mode = v;
          if (v == 'percent' && l.markup.text.isEmpty && p != null) l.markup.text = str(entryMarkup(const {}, p));
          _changed();
        })),
      ),
      if (mode == 'percent') _pairRow(_field('نسبة الإضافة (%)', l.markup, 'markup-${l.pid}'), _labelled('سعر البيع', _fixed(money(computed))))
      else if (mode == 'syndicate') _pairRow(_labelled('سعر البيع', _fixed(money(computed))), const SizedBox.shrink())
      else _pairRow(_field('سعر البيع', l.price, 'price-${l.pid}', hint: p == null ? '' : 'الحالي ${fmtNum(p['price'])}'), const SizedBox.shrink()),
      for (var j = 0; j < l.extra.length; j++) ...[
        Row(children: [
          Expanded(child: Text('دفعة ${j + 2}', style: ts(12.5, FontWeight.w800, navy))),
          SizedBox(
            width: 92,
            child: ChoiceBox('حذف الدفعة', height: 32, onTap: () async {
              if (!await appConfirm(context, title: 'حذف هذه الدفعة؟', text: 'دفعة ${j + 2}', confirm: 'حذف', cancel: 'رجوع') || !mounted) return;
              l.extra.removeAt(j);
              _changed();
            }),
          ),
        ]),
        const SizedBox(height: 6),
        _pairRow(_field('العدد (علبة)', l.extra[j].qty, 'xq-${l.pid}-$j', hint: '0'), _month(l.extra[j].expiry, 'xe-${l.pid}-$j', (e) => l.extra[j].expiry = e)),
        _pairRow(_field('رقم الدفعة (اختياري)', l.extra[j].batch, 'xb-${l.pid}-$j', number: false), const SizedBox.shrink()),
      ],
      ChoiceBox('دفعة بانتهاء آخر', key: Key('line-more-${l.pid}'), height: 36, onTap: () {
        l.extra.add(_Batch());
        _changed();
      }),
    ]);
  }

  Widget _fixed(String text) => Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12)),
        child: Text(text, maxLines: 1, style: ts(15, FontWeight.w800, navy)),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    const header = AppHeader(title: 'قائمة شراء جديدة', icon: 'tile_purch');
    if (!s.isOwner) return const Scaffold(body: Column(children: [header]));
    final d = s.purchases.data;
    final found = _find.text.trim().isEmpty ? const <Json>[] : s.search(_find.text).take(8).toList();
    final names = d == null ? const <String>[] : (d.names.values.where((n) => n.trim().isNotEmpty).toList()..sort());
    final blocked = _blocked(s);
    final head = <Widget>[
      _box([
        _field('المذخر المجهز', _supplier, 'pe-supplier', number: false),
        if (names.isNotEmpty) ...[
          const SizedBox(height: 6),
          PickField(key: const Key('pe-suppliers'), label: 'اختر من المذاخر', options: [for (final n in names) (n, n)], value: _supplier.text, onPicked: (v) {
            _supplier.text = v ?? '';
            _changed();
          }),
        ],
        const SizedBox(height: 8),
        _field('رقم فاتورة المذخر', _no, 'pe-no', number: false),
        const SizedBox(height: 8),
        _labelled('التاريخ', _dateRow(s)),
        SizedBox(
          height: 44,
          child: Row(children: [
            Expanded(child: Text('شراء نقدي', style: ts(14, FontWeight.w800, navy))),
            Switch(key: const Key('pe-cash'), value: _cash, onChanged: (v) {
              _cash = v;
              _changed();
            }),
          ]),
        ),
        if (!_cash) ...[_field('المدفوع', _paid, 'pe-paid', hint: '0'), const SizedBox(height: 8)],
        _field('ملاحظات', _notes, 'pe-notes', number: false),
      ]),
    ];
    final tail = <Widget>[
      AppField(key: const Key('pe-find'), controller: _find, hint: 'أضف مادة: الاسم أو الباركود', onChanged: (_) => setState(() {})),
      const SizedBox(height: 6),
      for (final p in found)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: ChoiceBox(s.forms.dispName(p), key: Key('found-${p['id']}'), height: 40, onTap: () => _add(p)),
        ),
      _box([pair('المجموع', '${money(entryTotal(_draft()))} د.ع', key: const Key('pe-total'))]),
      if (blocked != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(blocked, key: const Key('pe-blocked'), textAlign: TextAlign.center, style: ts(13, FontWeight.w800, goldDark))),
      Row(children: [
        Expanded(child: AppButton('حفظ القائمة', key: const Key('pe-save'), onTap: _saving || blocked != null ? null : _save)),
        const SizedBox(width: 10),
        Expanded(child: AppButton('مسح المسودة', key: const Key('pe-clear'), color: soft, textColor: navy, onTap: _saving ? null : _clear)),
      ]),
    ];
    // nothing on the page answers while the save is in flight, the header too
    return AbsorbPointer(absorbing: _saving, child: PopScope(
      canPop: !_saving,
      child: Scaffold(
        body: Column(children: [
          header,
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 24 + MediaQuery.paddingOf(context).bottom),
              itemCount: head.length + _lines.length + tail.length,
              itemBuilder: (c, i) => i < head.length ? head[i] : (i < head.length + _lines.length ? _line(s, i - head.length) : tail[i - head.length - _lines.length]),
            ),
          ),
        ]),
      ),
    ));
  }
}
