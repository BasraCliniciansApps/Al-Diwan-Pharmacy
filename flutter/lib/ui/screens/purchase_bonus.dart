// «البونص» of the incoming «السجلات» tab: a copy of the web's #puPane-bonus
// (ledger3.js lgInitBonus, lgRenderBonus, lgBonusLine, lgBonusOpenInv;
// ledger5.js lgBreqAdd, lgBreqDel, lgBreqDelImported, lgbScan; ledger4.js lgOptWrap).
import '../web/date_pick.dart';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/barcode.dart' show parseGS1, cleanBarcode;
import '../../core/js.dart';
import '../../core/ledger.dart';
import '../../core/ledger_bonus.dart';
import '../../core/ledger_pay.dart';
import '../../core/purchase_entry.dart' show draftItems;
import '../../core/purchases.dart';
import '../app_state.dart';
import '../list_edits.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../web/tools.dart' show headerTools;
import 'purchase_log.dart' show dmy, puEditDraft;
import 'purchase_month.dart';
import 'purchase_return_new.dart' show bidiDir;
import 'scanner.dart' show scanCode;

const _mute = Color(0xFF5B6B82), _navy = Color(0xFF0F1C38), _line = Color(0xFFCBD5E1), _slate = Color(0xFF475569), _sub = Color(0xFF5B6578);
const _monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

String _iso(DateTime d) => '${d.year}-${lgPad(d.month)}-${lgPad(d.day)}';

/// An input type=month as Chrome shows it: «June 2028», or its dashes.
String monthText(String m) => m.length == 7 ? '${_monthNames[((int.tryParse(m.substring(5)) ?? 1) - 1).clamp(0, 11)]} ${m.substring(0, 4)}' : '--------- ----';

class PurchaseBonus extends StatefulWidget {
  const PurchaseBonus({super.key, this.onEdit});

  /// lgBonusOpenInv: «وارد جديد» with the list in it.
  final VoidCallback? onEdit;

  @override
  State<PurchaseBonus> createState() => _PurchaseBonusState();
}

class _PurchaseBonusState extends State<PurchaseBonus> {
  bool _open = false, _busy = false;
  String _type = 'month', _month = '', _sup = '';
  final _year = TextEditingController();
  Json _yearWas = const {};

  @override
  void initState() {
    super.initState();
    Future(() async {
      final s = AppScope.read(context);
      Json o = {};
      try {
        o = (jsonDecode(await s.db.getDevice('lg_opts') ?? '{}') as Map).cast<String, dynamic>();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        // lgRgInit: this month and this year to start with
        _month = '${s.today.year}-${lgPad(s.today.month)}';
        _year.text = '${s.today.year}';
        if (payTypes.any((t) => t.$1 == o['lgbType'])) _type = o['lgbType'];
        if (o['lgbMonth'] is String && RegExp(r'^\d{4}-\d{2}$').hasMatch(o['lgbMonth'])) _month = o['lgbMonth'];
        if (o['lgbYear'] is String && RegExp(r'^\d+$').hasMatch(o['lgbYear'])) _year.text = o['lgbYear'];
        if (o['lgbSup'] is String) _sup = o['lgbSup'];
        _yearWas = _opts();
      });
    });
  }

  @override
  void dispose() {
    _year.dispose();
    super.dispose();
  }

  Json _opts() => {'lgbType': _type, 'lgbMonth': _month, 'lgbYear': _year.text, 'lgbSup': _sup};

  /// lgOptSave: only the choice that changed is kept on this phone.
  void _set(VoidCallback f, [Json? before]) {
    final was = before ?? _opts();
    setState(f);
    final now = _opts();
    lgOptPut(AppScope.read(context).db, {for (final e in now.entries) if (was[e.key] != e.value) e.key: e.value});
  }

  PayRange _range(AppState s) => payRange(_type, month: _month, year: RegExp(r'^\d+$').hasMatch(_year.text.trim()) ? _year.text.trim() : '', now: s.today);

  /// lgOptRestore keeps a supplier only while the list has it.
  String _supIn(PurData d) => _sup.isNotEmpty && supplierNames(d).contains(_sup) ? _sup : '';

  String _summary(PurData d) => [
        payTypes.firstWhere((t) => t.$1 == _type).$2,
        if (_type == 'month' && _month.isNotEmpty) _month,
        if (_type == 'year' && _year.text.isNotEmpty) _year.text,
        if (_supIn(d).isNotEmpty) _supIn(d),
      ].join(' • ');

  /// The item's sale price, by its id, else by its name (products.find).
  double _price(AppState s, int pid, String name) {
    final p = s.product('$pid') ?? s.products.where((x) => puKey(x['name']) == puKey(name)).firstOrNull;
    return p == null ? 0 : num0(p['price']);
  }

  List<BonusRow> _rows(AppState s, PurData d) => bonusRows(d, _range(s), all: _type == 'all', sup: _supIn(d), price: (pid, name) => _price(s, pid, name), now: s.today);

  // ---- the page ----

  Widget _filters(PurData d) {
    Widget pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);
    final type = regField('الفترة', regSelect(payTypes.firstWhere((t) => t.$1 == _type).$2, key: const Key('bn-type'), onTap: () async {
      final v = await regChoose(context, payTypes, _type, 'bn-type');
      if (v != null) _set(() => _type = v);
    }));
    final second = switch (_type) {
      'month' => regField('الشهر', regSelect(monthText(_month), key: const Key('bn-month'), icon: 'lu_calendar_days', onTap: () async {
          final v = await regPickMonth(context, _month);
          if (v != null) _set(() => _month = v);
        })),
      'year' => regField(
          'السنة',
          SizedBox(
            height: 48,
            child: TextField(
              key: const Key('bn-year'),
              controller: _year,
              keyboardType: TextInputType.number,
              style: css(16, FontWeight.w400, _navy, 24),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                filled: true,
                fillColor: Colors.white,
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF718096))),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
              ),
              onChanged: (_) {
                _set(() {}, _yearWas);
                _yearWas = _opts();
              },
            ),
          ),
        ),
      _ => null,
    };
    final names = supplierNames(d);
    final cur = _supIn(d);
    final sup = regField('المذخر', regSelect(cur.isEmpty ? 'كل المذاخر' : cur, key: const Key('bn-sup'), onTap: () async {
      final v = await regChoose(context, [('', 'كل المذاخر'), for (final n in names) (n, n)], cur, 'bn-sup');
      if (v != null) _set(() => _sup = v);
    }));
    final cells = [type, if (second != null) second, sup];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < cells.length; i += 2) ...[
        if (i > 0) const SizedBox(height: 8),
        pair(cells[i], i + 1 < cells.length ? cells[i + 1] : const SizedBox()),
      ],
    ]);
  }

  Widget _tbButton(String label, {required Key key, String? icon, bool plus = false, bool primary = false, required VoidCallback onTap}) {
    final ink = primary ? Colors.white : _navy;
    final style = css(12.48, FontWeight.w800, ink, 18.7);
    return Box(
      key: key,
      height: 44,
      radius: 12,
      color: primary ? _navy : Colors.white,
      border: primary ? _navy : _line,
      onTap: onTap,
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (icon != null) ...[WebIc(icon, size: 14.97, color: ink), const SizedBox(width: 7)],
        // «＋» (a full-width plus): the plain «+» in its 12.5 px
        if (plus) SizedBox(width: 12.5, child: Center(child: Text('+', style: style))),
        Text(plus ? ' $label' : label, style: style),
      ]),
    );
  }

  /// «🎁 قائمة بونص», «＋ بونص من مندوب / عرض», «🗑 حذف الطلبات المستوردة», then Excel and print.
  Widget _actions(AppState s) => regActions(context,
      lead: _tbButton('قائمة بونص (إدخال كامل)', key: const Key('bn-gift'), icon: 'lu_gift', primary: true, onTap: () => _gift(s)),
      row: [
        _tbButton('بونص من مندوب / عرض', key: const Key('bn-req'), plus: true, onTap: () => _form(s, null)),
        _tbButton('حذف الطلبات المستوردة', key: const Key('bn-imp-del'), onTap: () => _delImported(s)),
      ]);

  Widget _sum(List<BonusRow> rows, PayRange rg) {
    double t(double Function(BonusRow) f) => rows.fold(0.0, (a, x) => a + f(x));
    return Container(
      key: const Key('bn-sum'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('البونص — ${rg.label}', style: css(16, FontWeight.w400, Colors.white, 24)),
        const SizedBox(height: 4),
        // the amount, then <small> pushed to the end (margin-inline-start:
        // auto): beside it when both fit, else on its own row(s) at the end
        LayoutBuilder(builder: (c, box) {
          final big = Text('${fmtNum(t((x) => x.vSale))} د.ع', style: css(22.4, FontWeight.w700, const Color(0xFFF4B73F), 33.6));
          final smallStyle = css(40 / 3, FontWeight.w400, Colors.white.withValues(alpha: .8), 20);
          final small = 'قيمته بسعر البيع (ربحك المتوقع) • بالكلفة (توفيرك): ${fmtNum(t((x) => x.vCost))} • ${fmtNum(t((x) => x.qty))} عبوة';
          double w(String text, TextStyle st) {
            final tp = TextPainter(text: TextSpan(text: text, style: st), textDirection: TextDirection.rtl, maxLines: 1)..layout();
            final out = tp.width;
            tp.dispose();
            return out;
          }

          final bw = w('${fmtNum(t((x) => x.vSale))} د.ع', css(22.4, FontWeight.w700, Colors.white, 33.6));
          if (bw + 12 + w(small, smallStyle) <= box.maxWidth) {
            return Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [big, const Spacer(), Text(small, style: smallStyle)]);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            big,
            const SizedBox(height: 4),
            Align(alignment: AlignmentDirectional.centerEnd, child: Text(small, style: smallStyle)),
          ]);
        }),
      ]),
    );
  }

  /// .bn-day: the date, then a line to the end.
  Widget _day(String date) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
        child: SizedBox(
          height: 18.72,
          child: Row(children: [
            Text(date.isNotEmpty ? dmy(date) : 'بلا تاريخ', style: css(12.48, FontWeight.w800, _mute, 18.72)),
            const SizedBox(width: 8),
            Expanded(child: Container(height: 1, color: const Color(0xFFE2E8F0))),
          ]),
        ),
      );

  /// .bn-card.
  Widget _card(AppState s, BonusRow x) {
    final none = !(x.vSale > 0);
    final tag = x.xid.isNotEmpty
        ? Container(
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(999)),
            child: Center(widthFactor: 1, child: Text(x.bi ? 'غير مربوط بقائمة' : 'هدية/عرض', style: css(12, FontWeight.w800, const Color(0xFF92400E), 18))),
          )
        : null;
    return GestureDetector(
      key: Key('bn-card-${x.xid.isNotEmpty ? x.xid : '${x.rid}-${x.li}'}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => x.xid.isNotEmpty ? _form(s, x.xid) : (x.bo ? _lineSheet(s, x) : _openInv(s, x.rid)),
      child: Container(
        margin: const EdgeInsets.only(bottom: 0),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE5EAF2))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 22.8,
            child: Row(children: [
              Expanded(
                child: Text(x.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                    textAlign: TextAlign.right,
                    textDirection: TextDirection.ltr,
                    style: css(14.72, FontWeight.w700, _navy, 22.08)),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 64),
                child: Text(none ? '—' : fmtNum(x.vSale), textAlign: TextAlign.left, style: css(15.2, none ? FontWeight.w700 : FontWeight.w800, none ? _mute : _navy, 22.8)),
              ),
            ]),
          ),
          const SizedBox(height: 5),
          Row(children: [
            SizedBox(
              height: 22.52,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const WebIc('lu_gift', size: 14.39, color: Color(0xFF0F172A)),
                  const SizedBox(width: 4),
                  Text('${fmtNum(x.qty)} مجاني', style: css(12, FontWeight.w800, const Color(0xFF0F172A), 18)),
                ]),
              ),
            ),
            const SizedBox(width: 6),
            if (tag != null) tag,
            if (x.xid.isEmpty) ...[
              const Spacer(),
              Box(
                key: Key('bn-px-${x.rid}-${x.li}'),
                height: 48,
                radius: 12,
                color: Colors.white,
                border: _line,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                onTap: () => _lineSheet(s, x),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const WebIc('lu_banknote', size: 14.39, color: _navy),
                  const SizedBox(width: 6),
                  Text('سعر / حذف', style: css(12, FontWeight.w800, _navy, 18)),
                ]),
              ),
            ],
          ]),
          const SizedBox(height: 5),
          Text('${x.sup}${x.no.isNotEmpty ? ' • قائمة ${x.no}' : ''}', style: css(12, FontWeight.w400, _mute, 18)),
        ]),
      ),
    );
  }

  List<Widget> _list(AppState s, List<BonusRow> rows) {
    if (rows.isEmpty) {
      return [
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.all(30),
          child: Text('لا يوجد بونص في هذه الفترة. أضفه من خانة «بونص» عند إدخال الوارد.', textAlign: TextAlign.center, style: css(16, FontWeight.w700, _mute, 24)),
        ),
      ];
    }
    String? last;
    final out = <Widget>[];
    for (final (i, x) in rows.indexed) {
      if (x.date != last) {
        out.add(Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 0), child: _day(x.date)));
      } else {
        out.add(const SizedBox(height: 8));
      }
      last = x.date;
      out.add(_card(s, x));
    }
    out.add(const SizedBox(height: 8));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data;
    if (d == null) return const SizedBox.shrink();
    final rg = _range(s);
    final rows = _rows(s, d);
    Widget pad(Widget w) => SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 10), sliver: SliverToBoxAdapter(child: w));
    return CustomScrollView(key: const Key('bn-list'), slivers: [
      const SliverToBoxAdapter(child: SizedBox(height: 14)),
      pad(regHead('البونص', 'المواد المجانية وربحها')),
      const SliverToBoxAdapter(child: SizedBox(height: 10)),
      pad(RegOpts(open: _open, summary: _summary(d), onToggle: () => setState(() => _open = !_open), child: _filters(d))),
      const SliverToBoxAdapter(child: SizedBox(height: 10)),
      // .bill-actions is sticky (top 95 px): it goes up under the strip of tabs
      // until its last two rows only are seen
      SliverPersistentHeader(pinned: true, delegate: _Sticky(_actions(s))),
      pad(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 10),
        _sum(rows, rg),
        ..._list(s, rows),
      ])),
      SliverToBoxAdapter(child: SizedBox(height: 63.8 + MediaQuery.paddingOf(context).bottom)),
    ]);
  }

  // ---- the actions; writes through list_edits.dart ----

  Future<bool> _run(Future<String?> Function() f) async {
    if (_busy) return false;
    setState(() => _busy = true);
    final s = AppScope.read(context);
    final why = await s.busy(f);
    if (!mounted) return false;
    setState(() => _busy = false);
    if (why != null) await webAlert(context, why);
    return why == null;
  }

  /// puGiftNew: «وارد جديد» as a list of bonus.
  Future<void> _gift(AppState s) async {
    final was = await s.purchases.readDraft();
    if (!mounted) return;
    final items = was != null && draftItems(was).isNotEmpty, editing = was != null && str(was['editId']).isNotEmpty, gift = was != null && truthy(was['gift']);
    // a gift list being typed: carried on
    if (!(gift && items && !editing)) {
      // a normal list being typed goes: asked first
      if (items && !editing && !gift) {
        final ok = await webSheet(context, kind: SheetKind.danger, title: 'بدء قائمة بونص جديدة؟', text: 'المسودة الحالية للوارد ستُمسح.', confirm: 'نعم', cancel: 'رجوع');
        if (ok != 'ok' || !mounted) return;
      }
      await s.purchases.writeDraft({'gift': true});
      if (!mounted) return;
    }
    widget.onEdit?.call();
  }

  /// lgBonusOpenInv.
  Future<void> _openInv(AppState s, String rid) async {
    final r = s.purchases.data?.list(rid);
    if (r == null) return;
    if (await puEditDraft(context, s, r)) widget.onEdit?.call();
  }

  /// lgBonusLine: the whole sale value of the free items of a line; for an
  /// imported list of bonus only, the line can go too.
  Future<void> _lineSheet(AppState s, BonusRow x) async {
    final r = s.purchases.data?.list(x.rid);
    final l = r == null ? null : puLines(r).elementAtOrNull(x.li);
    if (r == null || l == null) return;
    final bo = bonusOnlyImported(r), q = intOf(l['bonus']);
    final price = TextEditingController(text: puNum(l['bonusSale']) != 0 ? jsStr(tidy(puNum(l['bonusSale']))) : '');
    final what = await webSheet(context,
        kind: SheetKind.question,
        icon: false,
        title: str(l['name']),
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${bo ? 'وارد بونص مستورد' : 'قائمة ${str(r['no'])}'} — ${fmtNum(q)} مجاني', style: css(13.6, FontWeight.w400, _sub, 24.48)),
          SizedBox(height: 23.39, child: Text('سعر البيع الإجمالي لهذا البونص (د.ع)', style: css(12.8, FontWeight.w800, _slate, 23.39))),
          const SizedBox(height: 4),
          _input(price, 'bn-line-price', number: true),
        ]),
        confirm: 'حفظ',
        cancel: 'إلغاء',
        deny: bo ? 'حذف هذا السطر' : null);
    final sale = num0(price.text);
    // the sheet still draws the field while it goes
    Future.delayed(const Duration(seconds: 1), price.dispose);
    if (!mounted || what == null) return;
    if (what == 'deny' && bo) {
      final ok = await webSheet(context, kind: SheetKind.danger, title: 'حذف هذا السطر؟', text: 'لا يتأثر المخزن ولا مستحقات المذاخر.', confirm: 'حذف', cancel: 'إلغاء');
      if (ok != 'ok' || !mounted) return;
      await _run(() => s.bonusLine(x.rid, x.li, pid: intOf(l['pid']), bonus: q));
      return;
    }
    if (what == 'ok') await _run(() => s.bonusLine(x.rid, x.li, pid: intOf(l['pid']), bonus: q, sale: sale));
  }

  /// lgBreqAdd([id]): the full page; a new gift's id fixed while it is open.
  Future<void> _form(AppState s, String? id) async {
    final ed = id == null ? null : s.purchases.data?.ledger.where((e) => jsStr(e['id']) == id && !truthy(e['del'])).firstOrNull;
    if (id != null && ed == null) return;
    final rid = id ?? s.newLgId();
    final d = s.purchases.data;
    final shut = {for (final r in d?.suppliers ?? const <Json>[]) if (truthy(r['closed'])) puKey(r['name'])};
    final sups = d == null ? const <String>[] : [for (final n in supplierNames(d)) if (!shut.contains(puKey(n))) n];
    final out = await Navigator.push<String>(
        context,
        PageRouteBuilder<String>(
            pageBuilder: (c, _, _) => _BreqPage(
                  e: ed,
                  today: _iso(s.today),
                  sups: sups,
                  actions: headerTools(c),
                  save: (fields, pid) => s.busy(() => s.breqSave(rid, fields, pid: pid, was: ed)),
                )));
    if (out == 'delete' && ed != null && mounted) await _delete(s, ed);
  }

  /// lgBreqDel.
  Future<void> _delete(AppState s, Json e) async {
    final rev = truthy(e['applied']) && intOf(e['pid']) > 0;
    final ok = await webSheet(context,
        kind: SheetKind.danger, title: 'حذف هذا البونص؟', text: '${str(e['name'])}${rev ? ' — ستُنقص كميته (${fmtNum(e['qty'])}) من المخزن.' : ''}', confirm: 'حذف', cancel: 'إلغاء');
    if (ok != 'ok' || !mounted) return;
    await _run(() => s.breqDelete(e));
  }

  /// lgBreqDelImported.
  Future<void> _delImported(AppState s) async {
    final ids = [for (final e in s.purchases.data?.ledger ?? const <Json>[]) if (e['kind'] == 'breq' && e['imp'] == true) jsStr(e['id'])];
    if (ids.isEmpty) {
      webToast(context, 'لا توجد طلبات مستوردة', kind: SheetKind.info, ms: 1800);
      return;
    }
    final ok = await webSheet(context,
        kind: SheetKind.danger,
        title: 'حذف ${ids.length} طلب بونص مستورد؟',
        text: 'هذه طلبات قديمة من الإكسل ولم يثبت استلامها. لن يُحذف أي بونص أُدخل يدوياً أو من الفواتير.',
        confirm: 'حذف',
        cancel: 'إلغاء');
    if (ok != 'ok' || !mounted || _busy) return;
    setState(() => _busy = true);
    final (n, why) = await s.busy(() => s.breqDeleteImported(ids));
    if (!mounted) return;
    setState(() => _busy = false);
    if (why != null) {
      await webAlert(context, 'تعذّر الحذف', text: why);
      return;
    }
    webToast(context, 'تم حذف $n طلب', kind: SheetKind.info, ms: 1800);
  }
}

class _Sticky extends SliverPersistentHeaderDelegate {
  _Sticky(this.child);
  final Widget child;
  static const _full = 164.0, _hidden = 66.19;

  @override
  double get maxExtent => _full;
  @override
  double get minExtent => _full - _hidden;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => ClipRect(
        child: OverflowBox(
          alignment: Alignment.bottomCenter,
          minHeight: _full,
          maxHeight: _full,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: child),
        ),
      );

  @override
  bool shouldRebuild(_Sticky old) => true;
}

/// .swal2-input: 46 px, its border and corner.
Widget _input(TextEditingController c, String key, {bool ltr = false, bool number = false, bool bidi = false, FocusNode? focus, String hint = '', bool enabled = true, ValueChanged<String>? onChanged}) => SizedBox(
      height: 46,
      child: TextField(
        key: Key(key),
        controller: c,
        focusNode: focus,
        scrollPadding: focus == null ? const EdgeInsets.all(20) : const EdgeInsets.only(bottom: 280),
        enabled: enabled,
        textDirection: ltr ? TextDirection.ltr : (bidi ? bidiDir(c.text) : null),
          // .swal2-input keeps its text at the right, a left-to-right one too
          textAlign: ltr ? TextAlign.right : TextAlign.start,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
        style: css(16, FontWeight.w400, _navy, 24),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint.isEmpty ? null : hint,
          hintStyle: css(16, FontWeight.w400, const Color(0xFF757575), 24),
          hintMaxLines: 1,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          filled: true,
          fillColor: Colors.white,
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
        ),
        onChanged: onChanged,
      ),
    );

// ---------------------------------------------------------------------------
// lgBreqAdd: the web's full-page swal (.dw-page)

class _BreqPage extends StatefulWidget {
  const _BreqPage({required this.e, required this.today, required this.sups, required this.actions, required this.save});
  final Json? e;
  final String today;
  final List<String> sups;
  final List<Widget> actions;

  /// Writes the fields with the stock item [pid] of the name; null when written, else why not.
  final Future<String?> Function(Json fields, int pid) save;

  @override
  State<_BreqPage> createState() => _BreqPageState();
}

class _BreqPageState extends State<_BreqPage> {
  Json? get _ed => widget.e;
  String v(String k) => _ed != null && _ed![k] != null ? jsStr(_ed![k]) : '';
  late final _name = TextEditingController(text: v('name'));
  late final _company = TextEditingController(text: v('company'));
  late final _qty = TextEditingController(text: v('qty'));
  late final _sale = TextEditingController(text: v('sale'));
  late final _sup = TextEditingController(text: v('supplier'));
  late final _listNo = TextEditingController(text: v('listNo'));
  late final _rep = TextEditingController(text: v('rep'));
  late String _expiry = _ed != null && truthy(_ed!['expiry']) ? v('expiry') : '';
  late String _date = _ed != null ? v('date') : widget.today;
  late bool _stock = _ed == null || _ed!['stockAdd'] == true;
  bool _stockOn = true, _had = false, _saving = false;
  String _note = '', _salePh = 'تُحسب تلقائياً: الكمية × سعر البيع';
  String? _why;
  final _nameFocus = FocusNode(), _supFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // didOpen: a new one, or one without an item, is looked up at once
      if (_ed == null || intOf(_ed!['pid']) == 0) {
        _pick();
      } else {
        setState(() {
          _note = truthy(_ed!['applied']) ? 'الكمية مضافة للمخزن. التعديل سيعدّلها بالمقابل.' : (truthy(_ed!['setupSkip']) ? 'مؤجَّل (وضع التأسيس).' : '');
          // the box keeps what it was, only greyed when the item is gone
          if (_prod(_name.text) == null) _stockOn = false;
          _salePh = 'تُحسب تلقائياً: الكمية × سعر البيع';
        });
      }
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _company, _qty, _sale, _sup, _listNo, _rep]) {
      c.dispose();
    }
    _nameFocus.dispose();
    _supFocus.dispose();
    super.dispose();
  }

  AppState get _s => AppScope.read(context);

  /// lgbProd: the stock item by its name, or by the name the sale screen shows.
  Json? _prod(String name) {
    final k = puKey(name);
    if (k.isEmpty) return null;
    final ps = _s.products;
    return ps.where((x) => puKey(x['name']) == k).firstOrNull ??
        ps.where((x) => puKey(_s.forms.dispName(x)) == k || puKey(_s.forms.dispName(x, part: true)) == k).firstOrNull;
  }

  String _phOf(Json? p) => p == null
      ? 'المادة غير موجودة بالمخزن'
      : (num0(p['price']) > 0 ? 'تُحسب تلقائياً: ${fmtNum(breqSaleAuto(_qty.text, num0(p['price'])))} (سعر البيع ${fmtNum(num0(p['price']))})' : 'سعر هذه المادة غير مسجَّل بالمخزن — اكتب القيمة');

  /// lgbPick.
  void _pick() {
    final p = _prod(_name.text);
    setState(() {
      if (p != null && _company.text.trim().isEmpty && truthy(p['brand'])) _company.text = str(p['brand']);
      _salePh = _phOf(p);
      _stockOn = p != null;
      if (p == null) {
        _stock = false;
      } else if (!_had && (_ed == null || _ed!['stockAdd'] == true)) {
        _stock = true;
      }
      _had = p != null;
      _note = p == null
          ? 'المادة غير موجودة بالمخزن — ستُسجَّل في السجل فقط. أضفها للمخزن أولاً إن أردت إدخال كميتها.'
          : (_s.engine.setupMode && p['counted'] != true ? 'هذه المادة لم تُجرد بعد (وضع التأسيس): تُسجَّل مؤجَّلة ولا تتغير كميتها الآن.' : 'الكمية الحالية: ${fmtNum(intOf(p['qty']))}');
    });
  }

  /// lgbScan: the item of the code, its expiry from a GS1 code.
  Future<void> _scan() async {
    FocusScope.of(context).unfocus();
    final raw = await scanCode(context);
    if (raw == null || !mounted) return;
    final gs1 = parseGS1(raw);
    final code = gs1 != null ? str(gs1['gtin']) : cleanBarcode(raw);
    final hit = _s.barcodes.find(code);
    if (hit == null) {
      setState(() => _note = 'باركود غير مسجّل بالمخزن ($code) — أضف المادة للمخزن أولاً أو اكتب اسمها.');
      return;
    }
    final p = _s.product(jsStr(hit['id'])) ?? hit;
    _name.text = str(p['name']);
    if (str(gs1?['exp']).isNotEmpty && _expiry.isEmpty) _expiry = str(gs1!['exp']);
    _pick();
  }

  Future<void> _ok() async {
    if (_saving) return;
    final p = _prod(_name.text);
    final (why, fields) = breqFields(
        name: _name.text,
        company: _company.text,
        qty: _qty.text,
        sale: _sale.text,
        expiry: _expiry,
        supplier: _sup.text,
        listNo: _listNo.text,
        date: _date,
        rep: _rep.text,
        stockAdd: _stock,
        price: p == null ? 0 : num0(p['price']));
    if (why != null) {
      setState(() => _why = why);
      return;
    }
    _saving = true;
    final failed = await widget.save(fields!, p == null ? 0 : intOf(p['id']));
    _saving = false;
    if (!mounted) return;
    if (failed != null) {
      await webAlert(context, failed);
      return;
    }
    Navigator.pop(context);
  }

  Widget _label(String t, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 23.39, child: Text(t, style: css(12.8, FontWeight.w800, _slate, 23.39))),
        const SizedBox(height: 4),
        field,
      ]);

  Widget _box(String key, String text, String icon, VoidCallback onTap) => Box(
        key: Key(key),
        height: 46,
        radius: 12,
        color: Colors.white,
        border: _line,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        onTap: onTap,
        // an input type=date/month in a right-to-left page: the value at the
        // right, its picker after it at the very end
        child: Row(children: [
          WebIc(icon, size: 16, color: Colors.black),
          const SizedBox(width: 6),
          Text(text, textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, _navy, 24)),
        ]),
      );

  Widget _auto(TextEditingController c, FocusNode f, String key, List<String> options, {bool ltr = false, VoidCallback? onPick}) => RawAutocomplete<String>(
        textEditingController: c,
        focusNode: f,
        optionsBuilder: (v) {
          final q = v.text.trim().toLowerCase();
          return q.isEmpty ? const Iterable<String>.empty() : options.where((n) => n.toLowerCase().contains(q) && n.toLowerCase() != q).take(8);
        },
        onSelected: (_) => onPick != null ? onPick() : setState(() {}),
        fieldViewBuilder: (ctx, controller, focus, submit) => _input(controller, key, ltr: ltr, bidi: !ltr, focus: focus, onChanged: (_) => onPick != null ? onPick() : setState(() {})),
        optionsViewBuilder: (ctx, select, opts) => Align(
          alignment: AlignmentDirectional.topStart,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(12),
            color: Colors.white,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220, maxWidth: 280),
              child: ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
                for (final o in opts)
                  InkWell(onTap: () => select(o), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: Text(o, textDirection: ltr ? TextDirection.ltr : null, style: css(15, FontWeight.w400, _navy)))),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final names = {for (final p in s.products) str(p['name'])}.toList()..sort();
    final d = DateTime.tryParse(_date);
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, Key key) =>
        Expanded(child: Box(key: key, height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    final fields = [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: _label('المادة', _auto(_name, _nameFocus, 'bn-f-name', names, ltr: true, onPick: _pick))),
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Box(
            key: const Key('bn-f-scan'),
            width: 90.55,
            height: 48,
            radius: 12,
            color: const Color(0xFFF4B73F),
            border: const Color(0xFFF4B73F),
            onTap: _scan,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const WebIc('lu_scan_barcode', size: 16.31, color: _navy),
              const SizedBox(width: 7),
              Text('باركود', style: css(13.6, FontWeight.w800, _navy, 20.4)),
            ]),
          ),
        ),
      ]),
      _label('الشركة', _input(_company, 'bn-f-company', ltr: true)),
      _label('الكمية', _input(_qty, 'bn-f-qty', number: true, onChanged: (_) => _pick())),
      _label('قيمة البونص بسعر البيع (د.ع) — اختياري', _input(_sale, 'bn-f-sale', number: true, hint: _salePh)),
      _label('تاريخ الانتهاء (اختياري)', _box('bn-f-exp', monthText(_expiry), 'lu_calendar_days', () async {
        final m = await regPickMonth(context, _expiry, noDate: true);
        if (m != null) setState(() => _expiry = m);
      })),
      GestureDetector(
        key: const Key('bn-f-stock'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _stockOn ? setState(() => _stock = !_stock) : null,
        child: SizedBox(
          height: 44,
          child: Row(children: [
            const SizedBox(width: 2),
            WebSwitch(on: _stock, enabled: _stockOn, onTap: () => setState(() => _stock = !_stock)),
            const SizedBox(width: 8),
            Text('إضافة الكمية إلى المخزن', style: css(13.44, FontWeight.w800, _slate, 23.52)),
          ]),
        ),
      ),
      // <small> under it: 4 px above it even when empty
      Padding(padding: const EdgeInsets.only(top: 4), child: _note.isEmpty ? const SizedBox.shrink() : Text(_note, key: const Key('bn-f-note'), style: css(12.48, FontWeight.w600, const Color(0xFF64748B), 19.97))),
      _label('المذخر', _auto(_sup, _supFocus, 'bn-f-sup', widget.sups)),
      _label('رقم القائمة', _input(_listNo, 'bn-f-list', ltr: true)),
      _label('التاريخ', _box('bn-f-date', d == null ? 'mm/dd/yyyy' : '${lgPad(d.month)}/${lgPad(d.day)}/${d.year}', 'lu_calendar_days', () async {
        final v = await regPickDate(context, initial: d ?? DateTime.now(), first: DateTime(2000), last: DateTime(2100));
        if (v != null) setState(() => _date = _iso(v));
      })),
      _label('المندوب', _input(_rep, 'bn-f-rep', bidi: true, onChanged: (_) => setState(() {}))),
    ];
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: _ed != null ? 'تعديل البونص' : 'إضافة بونص مستلم (هدية مندوب / عرض)', titleTop: 57.5, actions: widget.actions, onClose: () => Navigator.pop(context)),
        if (_why != null)
          Container(
            key: const Key('bn-f-why'),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            height: 44,
            color: const Color(0xFFF0F0F0),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const SizedBox(width: 10),
              Container(width: 24, height: 24, decoration: const BoxDecoration(color: Color(0xFFF27474), shape: BoxShape.circle), child: Center(child: Text('!', style: css(16, FontWeight.w700, Colors.white, 20)))),
              const SizedBox(width: 10),
              Text(_why!, style: css(16, FontWeight.w300, const Color(0xFF666666), 24)),
            ]),
          ),
        Expanded(
          child: SingleChildScrollView(
            key: const Key('bn-f-body'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: fields),
          ),
        ),
        Container(
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
          padding: EdgeInsets.fromLTRB(14, 11, 14, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            action('حفظ', wPop, Colors.white, _ok, const Key('bn-f-save')),
            if (_ed != null) ...[
              const SizedBox(width: 8),
              action('حذف', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context, 'delete'), const Key('bn-f-delete')),
            ],
            const SizedBox(width: 8),
            action('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context), const Key('bn-f-cancel')),
          ]),
        ),
      ]),
    );
  }
}
