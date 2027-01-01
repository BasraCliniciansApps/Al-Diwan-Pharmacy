// «التسديد والحسابات» of the incoming «السجلات» tab: a copy of the web's
// #puPane-pay (ledger2.js lgPaySegSet, lgPayRender, lgRenderBalances,
// lgPayOpen, lgPayForm, lgPayToggle, lgPayDel; ledger4.js lgOptWrap).
import '../web/date_pick.dart';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/ledger.dart';
import '../../core/ledger_pay.dart';
import '../../core/print/reports.dart';
import '../../core/purchases.dart';
import '../app_state.dart';
import '../list_edits.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../web/tools.dart' show headerTools;
import 'print.dart' show reportFor;
import 'purchase_log.dart' show dmy;
import 'purchase_month.dart';
import 'purchase_return_new.dart' show bidiDir;

const _mute = Color(0xFF5B6B82), _navy = Color(0xFF0F1C38), _ink = Color(0xFF111111), _field = Color(0xFF718096);
const _red = Color(0xFFB91C1C), _line = Color(0xFFCBD5E1), _slate = Color(0xFF475569), _sub = Color(0xFF5B6578);
const _monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

class PurchasePay extends StatefulWidget {
  const PurchasePay({super.key});

  @override
  State<PurchasePay> createState() => _PurchasePayState();
}

class _PurchasePayState extends State<PurchasePay> {
  bool _open = false, _busy = false;
  String _seg = 'recv', _type = 'month', _month = '', _sup = '';
  final _year = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future(() async {
      final s = AppScope.read(context);
      final seg = await s.db.getDevice('lg_pay_seg') ?? '';
      Json o = {};
      try {
        o = (jsonDecode(await s.db.getDevice('lg_opts') ?? '{}') as Map).cast<String, dynamic>();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        // lgInitPay: this month and this year to start with
        _month = '${s.today.year}-${lgPad(s.today.month)}';
        _year.text = '${s.today.year}';
        if (seg == 'sup' || seg == 'bal') _seg = seg;
        if (payTypes.any((t) => t.$1 == o['lgpType'])) _type = o['lgpType'];
        if (o['lgpMonth'] is String && RegExp(r'^\d{4}-\d{2}$').hasMatch(o['lgpMonth'])) _month = o['lgpMonth'];
        if (o['lgpYear'] is String && RegExp(r'^\d+$').hasMatch(o['lgpYear'])) _year.text = o['lgpYear'];
        if (o['lgpSup'] is String) _sup = o['lgpSup'];
        _yearWas = _opts();
      });
    });
  }

  @override
  void dispose() {
    _year.dispose();
    super.dispose();
  }

  Json _opts() => {'lgpType': _type, 'lgpMonth': _month, 'lgpYear': _year.text, 'lgpSup': _sup};

  /// lgOptSave: only the choice that changed is kept on this phone, so a month
  /// never chosen stays «this month».
  void _set(VoidCallback f, [Json? before]) {
    final was = before ?? _opts();
    setState(f);
    final now = _opts();
    lgOptPut(AppScope.read(context).db, {for (final e in now.entries) if (was[e.key] != e.value) e.key: e.value});
  }

  Json _yearWas = const {};

  /// lgPaySegSet.
  void _setSeg(String seg) {
    setState(() => _seg = seg);
    AppScope.read(context).db.setDevice('lg_pay_seg', seg);
  }

  /// lgOptSummary: the period, then the month or the year, then the supplier (payments only).
  String _summary(PurData d) => [
        payTypes.firstWhere((t) => t.$1 == _type).$2,
        if (_type == 'month' && _month.isNotEmpty) _month,
        if (_type == 'year' && _year.text.isNotEmpty) _year.text,
        if (_seg == 'sup' && _supIn(d).isNotEmpty) _supIn(d),
      ].join(' • ');

  // an input type=number holds digits or nothing
  PayRange _range(AppState s) => payRange(_type, month: _month, year: RegExp(r'^\d+$').hasMatch(_year.text.trim()) ? _year.text.trim() : '', now: s.today);

  /// lgOptRestore keeps a supplier only while the list has it.
  String _supIn(PurData d) => _sup.isNotEmpty && supplierNames(d).contains(_sup) ? _sup : '';

  // ---- the page ----

  /// #lgpSeg.
  Widget _segs() => Row(children: [
        for (final (i, (id, label)) in paySegs.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Box(
              key: Key('py-seg-$id'),
              height: 44,
              radius: 12,
              color: _seg == id ? _navy : Colors.white,
              border: _seg == id ? _navy : _field,
              onTap: () => _setSeg(id),
              child: Text(label, style: css(14, FontWeight.w800, _seg == id ? Colors.white : _navy, 19.6)),
            ),
          ),
        ],
      ]);

  Widget _filters(PurData d) {
    Widget pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);
    final monthText = _month.length == 7 ? '${_monthNames[(int.tryParse(_month.substring(5)) ?? 1) - 1]} ${_month.substring(0, 4)}' : '--------- ----';
    final type = regField('الفترة', regSelect(payTypes.firstWhere((t) => t.$1 == _type).$2, key: const Key('py-type'), onTap: () async {
      final v = await regChoose(context, payTypes, _type, 'py-type');
      if (v != null) _set(() => _type = v);
    }));
    final second = switch (_type) {
      'month' => regField('الشهر', regSelect(monthText, key: const Key('py-month'), icon: 'lu_calendar_days', onTap: () async {
          final v = await regPickMonth(context, _month);
          if (v != null) _set(() => _month = v);
        })),
      'year' => regField(
          'السنة',
          SizedBox(
            height: 48,
            child: TextField(
              key: const Key('py-year'),
              controller: _year,
              keyboardType: TextInputType.number,
              style: css(16, FontWeight.w400, _navy, 24),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                filled: true,
                fillColor: Colors.white,
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _field)),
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
    final sup = regField('المذخر', regSelect(cur.isEmpty ? 'كل المذاخر' : cur, key: const Key('py-sup'), onTap: () async {
      final v = await regChoose(context, [('', 'كل المذاخر'), for (final n in names) (n, n)], cur, 'py-sup');
      if (v != null) _set(() => _sup = v);
    }));
    // the grid fills its cells in order: the period, the month or year, then the supplier
    final cells = [type, if (second != null) second, if (_seg == 'sup') sup];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < cells.length; i += 2) ...[
        if (i > 0) const SizedBox(height: 8),
        pair(cells[i], i + 1 < cells.length ? cells[i + 1] : const SizedBox()),
      ],
    ]);
  }

  /// «＋ تسجيل …» (not with the balances), then «⬇️ Excel» and «🖨️ طباعة».
  void _print(AppState s, PurData d) {
    final today = _iso(s.today);
    if (_seg == 'bal') {
      reportFor(context, balancesDoc(s.invMeta, payBalances(d), today: today), title: 'أرصدة المذاخر (تقديرية)', name: 'supplier-balances-$today');
      return;
    }
    final rg = _range(s), sup = _supIn(d);
    final arr = payFiltered(d, _seg, rg, sup: sup);
    final months = rg.year || _type == 'all';
    if (_seg == 'recv') {
      reportFor(context, receiptsDoc(s.invMeta, arr, label: rg.label, months: months), title: 'وصولات التسديد المقبوضة', name: 'receipts-$today');
    } else {
      reportFor(context, paymentsDoc(s.invMeta, arr, label: rg.label, sup: sup, months: months), title: 'التسديد للمذاخر والخصومات', name: 'supplier-payments-$today');
    }
  }

  Widget _actions(AppState s, PurData d) => regActions(context,
      onPrint: () => _print(s, d),
      lead: _seg == 'bal'
          ? null
          : Box(
              key: const Key('py-add'),
              height: 44,
              radius: 12,
              color: _navy,
              border: _navy,
              onTap: () => _form(s, _seg == 'recv' ? 'recv' : 'pay', null),
              // «＋» (a full-width plus): the plain «+» in its 12.5 px
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                SizedBox(width: 12.5, child: Center(child: Text('+', style: css(12.48, FontWeight.w800, Colors.white, 18.7)))),
                Text(_seg == 'recv' ? ' تسجيل وصل مقبوض' : ' تسجيل تسديد لمذخر', style: css(12.48, FontWeight.w800, Colors.white, 18.7)),
              ]),
            ));

  Widget _sumBox({required String title, required String big, Widget? side, List<Widget> below = const []}) => Container(
        key: const Key('py-sum'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: css(16, FontWeight.w400, Colors.white, 24)),
          const SizedBox(height: 4),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('$big د.ع', style: css(22.4, FontWeight.w700, const Color(0xFFF4B73F), 33.6)),
            const Spacer(),
            if (side != null) Padding(padding: const EdgeInsets.only(bottom: 7), child: side),
          ]),
          ...below,
        ]),
      );

  TextStyle get _small => css(13.33, FontWeight.w400, Colors.white.withValues(alpha: .8), 20);

  /// .lg-sum-rows: a line under the amount, then label and figure rows.
  Widget _sumRows(List<(String, String, bool)> rows) => Container(
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.only(top: 8),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF1B2C52)))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, (label, v, gold)) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: 6),
            SizedBox(
              height: 24,
              child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Text(label, style: css(14, FontWeight.w400, Colors.white, 21)),
                const Spacer(),
                Text(v, style: css(16, FontWeight.w700, gold ? const Color(0xFFF4B73F) : Colors.white, 24)),
              ]),
            ),
          ],
        ]),
      );

  /// An <em class="tg">: plain, 'warn', or «✓».
  Widget _chip(String text, {String tone = ''}) {
    if (tone == 'ck') {
      return const Padding(padding: EdgeInsets.symmetric(horizontal: 9), child: SizedBox(height: 22.5, child: Center(widthFactor: 1, child: WebIc('lu_check', size: 14.4, color: _ink))));
    }
    if (tone == 'warn') {
      return Container(
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: const Color(0xFFFFEDD5), borderRadius: BorderRadius.circular(10)),
        child: Center(widthFactor: 1, child: Text(text, maxLines: 1, style: css(12, FontWeight.w800, const Color(0xFFC2410C), 18))),
      );
    }
    return Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: SizedBox(height: 22, child: Center(widthFactor: 1, child: Text(text, style: css(12, FontWeight.w800, _ink, 18)))));
  }

  /// One .bill-card: the title and its tags, the line under, the amount.
  Widget _card(String key, {required String title, required List<Widget> chips, required String line, required Object? amount, Color amountInk = _navy, VoidCallback? onTap}) => Container(
        key: Key(key),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(const Color(0x140F1C38), 0, 1, 3)]),
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(title, style: css(14.72, FontWeight.w700, _ink, 22.1)),
                  ...chips,
                ]),
                const SizedBox(height: 6),
                Text(line, style: css(12, FontWeight.w400, _mute, 18)),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(fmtNum(amount), style: css(16.32, FontWeight.w900, amountInk, 24.5)),
            Text('د.ع', style: css(12, FontWeight.w700, _mute, 18)),
          ]),
        ]),
      );

  List<Widget> _body(AppState s, PurData d) {
    if (_seg == 'bal') {
      final arr = payBalances(d);
      final total = arr.fold(0.0, (t, x) => t + x.bal);
      return [
        _sumBox(title: 'المتبقي على المذاخر (تقديري)', big: fmtNum(total), below: [
          const SizedBox(height: 4),
          Text('يعتمد على التسديدات التي سجّلتها. سجّل التسديدات من كشوف المذاخر لتصبح الأرصدة أدق.', style: _small),
        ]),
        if (arr.isEmpty)
          _none('لا توجد بيانات بعد.')
        else
          for (final x in arr)
            _card('py-bal-${x.name}',
                title: x.name,
                chips: [if (x.disc > 0) _chip('خصم ${fmtNum(x.disc)}', tone: 'warn')],
                line: 'مشتريات ${fmtNum(x.buy)} − مردود ${fmtNum(x.ret)} − مسدَّد ${fmtNum(x.paid)}',
                amount: x.bal,
                amountInk: x.bal > 0 ? const Color(0xFFB45309) : _navy),
      ];
    }
    final rg = _range(s);
    final arr = payFiltered(d, _seg, rg, sup: _supIn(d));
    if (_seg == 'recv') {
      final tot = arr.fold(0.0, (t, e) => t + puNum(e['amount']));
      return [
        _sumBox(title: 'المقبوض — ${rg.label}', big: fmtNum(tot), side: Text('${arr.length} وصل', style: _small)),
        if (arr.isEmpty)
          _none('لا توجد وصولات في هذه الفترة.')
        else
          for (final e in arr)
            _card('py-card-${jsStr(e['id'])}',
                title: 'وصل ${str(e['no']).isNotEmpty ? str(e['no']) : '—'}',
                chips: [if (truthy(e['stmt'])) _chip('', tone: 'ck')],
                line: [dmy(e['date']), if (str(e['note']).isNotEmpty) str(e['note'])].join(' • '),
                amount: e['amount'],
                onTap: () => _openOne(s, jsStr(e['id']))),
      ];
    }
    final g = arr.fold(0.0, (t, e) => t + puNum(e['gross'])), disc = arr.fold(0.0, (t, e) => t + puNum(e['disc']));
    return [
      _sumBox(title: 'مسدَّد للمذاخر — ${rg.label}', big: fmtNum(g), below: [
        _sumRows([('الخصم (ربحك)', fmtNum(disc), true), ('الصافي المدفوع', fmtNum(g - disc), false), ('عدد التسديدات', '${arr.length}', false)]),
      ]),
      if (arr.isEmpty)
        _none('لا توجد تسديدات في هذه الفترة.')
      else
        for (final e in arr)
          _card('py-card-${jsStr(e['id'])}',
              title: str(e['supplier']),
              chips: [
                _chip(lgBy[e['by']] ?? ''),
                if (puNum(e['disc']) > 0) _chip('خصم ${fmtNum(e['disc'])}', tone: 'warn'),
                if (truthy(e['stmt'])) _chip('', tone: 'ck'),
              ],
              line: [dmy(e['date']), if (str(e['no']).isNotEmpty) 'وصل/قيد ${str(e['no'])}', if (str(e['note']).isNotEmpty) str(e['note'])].join(' • '),
              amount: e['gross'],
              onTap: () => _openOne(s, jsStr(e['id']))),
    ];
  }

  Widget _none(String t) => Padding(padding: const EdgeInsets.all(30), child: Text(t, textAlign: TextAlign.center, style: css(16, FontWeight.w700, _mute, 24)));

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data;
    if (d == null) return const SizedBox.shrink();
    // the web's page is never shorter than the screen and 6 px (#purchView min-height)
    return LayoutBuilder(
      builder: (c, box) => SingleChildScrollView(
        key: const Key('py-list'),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight + 27),
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, 14, 10, 63.8 + MediaQuery.paddingOf(context).bottom),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              regHead('التسديد والحسابات', 'المقبوض والمسدَّد والخصم والأرصدة'),
              const SizedBox(height: 10),
              _segs(),
              if (_seg != 'bal') ...[
                const SizedBox(height: 14),
                RegOpts(open: _open, summary: _summary(d), onToggle: () => setState(() => _open = !_open), child: _filters(d)),
              ],
              const SizedBox(height: 10),
              _actions(s, d),
              const SizedBox(height: 10),
              ..._body(s, d),
            ]),
          ),
        ),
      ),
    );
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

  Json? _live(AppState s, String id) => s.purchases.data?.ledger.where((x) => jsStr(x['id']) == id && !truthy(x['del'])).firstOrNull;

  /// lgPayOpen.
  Future<void> _openOne(AppState s, String id) async {
    final what = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (c, _, _) => _PaySheet(id: id),
    );
    if (what == null || !mounted) return;
    final e = _live(s, id);
    if (e == null) return;
    switch (what) {
      case 'edit':
        await _form(s, str(e['kind']), e);
      case 'stmt':
        await _run(() => s.ledgerChange([ledgerPath(id)], planEventStmt(id, !truthy(e['stmt']), s.ledgerNow)));
      case 'delete':
        final ok = await webSheet(context, kind: SheetKind.danger, title: 'حذف هذا السجل؟', confirm: 'حذف', cancel: 'إلغاء');
        if (ok == 'ok' && mounted) await _run(() => s.payDelete(id));
    }
  }

  /// lgPayForm(kind, ev): a full page, kept open until the record is written
  /// (what was typed is not lost); the record id is fixed when it opens.
  Future<void> _form(AppState s, String kind, Json? ev) async {
    final id = ev != null ? jsStr(ev['id']) : s.newLgId();
    final d = s.purchases.data;
    final shut = {for (final r in d?.suppliers ?? const <Json>[]) if (truthy(r['closed'])) puKey(r['name'])};
    final names = d == null ? const <String>[] : [for (final n in supplierNames(d)) if (!shut.contains(puKey(n))) n];
    await Navigator.push<void>(
        context,
        PageRouteBuilder<void>(
            pageBuilder: (c, _, _) => _PayFormPage(
                  kind: kind,
                  e: ev,
                  today: _iso(s.today),
                  names: names,
                  actions: headerTools(c),
                  save: (fields) => s.busy(() => ev == null ? s.payNew(kind, id, fields) : s.payEdit(id, fields)),
                )));
  }
}

String _iso(DateTime d) => '${d.year}-${lgPad(d.month)}-${lgPad(d.day)}';

// ---------------------------------------------------------------------------
// lgPayOpen: the record in a popup, its buttons

class _PaySheet extends StatelessWidget {
  const _PaySheet({required this.id});
  final String id;

  Widget _button(BuildContext c, String label, String icon, String what, {Color bg = Colors.white, Color fg = _navy, Color border = _line}) => Box(
        key: Key('py-do-$what'),
        height: 48,
        color: bg,
        radius: 12,
        border: border,
        onTap: () => Navigator.pop(c, what),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          WebIc(icon, size: 16.3, color: fg),
          const SizedBox(width: 6),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13.6, FontWeight.w800, fg, 20.4))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final e = s.purchases.data?.ledger.where((x) => jsStr(x['id']) == id && !truthy(x['del'])).firstOrNull;
    if (e == null) return const SizedBox.shrink();
    final recv = e['kind'] == 'recv';
    final title = recv ? 'وصل ${str(e['no']).isNotEmpty ? str(e['no']) : '—'} — ${fmtNum(e['amount'])}' : '${str(e['supplier'])} — ${fmtNum(e['gross'])}';
    final meta = recv ? dmy(e['date']) : '${dmy(e['date'])} • ${lgBy[e['by']] ?? ''}${str(e['no']).isNotEmpty ? ' • وصل/قيد ${str(e['no'])}' : ''}';
    final buttons = [
      _button(context, 'تعديل', 'lu_pencil', 'edit'),
      if (!recv) _button(context, truthy(e['stmt']) ? 'إلغاء علامة الكشف' : 'استلمت الكشف', truthy(e['stmt']) ? 'lu_square_check' : 'lu_check', 'stmt'),
      _button(context, 'حذف', 'lu_trash', 'delete', bg: const Color(0xFFFFF5F5), fg: _red, border: const Color(0xFFFECACA)),
    ];
    final tot = css(13.6, FontWeight.w700, _sub, 23.8);
    InlineSpan fig(String label, Object? v) => TextSpan(children: [TextSpan(text: '$label: '), TextSpan(text: fmtNum(v), style: const TextStyle(fontWeight: FontWeight.w900))]);
    final pct = e['pct'];
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Material(
            key: const Key('py-sheet'),
            color: Colors.white,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                decoration: const BoxDecoration(color: wNavy, border: Border(bottom: BorderSide(color: wNavy, width: 3))),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xD9F4B73F), width: 1.5))),
                  child: CustomPaint(
                    painter: const WebOrnament(),
                    child: Stack(clipBehavior: Clip.none, children: [
                      Padding(padding: const EdgeInsets.fromLTRB(70, 10, 12, 19.8), child: Text(title, style: cssRuqaa(19.2, Colors.white, 28.4))),
                      PositionedDirectional(
                        end: 10,
                        top: 14,
                        child: Box(key: const Key('py-sheet-close'), width: 48, height: 48, onTap: () => Navigator.pop(context), child: Text('×', style: css(40, FontWeight.w400, const Color(0xFFCCCCCC), 46))),
                      ),
                    ]),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 18, 10, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(meta, style: css(13.6, FontWeight.w400, _sub, 23.8)),
                  // .pu-d-tot (margin 8), .pu-d-pays (margin 6) and .pu-d-btns (margin-top 10): the margins between fold
                  if (!recv)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(spacing: 16, runSpacing: 6, children: [
                        Text.rich(fig('المسدَّد', e['gross']), style: tot),
                        Text.rich(fig('الخصم${pct != '' && pct != null ? ' (${jsStr(pct)}%)' : ''}', e['disc']), style: tot),
                        Text.rich(fig('الصافي المدفوع', puNum(e['gross']) - puNum(e['disc'])), style: tot),
                      ]),
                    ),
                  if (str(e['note']).isNotEmpty) Padding(padding: EdgeInsets.only(top: recv ? 6 : 8), child: Text(str(e['note']), style: css(12.8, FontWeight.w400, _slate, 22.4))),
                  const SizedBox(height: 10),
                  for (var i = 0; i < buttons.length; i += 2) ...[
                    if (i > 0) const SizedBox(height: 6),
                    Row(children: [
                      Expanded(child: buttons[i]),
                      const SizedBox(width: 6),
                      Expanded(child: i + 1 < buttons.length ? buttons[i + 1] : const SizedBox.shrink()),
                    ]),
                  ],
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// lgPayForm: the web's full-page swal (.dw-page)

class _PayFormPage extends StatefulWidget {
  const _PayFormPage({required this.kind, required this.e, required this.today, required this.names, required this.actions, required this.save});
  final String kind, today;
  final Json? e;
  final List<String> names;
  final List<Widget> actions;

  /// Writes the fields; null when written, else why not.
  final Future<String?> Function(Json fields) save;
  @override
  State<_PayFormPage> createState() => _PayFormPageState();
}

class _PayFormPageState extends State<_PayFormPage> {
  Json get _e => widget.e ?? const {};
  bool get _recv => widget.kind == 'recv';
  late String _date = str(_e['date']).isNotEmpty ? str(_e['date']) : widget.today;
  late String _by = _e['by'] == 'me' ? 'me' : 'accounts';
  late bool _stmt = truthy(_e['stmt']);
  // a discount typed by hand overrides the percent (it is, for a record that has one)
  late bool _manual = puNum(_e['disc']) > 0;
  late final _sup = TextEditingController(text: str(_e['supplier']));
  late final _no = TextEditingController(text: str(_e['no']));
  late final _amount = TextEditingController(text: puNum(_e['amount']) > 0 ? jsStr(_e['amount']) : '');
  late final _note = TextEditingController(text: str(_e['note']));
  late final _net = TextEditingController(text: puNum(_e['gross']) > 0 ? jsStr(tidy(puNum(_e['gross']) - puNum(_e['disc']))) : '');
  late final _pct = TextEditingController(text: _e['pct'] != null && _e['pct'] != '' ? jsStr(_e['pct']) : '');
  late final _disc = TextEditingController(text: puNum(_e['disc']) > 0 ? jsStr(_e['disc']) : '');
  String? _why;

  final _supFocus = FocusNode();

  @override
  void dispose() {
    for (final c in [_sup, _no, _amount, _note, _net, _pct, _disc]) {
      c.dispose();
    }
    _supFocus.dispose();
    super.dispose();
  }

  /// lgPayCalc.
  void _calc() {
    if (!_manual) _disc.text = payDiscOf(_net.text, _pct.text);
    setState(() {});
  }

  Widget _label(String t, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 23.4, child: Text(t, style: css(12.8, FontWeight.w800, _slate, 23.4))),
        const SizedBox(height: 4),
        field,
      ]);

  Widget _input(TextEditingController c, String key, {bool ltr = false, bool number = false, bool bidi = false, FocusNode? focus, ValueChanged<String>? onChanged}) => SizedBox(
        height: 46,
        child: TextField(
          key: Key(key),
          controller: c,
          focusNode: focus,
          textDirection: ltr ? TextDirection.ltr : (bidi ? bidiDir(c.text) : null),
          // .swal2-input keeps its text at the right, a left-to-right one too
          textAlign: ltr ? TextAlign.right : TextAlign.start,
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
          style: css(16, FontWeight.w400, _navy, 24),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            filled: true,
            fillColor: Colors.white,
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
          ),
          onChanged: onChanged ?? (bidi ? (_) => setState(() {}) : null),
        ),
      );

  Widget _dateBox() {
    final d = DateTime.tryParse(_date);
    return Box(
      key: const Key('py-f-date'),
      height: 46,
      radius: 12,
      color: Colors.white,
      border: _line,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      onTap: () async {
        final v = await regPickDate(context, initial: d ?? DateTime.now(), first: DateTime(2000), last: DateTime(2100));
        if (v != null) setState(() => _date = _iso(v));
      },
      // an input type=date in a right-to-left page: the value at the right,
      // its picker after it at the very end
      child: Row(children: [
        const WebIc('lu_calendar_days', size: 16, color: Colors.black),
        const SizedBox(width: 6),
        Text(d == null ? 'mm/dd/yyyy' : '${lgPad(d.month)}/${lgPad(d.day)}/${d.year}', textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, _navy, 24)),
      ]),
    );
  }

  bool _saving = false;

  Future<void> _ok() async {
    if (_saving) return;
    final (why, fields) = _recv
        ? recvFields(date: _date, no: _no.text, amount: _amount.text, note: _note.text)
        : payFields(supplier: _sup.text, date: _date, net: _net.text, pct: _pct.text, disc: _disc.text, manual: _manual, by: _by, no: _no.text, note: _note.text, stmt: _stmt);
    if (why != null) {
      setState(() => _why = why);
      return;
    }
    _saving = true;
    final failed = await widget.save(fields!);
    _saving = false;
    if (!mounted) return;
    if (failed != null) {
      await webAlert(context, failed);
      return;
    }
    Navigator.pop(context);
  }

  /// <input list="puSupList">: the open suppliers' names as one types.
  Widget _supplier() => RawAutocomplete<String>(
        textEditingController: _sup,
        focusNode: _supFocus,
        optionsBuilder: (v) {
          final q = v.text.trim().toLowerCase();
          return q.isEmpty ? const Iterable<String>.empty() : widget.names.where((n) => n.toLowerCase().contains(q) && n.toLowerCase() != q).take(8);
        },
        onSelected: (_) => setState(() {}),
        fieldViewBuilder: (c, controller, focus, submit) => _input(controller, 'py-f-sup', bidi: true, focus: focus),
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
                  InkWell(key: Key('py-f-sup-$o'), onTap: () => select(o), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: Text(o, style: css(15, FontWeight.w400, _ink)))),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final gross = (double.tryParse(_net.text.trim()) ?? 0) + (double.tryParse(_disc.text.trim()) ?? 0);
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, Key key) =>
        Expanded(child: Box(key: key, height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    final title = '${widget.e != null ? 'تعديل ' : 'تسجيل '}${_recv ? 'وصل مقبوض من الحسابات' : 'تسديد لمذخر'}';
    final fields = _recv
        ? [
            _label('التاريخ', _dateBox()),
            _label('رقم الوصل', _input(_no, 'py-f-no', ltr: true)),
            _label('مبلغ الوصل (د.ع)', _input(_amount, 'py-f-amount', number: true)),
            _label('ملاحظات', _input(_note, 'py-f-note')),
          ]
        : [
            _label('المذخر', _supplier()),
            _label('التاريخ', _dateBox()),
            _label('المبلغ المسدَّد (الصافي بعد الخصم)', _input(_net, 'py-f-net', number: true, onChanged: (_) => _calc())),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                  child: _label('نسبة الخصم %', _input(_pct, 'py-f-pct', number: true, onChanged: (_) {
                _manual = false;
                _calc();
              }))),
              const SizedBox(width: 8),
              Expanded(
                  child: _label('مبلغ الخصم', _input(_disc, 'py-f-disc', number: true, onChanged: (_) {
                _manual = true;
                setState(() {});
              }))),
            ]),
            Padding(padding: const EdgeInsets.only(top: 4), child: SizedBox(height: 20.4, child: Text('اكتب مبلغ الخصم يدوياً لتجاوز النسبة.', style: css(12, FontWeight.w600, const Color(0xFF64748B), 20.4)))),
            Padding(padding: const EdgeInsets.only(top: 8), child: SizedBox(height: 24.5, child: Text('المبلغ قبل الخصم: ${fmtNum(gross)} د.ع', style: css(14, FontWeight.w800, _sub, 24.5)))),
            _label(
                'من سدّد',
                swSelectBox(lgBy[_by]!, key: const Key('py-f-by'), onTap: () async {
                  final v = await regChoose(context, const [('accounts', 'الحسابات'), ('me', 'أنا')], _by, 'py-f-by');
                  if (v != null) setState(() => _by = v);
                })),
            _label('رقم الوصل / القيد (اختياري)', _input(_no, 'py-f-no', ltr: true)),
            _label('ملاحظات', _input(_note, 'py-f-note')),
            GestureDetector(
              key: const Key('py-f-stmt'),
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _stmt = !_stmt),
              child: SizedBox(
                height: 44,
                child: Row(children: [
                  const SizedBox(width: 2),
                  WebSwitch(on: _stmt, onTap: () => setState(() => _stmt = !_stmt)),
                  const SizedBox(width: 8),
                  const WebIc('lu_check', size: 16.1, color: _slate),
                  const SizedBox(width: 4),
                  Text('استلمتُ كشف المذخر', style: css(13.44, FontWeight.w800, _slate, 23.5)),
                ]),
              ),
            ),
          ];
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: title, titleTop: 57.5, actions: widget.actions, onClose: () => Navigator.pop(context)),
        if (_why != null)
          Container(
            key: const Key('py-f-why'),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            height: 44,
            color: const Color(0xFFF0F0F0),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              // the icon keeps 10 px each side (margin 0 .625em)
              const SizedBox(width: 10),
              Container(width: 24, height: 24, decoration: const BoxDecoration(color: Color(0xFFF27474), shape: BoxShape.circle), child: Center(child: Text('!', style: css(16, FontWeight.w700, Colors.white, 20)))),
              const SizedBox(width: 10),
              Text(_why!, style: css(16, FontWeight.w300, const Color(0xFF666666), 24)),
            ]),
          ),
        Expanded(
          child: SingleChildScrollView(
            key: const Key('py-f-body'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: fields),
          ),
        ),
        Container(
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
          padding: EdgeInsets.fromLTRB(14, 11, 14, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            action('حفظ', wPop, Colors.white, _ok, const Key('py-f-save')),
            const SizedBox(width: 8),
            action('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context), const Key('py-f-cancel')),
          ]),
        ),
      ]),
    );
  }
}

/// A select in a swal form: 46 px, the chevron at its end.
Widget swSelectBox(String value, {Key? key, VoidCallback? onTap}) => Box(
      key: key,
      height: 46,
      radius: 12,
      color: Colors.white,
      border: _line,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(children: [
        Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: css(16, FontWeight.w400, _navy, 24))),
        const WebIc('lu_chevron_down', size: 16, color: Colors.black),
      ]),
    );
