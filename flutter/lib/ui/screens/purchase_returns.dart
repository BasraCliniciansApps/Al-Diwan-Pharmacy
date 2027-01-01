// «المردود للمذاخر» and «المردود غير المقطوع» of the incoming «السجلات» tab:
// a copy of the web's #puPane-ret and #puPane-unrec (ledger.js lgRenderRet(kind),
// lgRetFiltered, lgRetChips, lgRetOpen, lgSetCn,
// lgSetDeduct, lgEditRet, lgDelRet, lgToggleStmt; ledger4.js lgOptWrap).
import '../web/date_pick.dart';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/ledger.dart';
import '../../core/print/reports.dart';
import '../../core/purchases.dart';
import '../app_state.dart';
import '../list_edits.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/table.dart';
import '../web/tools.dart' show headerTools;
import 'print.dart' show reportFor;
import 'purchase_log.dart' show dmy;
import 'purchase_month.dart';
import 'purchase_return_new.dart';

const _mute = Color(0xFF5B6B82), _navy = Color(0xFF0F1C38), _field = Color(0xFF718096), _ink = Color(0xFF111111);
const _red = Color(0xFFB91C1C), _line = Color(0xFFCBD5E1), _slate = Color(0xFF475569);
const _monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

class PurchaseReturns extends StatefulWidget {
  const PurchaseReturns({super.key, this.kind = 'ret'});

  /// 'ret': every return; 'unrec': those not taken off a statement.
  final String kind;

  @override
  State<PurchaseReturns> createState() => _PurchaseReturnsState();
}

class _PurchaseReturnsState extends State<PurchaseReturns> {
  bool _open = false, _busy = false;
  String _sup = '', _st = '', _month = '';
  bool get _unrec => widget.kind == 'unrec';
  String get _p => 'lg${widget.kind}';
  int _days = 30;
  final _q = TextEditingController();
  final _daysText = TextEditingController(text: '30');
  final _year = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future(() async {
      final db = AppScope.read(context).db;
      final n = int.tryParse(await db.getDevice('ret_days') ?? '') ?? 0;
      Json o = {};
      try {
        o = (jsonDecode(await db.getDevice('lg_opts') ?? '{}') as Map).cast<String, dynamic>();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        if (n >= 1) _days = n;
        _daysText.text = '$_days';
        if (o['$_p-sup'] is String) _sup = o['$_p-sup'];
        if (o['lgunrec-y'] is String && _unrec) _year.text = o['lgunrec-y'];
        if (o['lgret-st'] is String && lgRetStates.any((x) => x.$1 == o['lgret-st'])) _st = o['lgret-st'];
        if (o['lgret-m'] is String && (o['lgret-m'] == '' || RegExp(r'^\d{4}-\d{2}$').hasMatch(o['lgret-m']))) _month = o['lgret-m'];
      });
    });
  }

  @override
  void dispose() {
    _q.dispose();
    _daysText.dispose();
    _year.dispose();
    super.dispose();
  }

  /// lgOptSave: the selects and the month kept on this phone, with the other registers' choices.
  Future<void> _save() => lgOptPut(AppScope.read(context).db, _unrec ? {'lgunrec-sup': _sup, 'lgunrec-y': _year.text} : {'lgret-sup': _sup, 'lgret-st': _st, 'lgret-m': _month});

  void _set(VoidCallback f) {
    setState(f);
    _save();
  }

  /// lgSaveDays.
  void _setDays(String v) {
    // parseInt: the leading digits
    final n = int.tryParse(RegExp(r'^\s*(\d+)').firstMatch(v)?.group(1) ?? '') ?? 0;
    if (n < 1) return;
    setState(() => _days = n);
    AppScope.read(context).db.setDevice('ret_days', '$n');
  }

  /// lgOptSummary: the chosen supplier, «the search», the state, the month, the days.
  String _summary() => [
        if (_sup.isNotEmpty) _sup,
        if (_q.text.isNotEmpty) '«${_q.text}»',
        if (_unrec && _year.text.isNotEmpty) _year.text,
        if (!_unrec) ...[
        if (_st.isNotEmpty) lgRetStates.firstWhere((x) => x.$1 == _st).$2,
        if (_month.isNotEmpty) _month,
        if (_daysText.text.isNotEmpty) _daysText.text,
        ],
      ].join(' • ');

  InputDecoration _deco(String hint) => InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: css(16, FontWeight.w400, const Color(0xFF757575), 24),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        filled: true,
        fillColor: Colors.white,
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _field)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
      );

  Widget _filters(PurData d) {
    Widget pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);
    final names = supplierNames(d);
    final monthText = _month.isEmpty ? '--------- ----' : '${_monthNames[(int.tryParse(_month.substring(5)) ?? 1) - 1]} ${_month.substring(0, 4)}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      pair(
        regField('المذخر', regSelect(_sup.isEmpty ? 'كل المذاخر' : _sup, key: const Key('rt-sup'), onTap: () async {
          final v = await regChoose(context, [('', 'كل المذاخر'), for (final n in names) (n, n)], _sup, 'rt-sup');
          if (v != null) _set(() => _sup = v);
        })),
        regField(
          'بحث باسم المادة',
          SizedBox(
            height: 48,
            child: TextField(key: const Key('rt-q'), controller: _q, style: css(16, FontWeight.w400, _navy, 24), decoration: _deco('اسم المادة أو رقم القائمة...'), onChanged: (_) => setState(() {})),
          ),
        ),
      ),
      const SizedBox(height: 8),
      if (_unrec)
        pair(
          regField(
            'السنة (اختياري)',
            SizedBox(
              height: 48,
              child: TextField(
                key: const Key('ur-year'),
                controller: _year,
                keyboardType: TextInputType.number,
                style: css(16, FontWeight.w400, _navy, 24),
                decoration: _deco(''),
                onChanged: (_) => _set(() {}),
              ),
            ),
          ),
          const SizedBox(),
        ),
      if (!_unrec) ...[
      pair(
        regField('الحالة', regSelect(lgRetStates.firstWhere((x) => x.$1 == _st).$2, key: const Key('rt-st'), onTap: () async {
          final v = await regChoose(context, lgRetStates, _st, 'rt-st');
          if (v != null) _set(() => _st = v);
        })),
        regField('الشهر (اختياري)', regSelect(monthText, key: const Key('rt-month'), icon: 'lu_calendar_days', onTap: () async {
          final s = AppScope.read(context);
          final v = await regPickMonth(context, _month.isEmpty ? '${s.today.year}-${lgPad(s.today.month)}' : _month, clear: true);
          if (v != null) _set(() => _month = v);
        })),
      ),
      const SizedBox(height: 8),
      pair(
        regField(
          'تنبيه بعد (يوم)',
          SizedBox(
            height: 48,
            child: TextField(
              key: const Key('rt-days'),
              controller: _daysText,
              keyboardType: TextInputType.number,
              style: css(16, FontWeight.w400, _navy, 24),
              decoration: _deco(''),
              onChanged: (v) {
                _setDays(v);
                setState(() {});
              },
            ),
          ),
        ),
        const SizedBox(),
      ),
      ],
    ]);
  }

  /// «＋ تسجيل مردود», then «⬇️ Excel» and «🖨️ طباعة».
  Widget _actions(AppState s, List<Json> arr) => regActions(context,
      onPrint: () {
        final title = _unrec ? 'المردود غير المقطوع' : 'سجل المردود إلى المذاخر';
        reportFor(context, returnsDoc(s.invMeta, arr, unrec: _unrec, sup: _sup), title: title, name: '${_unrec ? 'unrecovered-returns' : 'returns'}-${_iso(s.today)}');
      },
      lead: _unrec ? null : Box(
        key: const Key('rt-new'),
        height: 44,
        radius: 12,
        color: _navy,
        border: _navy,
        onTap: () => showReturnNew(context),
        // «＋» (a full-width plus): no bundled font has it, so the plain «+» in its 12.5 px
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(width: 12.5, child: Center(child: Text('+', style: css(12.48, FontWeight.w800, Colors.white, 18.7)))),
          Text(' تسجيل مردود', style: css(12.48, FontWeight.w800, Colors.white, 18.7)),
        ]),
      ));

  /// #lgunrec-sum: the total, what is still piling up, what has its month.
  Widget _unrecSum(List<Json> arr) {
    double sum(Iterable<Json> x) => x.fold(0.0, (s, e) => s + puNum(e['amount']));
    final open = sum(arr.where((e) => !truthy(e['deductMonth']))), ded = sum(arr.where((e) => truthy(e['deductMonth'])));
    return Container(
      key: const Key('rt-sum'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('مجموع المردود غير المقطوع', style: css(16, FontWeight.w400, Colors.white, 24)),
        const SizedBox(height: 4),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${fmtNum(sum(arr))} د.ع', style: css(22.4, FontWeight.w700, const Color(0xFFF4B73F), 33.6)),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Text('متراكم: ${fmtNum(open)} • مُحدَّد اقتطاعه: ${fmtNum(ded)}', style: css(13.33, FontWeight.w400, Colors.white.withValues(alpha: .8), 20)),
          ),
        ]),
      ]),
    );
  }

  /// #lgret-sum.
  Widget _sum(List<Json> arr, DateTime now) {
    final total = arr.fold(0.0, (s, e) => s + puNum(e['amount']));
    final pend = [for (final e in arr) if (lgPending(e)) e];
    final late = pend.where((e) => lgDaysSince(e['date'], now) > _days).length;
    final small = css(13.33, FontWeight.w400, Colors.white.withValues(alpha: .8), 20);
    return Container(
      key: const Key('rt-sum'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('مجموع المردود', style: css(16, FontWeight.w400, Colors.white, 24)),
        const SizedBox(height: 4),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${fmtNum(total)} د.ع', style: css(22.4, FontWeight.w700, const Color(0xFFF4B73F), 33.6)),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: '${arr.length} مردود • بانتظار فاتورة: ${pend.length}'),
                if (late > 0) ...[
                  const TextSpan(text: ' • '),
                  TextSpan(text: 'متأخر: $late', style: const TextStyle(color: _red, decoration: TextDecoration.underline, decorationColor: _red)),
                ],
              ]),
              style: small,
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _chip((String, String) c) {
    if (c.$2 == 'stmt') {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const WebIc('lu_check', size: 14.4, color: _ink),
          const SizedBox(width: 4.8),
          Text('كشف', style: css(12, FontWeight.w800, _ink, 22)),
        ]),
      );
    }
    if (c.$2.isEmpty) return Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(c.$1, style: css(12, FontWeight.w800, _ink, 22)));
    // an <em class="tg">: its 2 px of padding round an 18 px line
    final (bg, fg) = c.$2 == 'bad' ? (const Color(0xFFFEE2E2), const Color(0xFFB91C1C)) : (const Color(0xFFFFEDD5), const Color(0xFFC2410C));
    return Container(
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Center(widthFactor: 1, child: Text(c.$1, maxLines: 1, style: css(12, FontWeight.w800, fg, 18))),
    );
  }

  /// One .bill-card of #lgret-list.
  Widget _card(AppState s, Json e) {
    final id = jsStr(e['id']), on = truthy(e['stmt']);
    return Container(
      key: Key('rt-card-$id'),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(const Color(0x140F1C38), 0, 1, 3)]),
      padding: const EdgeInsets.all(10),
      child: Row(children: [
        Expanded(
          child: GestureDetector(
            key: Key('rt-open-$id'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _openRet(s, id),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(str(e['supplier']), style: css(14.72, FontWeight.w700, _ink, 22.1)),
                for (final c in retChips(e, now: s.today, days: _days)) _chip(c),
              ]),
              const SizedBox(height: 6),
              Text(retLine(e, dmy), style: css(12, FontWeight.w400, _mute, 18)),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(fmtNum(e['amount']), style: css(16.32, FontWeight.w900, _navy, 24.5)),
          Text('د.ع', style: css(12, FontWeight.w700, _mute, 18)),
        ]),
        const SizedBox(width: 8),
        Box(
          key: Key('rt-ck-$id'),
          width: 46,
          height: 48,
          radius: 12,
          color: on ? const Color(0xFF16A34A) : Colors.white,
          border: on ? const Color(0xFF16A34A) : _line,
          borderWidth: 2,
          onTap: () => _stmt(s, e),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (on) const WebIc('lu_check', size: 16, color: Colors.white),
            Text('كشف', style: css(12, FontWeight.w800, on ? const Color(0xFFDCFCE7) : _mute, 14)),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data;
    if (d == null) return const SizedBox.shrink();
    final arr = retFiltered(d, widget.kind, sup: _sup, q: _q.text, st: _st, month: _month, year: _year.text.trim());
    // the web's page is never shorter than the screen and 6 px (#purchView min-height), so it scrolls 27 px at least:
    // a short register still scrolls that far
    return LayoutBuilder(builder: (c, box) => SingleChildScrollView(
      key: const Key('rt-list'),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight + 27),
        child: Padding(
      padding: EdgeInsets.fromLTRB(10, 14, 10, 63.8 + MediaQuery.paddingOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _unrec ? regHead('المردود غير المقطوع', 'ما لم يُقتطع من الكشوف') : regHead('المردود للمذاخر', 'متابعة فواتير المردود'),
        const SizedBox(height: 10),
        RegOpts(open: _open, summary: _summary(), onToggle: () => setState(() => _open = !_open), child: _filters(d)),
        const SizedBox(height: 10),
        _actions(s, arr),
        const SizedBox(height: 10),
        _unrec ? _unrecSum(arr) : _sum(arr, s.today),
        if (arr.isEmpty)
          Padding(padding: const EdgeInsets.all(30), child: Text(_unrec ? 'لا يوجد مردود غير مقطوع.' : 'لا يوجد مردود مسجّل بعد.', textAlign: TextAlign.center, style: css(16, FontWeight.w700, _mute, 24)))
        else
          for (final e in arr) _card(s, e),
      ]),
        ),
      ),
    ));
  }

  // ---- the actions; writes through list_edits.dart ----

  Future<bool> _run(Future<String?> Function() f, {String? ok}) async {
    if (_busy) return false;
    setState(() => _busy = true);
    final s = AppScope.read(context);
    final why = await s.busy(f);
    if (!mounted) return false;
    setState(() => _busy = false);
    if (why != null) {
      await webAlert(context, why);
    } else if (ok != null) {
      webToast(context, ok, kind: SheetKind.info, ms: 2200);
    }
    return why == null;
  }

  Json? _live(AppState s, String id) => s.purchases.data?.returns.where((x) => jsStr(x['id']) == id).firstOrNull;

  /// lgToggleStmt('ev', id).
  Future<void> _stmt(AppState s, Json e) {
    final id = jsStr(e['id']);
    return _run(() => s.ledgerChange([ledgerPath(id)], planEventStmt(id, !truthy(e['stmt']), s.ledgerNow)));
  }

  /// lgRetOpen.
  Future<void> _openRet(AppState s, String id) async {
    final what = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (c, _, _) => _RetSheet(id: id, days: _days),
    );
    if (what == null || !mounted) return;
    final e = _live(s, id);
    if (e == null) return;
    switch (what) {
      case 'cn':
        await _cn(s, e);
      case 'stmt':
        await _stmt(s, e);
      case 'deduct':
        await _deduct(s, e);
      case 'edit':
        await _edit(s, e);
      case 'delete':
        await _delete(s, e);
    }
  }

  /// lgSetCn.
  Future<void> _cn(AppState s, Json e) async {
    final no = TextEditingController(text: str(e['cnNo']));
    var date = str(e['cnDate']).isNotEmpty ? str(e['cnDate']) : _iso(s.today);
    final ok = await webFormSheet(context, title: 'فاتورة مردود المذخر', confirm: 'حفظ', cancel: 'إلغاء', body: (set) => [
          swLabel('رقم فاتورة المردود', swInput(no, key: const Key('rt-cn-no'), ltr: true)),
          swLabel('تاريخ الفاتورة', swDate(context, date, key: const Key('rt-cn-date'), onPicked: (v) => set(() => date = v))),
          swSmall('اترك الرقم فارغاً لإرجاع الحالة إلى «بانتظار فاتورة المردود».'),
        ]);
    final v = no.text.trim();
    // after the sheet's closing frames, which still draw the box
    Future<void>.delayed(const Duration(seconds: 1), no.dispose);
    if (ok != 'ok' || !mounted) return;
    final id = jsStr(e['id']);
    await _run(() => s.ledgerChange([ledgerPath(id)], planRetCn(id, v, date, s.ledgerNow)));
  }

  /// lgSetDeduct.
  Future<void> _deduct(AppState s, Json e) async {
    var m = str(e['deductMonth']).isNotEmpty ? str(e['deductMonth']) : '${s.today.year}-${lgPad(s.today.month)}';
    final had = str(e['deductMonth']).isNotEmpty;
    final r = await webFormSheet(context,
        title: 'شهر اقتطاع المردود غير المقطوع',
        confirm: 'حفظ',
        cancel: 'إغلاق',
        deny: had ? 'إلغاء الاقتطاع' : null,
        body: (set) => [
              swInfo([const TextSpan(text: 'المبلغ: '), TextSpan(text: fmtNum(e['amount']), style: const TextStyle(fontWeight: FontWeight.w700)), const TextSpan(text: ' د.ع')]),
              swLabel('شهر الاقتطاع', swMonth(context, m, key: const Key('rt-ded-month'), onPicked: (v) => set(() => m = v))),
              swSmall('يظهر هذا المبلغ مطروحاً في سجل الطلبيات لهذا الشهر. اتركه بلا شهر ليتراكم لحسابات نهاية السنة.'),
            ]);
    if (!mounted) return;
    final id = jsStr(e['id']);
    if (r == 'deny') {
      await _run(() => s.ledgerChange([ledgerPath(id)], planRetDeduct(id, '', s.ledgerNow)));
    } else if (r == 'ok') {
      await _run(() => s.ledgerChange([ledgerPath(id)], planRetDeduct(id, m, s.ledgerNow)));
    }
  }

  /// lgEditRet: a full page.
  Future<void> _edit(AppState s, Json e) async {
    final v = await Navigator.push<_RetEdit>(context, PageRouteBuilder<_RetEdit>(pageBuilder: (c, _, _) => _RetEditPage(e: e, actions: headerTools(c))));
    if (v == null || !mounted) return;
    final hasItems = e['items'] is List && (e['items'] as List).isNotEmpty;
    if (!hasItems && !(v.amount > 0)) {
      await webAlert(context, 'أدخل مبلغاً صحيحاً');
      return;
    }
    final id = jsStr(e['id']);
    await _run(() => s.ledgerChange([ledgerPath(id)], planRetEdit(id, date: v.date, reason: v.reason, note: v.note, mode: v.mode, amount: hasItems ? null : v.amount, upd: s.ledgerNow)));
  }

  /// lgDelRet: asked first; with its stock taken out, the box to give it back.
  Future<void> _delete(AppState s, Json e) async {
    final hasStock = truthy(e['stockOut']) && e['items'] is List && (e['items'] as List).isNotEmpty;
    // with a box to tick the web keeps the swal in the middle, else its bottom sheet
    final r = hasStock
        ? await webAsk(context, title: 'حذف المردود؟', text: 'سيُحذف من السجلات ويعود المبلغ إلى القائمة.', confirm: 'حذف', cancel: 'إلغاء', check: 'إعادة الكميات إلى المخزن')
        : await webSheet(context, kind: SheetKind.warning, title: 'حذف المردود؟', text: 'سيُحذف من السجلات ويعود المبلغ إلى القائمة.', confirm: 'حذف', cancel: 'إلغاء').then((v) => v == 'ok' ? false : null);
    if (r == null || !mounted) return;
    final id = jsStr(e['id']);
    if (hasStock && r) {
      await _run(() => s.retDeleteStock(e));
    } else {
      await _run(() => s.ledgerChange([ledgerPath(id)], planRetDelete(id, upd: s.ledgerNow, by: s.actorEmail)));
    }
  }
}

String _iso(DateTime d) => '${d.year}-${lgPad(d.month)}-${lgPad(d.day)}';

// ---------------------------------------------------------------------------
// lgRetOpen: the return in a popup, its buttons

class _RetSheet extends StatelessWidget {
  const _RetSheet({required this.id, required this.days});
  final String id;
  final int days;

  Widget _button(BuildContext c, String label, String icon, String what, {Color bg = Colors.white, Color fg = _navy, Color border = _line}) => Box(
        key: Key('rt-do-$what'),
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
    final e = s.purchases.data?.returns.where((x) => jsStr(x['id']) == id).firstOrNull;
    if (e == null) return const SizedBox.shrink();
    final items = [for (final l in (e['items'] is List ? e['items'] as List : const [])) if (l is Map) l.cast<String, dynamic>()];
    final small = css(12.8, FontWeight.w400, _slate, 22.4);
    final unrec = e['mode'] == 'unrec';
    final buttons = [
      _button(context, str(e['cnNo']).isNotEmpty ? 'تعديل فاتورة المردود' : 'تسجيل فاتورة المردود', 'lu_receipt_text', 'cn', bg: const Color(0xFFF4B73F), border: const Color(0xFFF4B73F)),
      _button(context, truthy(e['stmt']) ? 'إلغاء علامة الكشف' : 'استلمت الكشف', truthy(e['stmt']) ? 'lu_square_check' : 'lu_check', 'stmt'),
      if (unrec) _button(context, str(e['deductMonth']).isNotEmpty ? 'تغيير شهر الاقتطاع' : 'اقتطاع في شهر…', 'lu_calendar_days', 'deduct'),
      _button(context, 'تعديل', 'lu_pencil', 'edit'),
      _button(context, 'حذف', 'lu_trash', 'delete', bg: const Color(0xFFFFF5F5), fg: _red, border: const Color(0xFFFECACA)),
    ];
    final chips = retChips(e, now: s.today, days: days);
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          key: const Key('rt-sheet-scroll'),
          padding: const EdgeInsets.all(16),
          child: Material(
            key: const Key('rt-sheet'),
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
                      Padding(padding: const EdgeInsets.fromLTRB(70, 10, 12, 19.8), child: Text('${str(e['supplier'])} — ${fmtNum(e['amount'])} د.ع', style: cssRuqaa(19.2, Colors.white, 28.4))),
                      PositionedDirectional(
                        end: 10,
                        top: 14,
                        child: Box(key: const Key('rt-sheet-close'), width: 48, height: 48, onTap: () => Navigator.pop(context), child: Text('×', style: css(40, FontWeight.w400, const Color(0xFFCCCCCC), 46))),
                      ),
                    ]),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 18, 10, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text([dmy(e['date']), str(e['listNo']).isNotEmpty ? 'قائمة ${str(e['listNo'])}' : 'مردود عام', if (str(e['reason']).isNotEmpty) str(e['reason'])].join(' • '), style: css(13.6, FontWeight.w400, const Color(0xFF5B6578), 23.8)),
                  if (items.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    WebTable(top: 0, [
                      WRow([for (final h in const ['المادة', 'العدد', 'السعر', 'المجموع']) WCell(h, weight: FontWeight.w700, color: Colors.white, bg: _navy, line: _navy, start: true, pad: const EdgeInsets.symmetric(horizontal: 2, vertical: 7))]),
                      for (final l in items)
                        WRow([
                          for (final (k, t) in [str(l['name']), '${fmtNum(l['qty'])}${puNum(l['bq']) > 0 ? ' + بونص ${fmtNum(l['bq'])}' : ''}', fmtNum(l['cost']), fmtNum(puNum(l['qty']) * puNum(l['cost']))].indexed)
                            WCell(t, color: const Color(0xFF5B6578), start: k == 0, dir: k == 0 ? TextDirection.ltr : null, pad: const EdgeInsets.symmetric(horizontal: 3, vertical: 6)),
                        ]),
                    ]),
                  ],
                  const SizedBox(height: 8),
                  // inline <em class="tg">: their 2 px of padding round the 12 px of the text
                  Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                    for (final c in chips)
                      SizedBox(
                        height: 22.4,
                        child: Align(
                          alignment: Alignment.topCenter,
                          widthFactor: 1,
                          child: Container(
                            margin: const EdgeInsets.only(top: 2),
                            height: 16,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(color: switch (c.$2) { 'bad' => const Color(0xFFFEE2E2), 'warn' => const Color(0xFFFFEDD5), _ => null }, borderRadius: BorderRadius.circular(10)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              if (c.$2 == 'stmt') ...[const WebIc('lu_check', size: 14.4, color: _slate), const SizedBox(width: 4.8)],
                              // the inline box's text sits 2 px under its padding
                              Transform.translate(offset: const Offset(0, -1.3), child: Text(c.$2 == 'stmt' ? 'كشف' : c.$1, style: css(12, FontWeight.w800, switch (c.$2) { 'bad' => _red, 'warn' => const Color(0xFFC2410C), _ => _slate }, 12))),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                  if (str(e['cnDate']).isNotEmpty) Text('تاريخ فاتورة المردود: ${dmy(e['cnDate'])}', style: small),
                  if (str(e['note']).isNotEmpty) Text.rich(TextSpan(children: [const TextSpan(text: 'ملاحظات: ', style: TextStyle(fontWeight: FontWeight.w700)), TextSpan(text: str(e['note']))]), style: small),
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
// lgEditRet: the web's full-page form (swal-skin .dw-page)

class _RetEdit {
  _RetEdit(this.date, this.reason, this.amount, this.mode, this.note);
  final String date, reason, mode, note;
  final double amount;
}

class _RetEditPage extends StatefulWidget {
  const _RetEditPage({required this.e, required this.actions});
  final Json e;
  final List<Widget> actions;
  @override
  State<_RetEditPage> createState() => _RetEditPageState();
}

class _RetEditPageState extends State<_RetEditPage> {
  late String _date = str(widget.e['date']);
  late String _reason = lgReasons.contains(str(widget.e['reason'])) ? str(widget.e['reason']) : lgReasons.first;
  late String _mode = widget.e['mode'] == 'unrec' ? 'unrec' : 'net';
  late final _amount = TextEditingController(text: jsStr(widget.e['amount']));
  late final _note = TextEditingController(text: str(widget.e['note']));

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasItems = widget.e['items'] is List && (widget.e['items'] as List).isNotEmpty;
    const modes = [('net', 'يُخصم من كشف الشهر'), ('unrec', 'مردود غير مقطوع')];
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, Key key) =>
        Expanded(child: Box(key: key, height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: 'تعديل المردود', titleTop: 57.5, actions: widget.actions, onClose: () => Navigator.pop(context)),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              swLabel('التاريخ', swDate(context, _date, key: const Key('rt-ed-date'), onPicked: (v) => setState(() => _date = v))),
              const SizedBox(height: 12),
              swLabel('السبب', swSelect(_reason, key: const Key('rt-ed-reason'), onTap: () async {
                final v = await regChoose(context, [for (final r in lgReasons) (r, r)], _reason, 'rt-ed-reason');
                if (v != null) setState(() => _reason = v);
              })),
              const SizedBox(height: 12),
              swLabel(hasItems ? 'المبلغ (من المواد، غير قابل للتعديل)' : 'المبلغ', swInput(_amount, key: const Key('rt-ed-amount'), number: true, enabled: !hasItems)),
              const SizedBox(height: 12),
              swLabel('الاحتساب', swSelect(modes.firstWhere((m) => m.$1 == _mode).$2, key: const Key('rt-ed-mode'), onTap: () async {
                final v = await regChoose(context, modes, _mode, 'rt-ed-mode');
                if (v != null) setState(() => _mode = v);
              })),
              const SizedBox(height: 12),
              swLabel('ملاحظات', swInput(_note, key: const Key('rt-ed-note'), lines: 3)),
              if (hasItems) ...[const SizedBox(height: 12), swSmall('لتعديل المواد احذف المردود وسجّله من جديد.')],
            ]),
          ),
        ),
        Container(
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
          padding: EdgeInsets.fromLTRB(14, 11, 14, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            action('حفظ', wPop, Colors.white, () => Navigator.pop(context, _RetEdit(_date, _reason, double.tryParse(_amount.text.trim()) ?? double.nan, _mode, _note.text.trim())), const Key('rt-ed-save')),
            const SizedBox(width: 8),
            action('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context), const Key('rt-ed-cancel')),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// The web's form fields in a swal (.sw-form)

/// A label over its field (.sw-form label).
Widget swLabel(String label, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(height: 22.4, child: Text(label, style: css(12.8, FontWeight.w700, _slate, 22.4))),
      const SizedBox(height: 5),
      field,
    ]);

Widget swSmall(String t) => Text(t, style: css(12.48, FontWeight.w600, _mute, 21.2));

Widget swInfo(List<InlineSpan> spans) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
      child: Text.rich(TextSpan(children: spans), style: css(14.4, FontWeight.w400, wSub, 25.2)),
    );

InputDecoration _swDeco({bool enabled = true}) => InputDecoration(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      filled: true,
      fillColor: enabled ? Colors.white : const Color(0xFFF1F5F9),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line)),
      disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
    );

Widget swInput(TextEditingController c, {Key? key, bool ltr = false, bool number = false, bool enabled = true, int lines = 1}) => SizedBox(
      // a textarea of 3 rows: 103.6 px with its padding and border
      height: lines == 1 ? 46 : 103.6,
      child: TextField(
        key: key,
        controller: c,
        enabled: enabled,
        minLines: lines == 1 ? 1 : null,
        maxLines: lines == 1 ? 1 : null,
        expands: lines > 1,
        textAlignVertical: lines > 1 ? TextAlignVertical.top : null,
        textDirection: ltr ? TextDirection.ltr : null,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
        style: css(16, FontWeight.w400, enabled ? _navy : _mute, 24),
        decoration: _swDeco(enabled: enabled),
      ),
    );

Widget swSelect(String value, {Key? key, VoidCallback? onTap}) => Box(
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

/// An input type=date: shown mm/dd/yyyy as Chrome does.
Widget swDate(BuildContext context, String iso, {Key? key, required ValueChanged<String> onPicked}) {
  final d = DateTime.tryParse(iso);
  return Box(
    key: key,
    height: 46,
    radius: 12,
    color: Colors.white,
    border: _line,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    onTap: () async {
      final v = await regPickDate(context, initial: d ?? DateTime.now(), first: DateTime(2000), last: DateTime(2100));
      if (v != null) onPicked(_iso(v));
    },
    child: Row(textDirection: TextDirection.ltr, children: [
      Text(d == null ? 'mm/dd/yyyy' : '${lgPad(d.month)}/${lgPad(d.day)}/${d.year}', textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, _navy, 24)),
      const Spacer(),
      const WebIc('lu_calendar_days', size: 16, color: Colors.black),
    ]),
  );
}

/// An input type=month: «December 2026».
Widget swMonth(BuildContext context, String m, {Key? key, required ValueChanged<String> onPicked}) => Box(
      key: key,
      height: 46,
      radius: 12,
      color: Colors.white,
      border: _line,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      onTap: () async {
        final v = await regPickMonth(context, m);
        if (v != null) onPicked(v);
      },
      child: Row(textDirection: TextDirection.ltr, children: [
        Text(m.length == 7 ? '${_monthNames[(int.tryParse(m.substring(5)) ?? 1) - 1]} ${m.substring(0, 4)}' : '--------- ----', textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, _navy, 24)),
        const Spacer(),
        const WebIc('lu_calendar_days', size: 16, color: Colors.black),
      ]),
    );

/// A swal with a form (.sw-form) as a bottom sheet: a title in the middle,
/// the fields, then «حفظ» and the others. 'ok', 'deny' or null.
Future<String?> webFormSheet(BuildContext context, {required String title, required List<Widget> Function(StateSetter set) body, required String confirm, String? cancel, String? deny}) =>
    showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (c, _, _) => StatefulBuilder(builder: (c, set) {
        Widget button(String label, Color bg, Color fg, String result, Key key) => Box(key: key, height: 48, color: bg, radius: 12, onTap: () => Navigator.pop(c, result), child: Text(label, style: css(15.2, FontWeight.w800, fg, 22.8)));
        final main = button(confirm, wPop, Colors.white, 'ok', const Key('sw-ok'));
        final ghost = cancel == null ? null : button(cancel, const Color(0xFFEEF1F6), wSec, '', const Key('sw-cancel'));
        final denied = deny == null ? null : button(deny, wRedSoft, wRed, 'deny', const Key('sw-deny'));
        final fields = body(set);
        return Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              width: MediaQuery.sizeOf(c).width * .94,
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .9),
              decoration: BoxDecoration(color: Colors.white, borderRadius: const BorderRadius.vertical(top: Radius.circular(26)), boxShadow: [cssShadow(const Color(0x610A1428), 0, 22, 60)]),
              child: Stack(children: [
                Positioned(top: 8, left: 0, right: 0, child: Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: wSoftLine, borderRadius: BorderRadius.circular(2))))),
                Padding(
                  padding: EdgeInsets.fromLTRB(10, 14, 10, 14 + MediaQuery.paddingOf(c).bottom),
                  child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      // the title keeps the icon's room at its start empty (.dw-sheet h2)
                      Padding(padding: const EdgeInsetsDirectional.only(start: 56), child: Text(title, style: css(16.8, FontWeight.w800, wPop, 25.2))),
                      const SizedBox(height: 12),
                      for (final (i, f) in fields.indexed) ...[if (i > 0) const SizedBox(height: 12), f],
                      const SizedBox(height: 16),
                      if (deny == null)
                        Row(children: [Expanded(flex: 207, child: main), if (ghost != null) ...[const SizedBox(width: 12), Expanded(flex: 148, child: ghost)]])
                      else ...[
                        main,
                        const SizedBox(height: 12),
                        Row(children: [Expanded(child: denied!), const SizedBox(width: 12), Expanded(child: ghost ?? const SizedBox())]),
                      ],
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        );
      }),
    ).then((v) => v == '' ? null : v);

/// The web's askSure-style swal in the middle: a warning, a title, a line, a
/// box to tick ([check]), and two buttons. Null: cancelled; else the box.
Future<bool?> webAsk(BuildContext context, {required String title, String? text, required String confirm, required String cancel, String? check}) {
  var on = true;
  return showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'إغلاق',
    barrierColor: const Color(0x66000000),
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (c, _, _) => StatefulBuilder(
      builder: (c, set) => webDialogFrame(
        c,
        Column(key: const Key('ask'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 30.8),
          const Center(child: WebIc('lu_triangle_alert', size: 52, color: Color(0xFFF8BB86))),
          const SizedBox(height: 24),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(title, textAlign: TextAlign.center, style: css(16.8, FontWeight.w800, wPop, 25.2))),
          if (text != null) Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 0), child: Text(text, textAlign: TextAlign.center, style: css(14, FontWeight.w400, wSub, 24.5))),
          if (check != null)
            Padding(
              padding: EdgeInsets.only(top: text != null ? 16 : 22),
              child: GestureDetector(
                key: const Key('ask-check'),
                onTap: () => set(() => on = !on),
                child: Padding(padding: const EdgeInsetsDirectional.only(start: 6.4), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(width: 13, height: 13, child: Checkbox(value: on, onChanged: (v) => set(() => on = v ?? false), materialTapTargetSize: MaterialTapTargetSize.shrinkWrap, visualDensity: VisualDensity.compact)),
                  const SizedBox(width: 6.5),
                  Text(check, style: css(16, FontWeight.w400, const Color(0xFF0F172A), 24)),
                ])),
              ),
            ),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(children: [
              Expanded(child: webDialogButton(cancel, const Color(0xFFEEF1F6), wSec, () => Navigator.pop(c), key: const Key('ask-cancel'))),
              const SizedBox(width: 8),
              Expanded(child: webDialogButton(confirm, wRed, Colors.white, () => Navigator.pop(c, on), key: const Key('ask-ok'))),
            ]),
          ),
          const SizedBox(height: 16),
        ]),
      ),
    ),
  );
}
