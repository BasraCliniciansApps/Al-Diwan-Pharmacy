// «المناقلة بين الصيدليات» of the incoming «السجلات» tab: a copy of the web's
// #puPane-xfer (ledger3.js lgInitXfer, lgRenderXfer, lgAddPharmacy,
// lgXpayForm, lgXferOpen, lgDelEvent; ledger4.js lgOptWrap) and its #lgX
// sheet (lgxOpen, lgxRender, lgxSearchInput, lgxAddProd, lgxSave_).
import '../web/date_pick.dart';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/alerts.dart';
import '../../core/barcode.dart' show parseGS1, cleanBarcode;
import '../../core/js.dart';
import '../../core/ledger.dart';
import '../../core/ledger_pay.dart';
import '../../core/ledger_xfer.dart';
import '../../core/list_stock.dart' show XLine, xferTwice;
import '../../core/print/reports.dart';
import '../../core/purchases.dart';
import '../../core/stock.dart' show stockLabel, subCountOf, getBatches, expiryDaysOf, getProductExpiryDates;
import '../app_state.dart';
import '../list_edits.dart';
import '../web/css.dart';
import '../web/drop_list.dart';
import '../web/dialogs.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../web/table.dart';
import '../web/tools.dart' show headerTools;
import 'purchase_bonus.dart' show monthText;
import 'print.dart' show reportFor;
import 'purchase_entry.dart' show pickRow;
import 'purchase_log.dart' show dmy;
import 'purchase_month.dart';
import 'purchase_pay.dart' show swSelectBox;
import 'purchase_return_new.dart' show bidiDir;
import 'purchase_returns.dart' show webAsk;
import 'scanner.dart' show scanCode;

const _mute = Color(0xFF5B6B82), _navy = Color(0xFF0F1C38), _ink = Color(0xFF111111), _field = Color(0xFF718096);
const _red = Color(0xFFB91C1C), _line = Color(0xFFCBD5E1), _slate = Color(0xFF475569), _sub = Color(0xFF5B6578), _text = Color(0xFF0F172A);

String _iso(DateTime d) => '${d.year}-${lgPad(d.month)}-${lgPad(d.day)}';

class PurchaseXfer extends StatefulWidget {
  const PurchaseXfer({super.key});

  @override
  State<PurchaseXfer> createState() => _PurchaseXferState();
}

class _PurchaseXferState extends State<PurchaseXfer> {
  bool _open = false, _busy = false;
  String _type = 'month', _month = '', _ph = '';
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
        if (payTypes.any((t) => t.$1 == o['lgfType'])) _type = o['lgfType'];
        if (o['lgfMonth'] is String && RegExp(r'^\d{4}-\d{2}$').hasMatch(o['lgfMonth'])) _month = o['lgfMonth'];
        if (o['lgfYear'] is String && RegExp(r'^\d+$').hasMatch(o['lgfYear'])) _year.text = o['lgfYear'];
        if (o['lgxfSel'] is String) _ph = o['lgxfSel'];
        _yearWas = _opts();
      });
    });
  }

  @override
  void dispose() {
    _year.dispose();
    super.dispose();
  }

  Json _opts() => {'lgfType': _type, 'lgfMonth': _month, 'lgfYear': _year.text, 'lgxfSel': _ph};

  /// lgOptSave: only the choice that changed is kept on this phone.
  void _set(VoidCallback f, [Json? before]) {
    final was = before ?? _opts();
    setState(f);
    final now = _opts();
    lgOptPut(AppScope.read(context).db, {for (final e in now.entries) if (was[e.key] != e.value) e.key: e.value});
  }

  PayRange _range(AppState s) => payRange(_type, month: _month, year: RegExp(r'^\d+$').hasMatch(_year.text.trim()) ? _year.text.trim() : '', now: s.today);

  /// lgFillXferSel keeps a pharmacy only while the list has it.
  String _phIn(PurData d) => _ph.isNotEmpty && xferPharmacies(d).contains(_ph) ? _ph : '';

  String _summary(PurData d) => [
        payTypes.firstWhere((t) => t.$1 == _type).$2,
        if (_type == 'month' && _month.isNotEmpty) _month,
        if (_type == 'year' && _year.text.isNotEmpty) _year.text,
        if (_phIn(d).isNotEmpty) _phIn(d),
      ].join(' • ');

  // ---- the page ----

  Widget _filters(PurData d) {
    Widget pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);
    final type = regField('الفترة', regSelect(payTypes.firstWhere((t) => t.$1 == _type).$2, key: const Key('xf-type'), onTap: () async {
      final v = await regChoose(context, payTypes, _type, 'xf-type');
      if (v != null) _set(() => _type = v);
    }));
    final second = switch (_type) {
      'month' => regField('الشهر', regSelect(monthText(_month), key: const Key('xf-month'), icon: 'lu_calendar_days', onTap: () async {
          final v = await regPickMonth(context, _month);
          if (v != null) _set(() => _month = v);
        })),
      'year' => regField(
          'السنة',
          SizedBox(
            height: 48,
            child: TextField(
              key: const Key('xf-year'),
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
    final names = xferPharmacies(d);
    final cur = _phIn(d);
    // .lg-wide: the pharmacy has the whole row
    final ph = regField('الصيدلية (اختر لفتح سجلها)', regSelect(cur.isEmpty ? 'كل الصيدليات' : cur, key: const Key('xf-ph'), onTap: () async {
      final v = await regChoose(context, [('', 'كل الصيدليات'), for (final n in names) (n, n)], cur, 'xf-ph');
      if (v != null) _set(() => _ph = v);
    }));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      pair(type, second ?? const SizedBox()),
      const SizedBox(height: 8),
      ph,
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

  /// «＋ مناقلة», «＋ صيدلية», «💵 دفعة», then Excel and print.
  Widget _actions(AppState s, PurData d) => regActions(context,
      onPrint: () {
        final ph = _phIn(d), rg = _range(s);
        reportFor(context, transfersDoc(s.invMeta, xferData(d, rg, ph: ph), ph: ph, label: rg.label), title: 'كشف المناقلة بين الصيدليات', name: 'transfers-${s.today.year}-${lgPad(s.today.month)}-${lgPad(s.today.day)}');
      },
      lead: _tbButton('مناقلة', key: const Key('xf-new'), plus: true, primary: true, onTap: () => _new(s, d)),
      row: [
        _tbButton('صيدلية', key: const Key('xf-pharm'), plus: true, onTap: () => _addPharm(s, d)),
        _tbButton('دفعة', key: const Key('xf-pay'), icon: 'lu_banknote', onTap: () => _payForm(s, d)),
      ]);

  /// #lgxf-sum: the net, for us or on us, and its four parts.
  Widget _sum(XferData x, String ph) => Container(
        key: const Key('xf-sum'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${ph.isNotEmpty ? '$ph — ' : ''}الصافي ${x.bal >= 0 ? 'لك' : 'عليك'}', style: css(16, FontWeight.w400, Colors.white, 24)),
          const SizedBox(height: 4),
          // the amount, then <small> pushed to the end: beside it when both fit, else under it
          LayoutBuilder(builder: (c, box) {
            final bigText = '${fmtNum(x.bal.abs())} د.ع';
            final big = Text(bigText, style: css(22.4, FontWeight.w700, const Color(0xFFF4B73F), 33.6));
            final smallStyle = css(40 / 3, FontWeight.w400, Colors.white.withValues(alpha: .8), 20);
            final small = 'مُرسل ${fmtNum(x.out)} • مُستلَم ${fmtNum(x.inn)} • دفعات مستلمة ${fmtNum(x.recv)} • مدفوعة ${fmtNum(x.paid)}';
            double w(String text, TextStyle st) {
              final tp = TextPainter(text: TextSpan(text: text, style: st), textDirection: TextDirection.rtl, maxLines: 1)..layout();
              final out = tp.width;
              tp.dispose();
              return out;
            }

            if (w(bigText, css(22.4, FontWeight.w700, Colors.white, 33.6)) + 12 + w(small, smallStyle) <= box.maxWidth) {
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

  /// An <em class="tg">: plain, or 'warn' for a transfer sent.
  Widget _chip(String text, {bool warn = false}) {
    if (warn) {
      return Container(
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: const Color(0xFFFFEDD5), borderRadius: BorderRadius.circular(10)),
        child: Center(widthFactor: 1, child: Text(text, maxLines: 1, style: css(12, FontWeight.w800, const Color(0xFFC2410C), 18))),
      );
    }
    return Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: SizedBox(height: 22, child: Center(widthFactor: 1, child: Text(text, style: css(12, FontWeight.w800, _ink, 18)))));
  }

  /// One .bill-card.
  Widget _card(AppState s, Json e) {
    final items = e['items'] is List ? (e['items'] as List).length : -1;
    final line = [dmy(e['date']), if (items >= 0) '$items مادة', if (str(e['note']).isNotEmpty) str(e['note'])].join(' • ');
    return Container(
      key: Key('xf-card-${jsStr(e['id'])}'),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(const Color(0x140F1C38), 0, 1, 3)]),
      padding: const EdgeInsets.all(10),
      child: Row(children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openOne(s, jsStr(e['id'])),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(str(e['pharmacy']), style: css(14.72, FontWeight.w700, _ink, 22.1)),
                _chip(xferLabel(e), warn: e['kind'] == 'xfer' && e['dir'] == 'out'),
              ]),
              const SizedBox(height: 6),
              Text(line, style: css(12, FontWeight.w400, _mute, 18)),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(fmtNum(e['amount']), style: css(16.32, FontWeight.w900, _navy, 24.5)),
          Text('د.ع', style: css(12, FontWeight.w700, _mute, 18)),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data;
    if (d == null) return const SizedBox.shrink();
    final ph = _phIn(d);
    final x = xferData(d, _range(s), ph: ph);
    // the web's page is never shorter than the screen and 6 px (#purchView min-height)
    return LayoutBuilder(
      builder: (c, box) => SingleChildScrollView(
        key: const Key('xf-list'),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight + 27),
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, 14, 10, 63.8 + MediaQuery.paddingOf(context).bottom),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              regHead('المناقلة بين الصيدليات', 'كشف لكل صيدلية'),
              const SizedBox(height: 10),
              RegOpts(open: _open, summary: _summary(d), onToggle: () => setState(() => _open = !_open), child: _filters(d)),
              const SizedBox(height: 10),
              _actions(s, d),
              const SizedBox(height: 10),
              _sum(x, ph),
              if (x.all.isEmpty)
                Padding(padding: const EdgeInsets.all(30), child: Text('لا توجد مناقلات. أضف صيدلية ثم سجّل أول مناقلة.', textAlign: TextAlign.center, style: css(16, FontWeight.w700, _mute, 24)))
              else
                for (final e in x.all) _card(s, e),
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

  /// lgxOpen('xfer', {pharmacy}).
  Future<void> _new(AppState s, PurData d) async {
    await showLgxSheet(context, pharmacy: _phIn(d));
  }

  /// lgAddPharmacy: a name already there is chosen, a new one added and chosen.
  Future<void> _addPharm(AppState s, PurData d) async {
    final v = await webInput(context, title: 'إضافة صيدلية', hint: 'اسم الصيدلية', gap: 16, bar: true, number: false, confirm: 'إضافة', keyPrefix: 'xf-pharm', check: (v) => v.trim().isEmpty ? 'اكتب الاسم' : null);
    if (v == null || !mounted) return;
    final name = v.trim();
    if (name.isEmpty) return;
    final have = xferPharmacies(s.purchases.data ?? d).where((n) => puKey(n) == puKey(name)).firstOrNull;
    if (have != null) return setState(() => _ph = have);
    if (await _run(() => s.pharmAdd(name)) && mounted) setState(() => _ph = name);
  }

  /// lgXpayForm: a full page; at least one pharmacy first.
  Future<void> _payForm(AppState s, PurData d) async {
    final names = xferPharmacies(d);
    final ph = _phIn(d);
    if (ph.isEmpty && names.isEmpty) return webAlert(context, 'أضف صيدلية أولاً', info: true);
    final id = s.newLgId();
    await Navigator.push<void>(
        context,
        PageRouteBuilder<void>(
            pageBuilder: (c, _, _) => _XpayPage(
                  names: names,
                  pharmacy: ph.isNotEmpty ? ph : names.first,
                  today: _iso(s.today),
                  actions: headerTools(c),
                  save: (fields) => s.busy(() => s.xpayNew(id, fields)),
                )));
  }

  Json? _live(AppState s, String id) => s.purchases.data?.ledger.where((x) => jsStr(x['id']) == id && !truthy(x['del'])).firstOrNull;

  /// lgXferOpen, then lgDelEvent.
  Future<void> _openOne(AppState s, String id) async {
    final what = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (c, _, _) => _XferSheet(id: id),
    );
    if (what != 'delete' || !mounted) return;
    final e = _live(s, id);
    if (e == null) return;
    final items = e['items'] is List ? e['items'] as List : const [];
    final hasStock = truthy(e['stockApplied']) && items.isNotEmpty;
    if (hasStock) {
      final reverse = await webAsk(context, title: 'حذف هذا السجل؟', confirm: 'حذف', cancel: 'إلغاء', check: 'عكس أثره على المخزن');
      if (reverse == null || !mounted) return;
      await _run(() => s.xferDelete(e, reverse: reverse));
    } else {
      final ok = await webSheet(context, kind: SheetKind.danger, title: 'حذف هذا السجل؟', confirm: 'حذف', cancel: 'إلغاء');
      if (ok == 'ok' && mounted) await _run(() => s.xferDelete(e, reverse: false));
    }
  }
}

// ---------------------------------------------------------------------------
// lgXferOpen: the record in a popup, its one button

class _XferSheet extends StatelessWidget {
  const _XferSheet({required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final e = s.purchases.data?.ledger.where((x) => jsStr(x['id']) == id && !truthy(x['del'])).firstOrNull;
    if (e == null) {
      // deleted meanwhile (from another phone): the popup goes
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // once: only while this popup is still the top of its navigator
        if (context.mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.maybePop(context);
      });
      return const SizedBox.shrink();
    }
    final items = [for (final l in (e['items'] is List ? e['items'] as List : const [])) if (l is Map) l.cast<String, dynamic>()];
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Material(
            key: const Key('xf-sheet'),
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
                      Padding(padding: const EdgeInsets.fromLTRB(70, 10, 12, 19.8), child: Text('${str(e['pharmacy'])} — ${fmtNum(e['amount'])} د.ع', style: cssRuqaa(19.2, Colors.white, 28.4))),
                      PositionedDirectional(
                        end: 10,
                        top: 14,
                        child: Box(key: const Key('xf-sheet-close'), width: 48, height: 48, onTap: () => Navigator.pop(context), child: Text('×', style: css(40, FontWeight.w400, const Color(0xFFCCCCCC), 46))),
                      ),
                    ]),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 18, 10, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('${dmy(e['date'])} • ${xferLabel(e)}', style: css(13.6, FontWeight.w400, _sub, 23.8)),
                  if (items.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    WebTable(top: 0, [
                      WRow([for (final h in const ['المادة', 'العدد', 'السعر', 'النفاذ']) WCell(h, weight: FontWeight.w700, color: Colors.white, bg: _navy, line: _navy, start: true, pad: const EdgeInsets.symmetric(horizontal: 2, vertical: 7))]),
                      for (final l in items)
                        WRow([
                          for (final (k, t) in [str(l['name']), fmtNum(l['qty']), fmtNum(l['cost']), str(l['expiry']).isNotEmpty ? str(l['expiry']) : '—'].indexed)
                            WCell(t, color: _sub, start: k == 0, right: k == 0, dir: k == 0 || k == 3 ? TextDirection.ltr : null, pad: const EdgeInsets.symmetric(horizontal: 3, vertical: 6)),
                        ]),
                    ]),
                  ],
                  if (str(e['note']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(str(e['note']), style: css(12.8, FontWeight.w400, _slate, 22.4))),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: Box(
                        key: const Key('xf-do-delete'),
                        height: 48,
                        color: const Color(0xFFFFF5F5),
                        radius: 12,
                        border: const Color(0xFFFECACA),
                        onTap: () => Navigator.pop(context, 'delete'),
                        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const WebIc('lu_trash', size: 16.3, color: _red),
                          const SizedBox(width: 6),
                          Text('حذف', style: css(13.6, FontWeight.w800, _red, 20.4)),
                        ]),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Expanded(child: SizedBox.shrink()),
                  ]),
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
// lgXpayForm: the web's full-page swal (.dw-page)

class _XpayPage extends StatefulWidget {
  const _XpayPage({required this.names, required this.pharmacy, required this.today, required this.actions, required this.save});
  final List<String> names;
  final String pharmacy, today;
  final List<Widget> actions;
  final Future<String?> Function(Json fields) save;
  @override
  State<_XpayPage> createState() => _XpayPageState();
}

class _XpayPageState extends State<_XpayPage> {
  late String _ph = widget.pharmacy, _dir = 'recv', _date = widget.today;
  final _amount = TextEditingController(), _note = TextEditingController();
  String? _why;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Widget _label(String t, Widget field) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: 23.4, child: Text(t, style: css(12.8, FontWeight.w700, _slate, 23.4))),
          const SizedBox(height: 4),
          field,
        ]),
      );

  InputDecoration get _deco => InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        filled: true,
        fillColor: Colors.white,
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
      );

  Widget _dateBox() {
    final d = DateTime.tryParse(_date);
    return Box(
      key: const Key('xp-date'),
      height: 46,
      radius: 12,
      color: Colors.white,
      border: _line,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      onTap: () async {
        final v = await regPickDate(context, initial: d ?? DateTime.now(), first: DateTime(2000), last: DateTime(2100));
        if (v != null) setState(() => _date = _iso(v));
      },
      child: Row(children: [
        const WebIc('lu_calendar_days', size: 16, color: Colors.black),
        const SizedBox(width: 6),
        Text(d == null ? 'mm/dd/yyyy' : '${lgPad(d.month)}/${lgPad(d.day)}/${d.year}', textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, _navy, 24)),
      ]),
    );
  }

  Future<void> _ok() async {
    if (_saving) return;
    final a = double.tryParse(_amount.text.trim()) ?? 0;
    if (!(a > 0)) return setState(() => _why = 'أدخل المبلغ');
    _saving = true;
    final failed = await widget.save({'pharmacy': _ph, 'dir': _dir, 'amount': tidy(a), 'date': _date.isNotEmpty ? _date : widget.today, 'note': _note.text.trim()});
    _saving = false;
    if (!mounted) return;
    if (failed != null) return webAlert(context, failed);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, Key key) =>
        Expanded(child: Box(key: key, height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: 'دفعة بين الصيدليات', titleTop: 57.5, actions: widget.actions, onClose: () => Navigator.pop(context)),
        if (_why != null)
          Container(
            key: const Key('xp-why'),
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
            key: const Key('xp-body'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _label(
                  'الصيدلية',
                  swSelectBox(_ph, key: const Key('xp-ph'), onTap: () async {
                    final v = await regChoose(context, [for (final n in widget.names) (n, n)], _ph, 'xp-ph');
                    if (v != null) setState(() => _ph = v);
                  })),
              _label(
                  'نوع الحركة',
                  swSelectBox(xpayDirs.firstWhere((x) => x.$1 == _dir).$2, key: const Key('xp-dir'), onTap: () async {
                    final v = await regChoose(context, xpayDirs, _dir, 'xp-dir');
                    if (v != null) setState(() => _dir = v);
                  })),
              _label(
                  'المبلغ (د.ع)',
                  SizedBox(
                    height: 46,
                    child: TextField(key: const Key('xp-amount'), controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: css(16, FontWeight.w400, _navy, 24), decoration: _deco),
                  )),
              _label('التاريخ', _dateBox()),
              _label(
                  'ملاحظات',
                  SizedBox(
                    height: 103.56,
                    child: TextField(
                      key: const Key('xp-note'),
                      controller: _note,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      textDirection: bidiDir(_note.text),
                      style: css(16, FontWeight.w400, _navy, 24),
                      decoration: _deco,
                      onChanged: (_) => setState(() {}),
                    ),
                  )),
            ]),
          ),
        ),
        Container(
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
          padding: EdgeInsets.fromLTRB(14, 11, 14, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            action('حفظ', wPop, Colors.white, _ok, const Key('xp-save')),
            const SizedBox(width: 8),
            action('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context), const Key('xp-cancel')),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// #lgX: the transfer sheet (lgxOpen('xfer')), its lines, search and save

class _XL {
  _XL({required this.pid, required this.name, required this.qty, required this.cost, this.expiry = '', this.part = false});
  final int pid;
  final String name;
  int qty;
  double cost;
  String expiry;
  final bool part;
  late final qtyText = TextEditingController(text: qty > 0 ? '$qty' : '');
  late final costText = TextEditingController(text: cost > 0 ? jsStr(tidy(cost)) : '');
}

/// Opens the sheet ([kind] 'xfer', or 'exp' for an item written off, [edit]
/// that record); true when it was saved.
Future<bool> showLgxSheet(BuildContext context, {String kind = 'xfer', String pharmacy = '', Json? edit, int pid = 0, List<int> pids = const [], Map<int, int> qtys = const {}}) async {
  final saved = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'إغلاق',
    barrierColor: const Color(0x66000000),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (c, _, _) => _Lgx(kind: kind, pharmacy: pharmacy, edit: edit, pid: pid, pids: pids, qtys: qtys),
  );
  return saved == true;
}

class _Lgx extends StatefulWidget {
  const _Lgx({required this.kind, required this.pharmacy, this.edit, this.pid = 0, this.pids = const [], this.qtys = const {}});
  final String kind, pharmacy;
  final Json? edit;

  /// lgxOpen(kind, {pid}): opened from the item's sheet with its line.
  final int pid;

  /// lgxOpen(kind, {items}): the alerts' chosen items.
  final List<int> pids;

  /// The quantities to start the chosen items with (xfGo).
  final Map<int, int> qtys;
  @override
  State<_Lgx> createState() => _LgxState();
}

class _LgxState extends State<_Lgx> {
  late final AppState _s = AppScope.read(context);
  // a fixed id for the sheet: two taps of «حفظ» take the stock once
  late final String _evId = widget.edit != null ? jsStr(widget.edit!['id']) : _s.newLgId();
  late String _ph, _dir = 'out', _mode = 'credit', _date = _iso(_s.today), _reason = lgExpReasons.first;
  bool get _isX => widget.kind == 'xfer';
  bool get _editing => widget.edit != null;
  final _note = TextEditingController(), _search = TextEditingController();
  final _lines = <_XL>[];
  bool _stock = true, _busy = false;
  final _link = LayerLink(), _ctl = OverlayPortalController();
  final _fieldKey = GlobalKey();
  BuildContext? get _fieldAt => _fieldKey.currentContext;

  @override
  void initState() {
    super.initState();
    final names = _s.purchases.data == null ? const <String>[] : xferPharmacies(_s.purchases.data!);
    // lgxFillPh: the pharmacy chosen, else the first of the list
    _ph = names.contains(widget.pharmacy) ? widget.pharmacy : (names.isNotEmpty ? names.first : '');
    // lgxOpen(…, {edit}): the record's lines, date, note and reason; the stock left alone
    final e = widget.edit;
    if (e != null) {
      for (final l in (e['items'] is List ? e['items'] as List : const [])) {
        if (l is! Map) continue;
        _lines.add(_XL(pid: intOf(l['pid']), name: str(l['name']), qty: puNum(l['qty']).toInt(), cost: puNum(l['cost']).toDouble(), expiry: str(l['expiry']), part: l['unit'] == 'part'));
      }
      if (str(e['date']).isNotEmpty) _date = str(e['date']);
      _note.text = str(e['note']);
      _reason = str(e['reason']).isNotEmpty ? str(e['reason']) : lgExpReasons.first;
      _stock = false;
    }
    final p = widget.pid > 0 ? _s.product('${widget.pid}') : null;
    if (p != null) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _addProd(p) : null);
    if (widget.pids.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final id in widget.pids) {
          final x = _s.product('$id');
          if (x == null || !mounted) continue;
          _addProd(x);
          final n = widget.qtys[id], line = _lines.where((l) => l.pid == id).firstOrNull;
          if (n != null && n > 0 && line != null) {
            setState(() {
              line.qty = n;
              line.qtyText.text = '$n';
            });
          }
        }
      });
    }
  }

  @override
  void dispose() {
    for (final c in [_note, _search, for (final l in _lines) ...[l.qtyText, l.costText]]) {
      c.dispose();
    }
    super.dispose();
  }

  double get _sum => _lines.where((l) => l.qty > 0).fold(0.0, (s, l) => s + l.qty * l.cost);

  Widget _labelled(String t, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 18.23, child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12.16, FontWeight.w800, _slate, 18.23))),
        const SizedBox(height: 4),
        field,
      ]);

  Widget _select(String value, String key, VoidCallback onTap) => Box(
        key: Key(key),
        height: 48,
        radius: 12,
        color: Colors.white,
        border: _field,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: css(14.72, FontWeight.w400, _navy, 22))),
          const WebIc('lu_chevron_down', size: 16, color: Colors.black),
        ]),
      );

  Widget _dateBox() => Box(
        key: const Key('lgx-date'),
        height: 48,
        radius: 12,
        color: Colors.white,
        border: _field,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        onTap: () async {
          final v = await regPickDate(context, initial: DateTime.tryParse(_date) ?? _s.today, first: DateTime(2000), last: DateTime(2100));
          if (v != null) setState(() => _date = _iso(v));
        },
        child: Row(textDirection: TextDirection.ltr, children: [
          Text(_date.length == 10 ? '${_date.substring(5, 7)}/${_date.substring(8)}/${_date.substring(0, 4)}' : 'mm/dd/yyyy', textDirection: TextDirection.ltr, style: css(14.72, FontWeight.w400, _navy, 22)),
          const Spacer(),
          const WebIc('lu_calendar_days', size: 16, color: Colors.black),
        ]),
      );

  InputDecoration _deco(String hint, {double size = 16}) => InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: css(size, FontWeight.w400, const Color(0xFF757575), size * 1.5),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        filled: true,
        fillColor: Colors.white,
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _field)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
      );

  /// One .lg-line.lg-line3: the name, the count, the price, ✕; the expiry under.
  Widget _lineBox(int i) {
    final l = _lines[i];
    final num = css(16, FontWeight.w400, Colors.black, 24);
    return Container(
      key: Key('lgx-line-$i'),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE5EAF2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(l.name, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(13.6, FontWeight.w700, _text, 20.4)),
              if (l.part) Text('أجزاء', style: css(12, FontWeight.w400, _mute, 18)),
            ]),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 64,
            height: 48,
            child: TextField(key: Key('lgx-qty-$i'), controller: l.qtyText, keyboardType: TextInputType.number, style: num, decoration: _deco('العدد'), onChanged: (v) => setState(() => l.qty = int.tryParse(RegExp(r'^\s*\d+').stringMatch(v)?.trim() ?? '') ?? 0)),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 92,
            height: 48,
            child: TextField(
                key: Key('lgx-cost-$i'),
                controller: l.costText,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: num,
                decoration: _deco(_isX ? 'سعر المناقلة' : 'سعر الشراء'),
                onChanged: (v) => setState(() => l.cost = double.tryParse(v.trim()) ?? 0)),
          ),
          const SizedBox(width: 6),
          Box(
              key: Key('lgx-x-$i'),
              width: 30,
              height: 30,
              radius: 15,
              color: wRedSoft,
              onTap: () => setState(() {
                    final gone = _lines.removeAt(i);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      gone.qtyText.dispose();
                      gone.costText.dispose();
                    });
                  }),
              child: const WebIc('lu_x', size: 14, color: wRed)),
        ]),
        const SizedBox(height: 6),
        // <input type="month" dir="ltr" class="lg-exp">
        Box(
          key: Key('lgx-exp-$i'),
          height: 48,
          radius: 12,
          color: Colors.white,
          border: _field,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          onTap: () async {
            final v = await regPickMonth(context, l.expiry.isNotEmpty ? l.expiry : '${_s.today.year}-${lgPad(_s.today.month)}', noDate: true);
            if (v != null) setState(() => l.expiry = v);
          },
          child: Row(textDirection: TextDirection.ltr, children: [
            Text(monthText(l.expiry), textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, Colors.black, 24)),
            const Spacer(),
            const WebIc('lu_calendar_days', size: 16, color: Colors.black),
          ]),
        ),
      ]),
    );
  }

  /// lgxAddProd: one more of an item already there, else a line at its cost.
  void _addProd(Json p) => setState(() {
        final id = intOf(p['id']);
        // an item with an expired batch: its count and date filled in
        if (!_isX && !_lines.any((l) => l.pid == id) && _expFill(p) > 0) {
          _search.clear();
          return;
        }
        final ex = _lines.where((l) => l.pid == id).firstOrNull;
        if (ex != null) {
          ex.qty += 1;
          ex.qtyText.text = '${ex.qty}';
        } else {
          final dates = getProductExpiryDates(p);
          _lines.add(_XL(pid: id, name: str(p['name']), qty: 1, cost: floatOf(p['costPrice']).toDouble(), expiry: !_isX && dates.isNotEmpty ? dates.first : ''));
        }
        _search.clear();
      });

  /// lgxExpFill: a line of whole packs and one of parts for each expired batch.
  int _expFill(Json p) {
    var n = 0;
    final pid = intOf(p['id']), sc = subCountOf(p);
    bool has(String e, bool part) => _lines.any((l) => l.pid == pid && l.expiry == e && l.part == part);
    for (final b in getBatches(p)) {
      final e = str(b['e']);
      final days = e.isEmpty ? null : expiryDaysOf(e, _s.today);
      if (days == null || days > 0) continue;
      final q = intOf(b['q']), lo = sc > 0 ? intOf(b['l']) : 0, bc = _batchCost(pid, e) ?? floatOf(p['costPrice']).toDouble();
      if (q > 0 && !has(e, false)) {
        _lines.add(_XL(pid: pid, name: str(p['name']), qty: q, cost: bc, expiry: e));
        n++;
      }
      if (lo > 0 && !has(e, true)) {
        _lines.add(_XL(pid: pid, name: str(p['name']), qty: lo, cost: (bc / sc).roundToDouble(), expiry: e, part: true));
        n++;
      }
    }
    return n;
  }

  /// batchCostOf: the cost of the line that brought that date in.
  double? _batchCost(int pid, String e) => batchCostOf(_s.purchases.data?.purchases ?? const <Json>[], pid, e);

  /// lgxScan: the item of the code, with its expired batches.
  Future<void> _scan() async {
    FocusScope.of(context).unfocus();
    final raw = await scanCode(context);
    if (raw == null || !mounted) return;
    final gs1 = parseGS1(raw);
    final hit = _s.barcodes.find(gs1 != null ? str(gs1['gtin']) : cleanBarcode(raw));
    if (hit == null) return webToast(context, 'باركود غير معروف', kind: SheetKind.warning, ms: 2200);
    final p = _s.product(jsStr(hit['id'])) ?? hit;
    if (_lines.any((l) => l.pid == intOf(p['id']))) return webToast(context, 'المادة مضافة مسبقاً', kind: SheetKind.warning, ms: 2200);
    if (_expFill(p) == 0) return webToast(context, 'لا توجد دفعة منتهية لهذه المادة', kind: SheetKind.warning, ms: 2200);
    setState(() {});
    webToast(context, str(p['name']), ms: 2200);
  }

  Widget _results(List<Json> found) => Container(
        key: const Key('lgx-results'),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _line), boxShadow: [cssShadow(const Color(0x2E0F1C38), 0, 10, 24)]),
        clipBehavior: Clip.antiAlias,
        child: found.isEmpty
            ? Padding(padding: const EdgeInsets.all(14), child: Text('لا توجد نتائج', textAlign: TextAlign.center, style: css(14, FontWeight.w700, _mute, 21)))
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final p in found) pickRow(_s, p, 'lgx-found-${p['id']}', 'بالمخزن ${stockLabel(p)}${floatOf(p['costPrice']) > 0 ? ' · شراء ${fmtNum(p['costPrice'])}' : ''}', () => _addProd(p)),
              ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final names = s.purchases.data == null ? const <String>[] : xferPharmacies(s.purchases.data!);
    final q = _search.text.trim();
    final found = q.isEmpty ? const <Json>[] : s.search(q, archived: true).take(6).toList();
    final top = MediaQuery.paddingOf(context).top;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (q.isNotEmpty && !_ctl.isShowing) _ctl.show();
      if (q.isEmpty && _ctl.isShowing) _ctl.hide();
    });
    final searchRow = Row(children: [
      Expanded(
        child: LayoutBuilder(
          builder: (c, box) => OverlayPortal(
            controller: _ctl,
            overlayChildBuilder: (c) => Positioned(
              width: box.maxWidth,
              child: CompositedTransformFollower(link: _link, showWhenUnlinked: false, targetAnchor: Alignment.bottomLeft, followerAnchor: Alignment.topLeft, child: Material(type: MaterialType.transparency, child: underField(_fieldAt ?? context, SingleChildScrollView(child: _results(found))))),
            ),
            child: CompositedTransformTarget(
              key: _fieldKey,
              link: _link,
              child: SizedBox(
                height: 48,
                child: TextField(
                  key: const Key('lgx-search'),
                  scrollPadding: const EdgeInsets.only(bottom: 280),
                  controller: _search,
                  textDirection: bidiDir(_search.text),
                  style: css(14.4, FontWeight.w400, Colors.black, 21.6),
                  decoration: _deco('', size: 14.4).copyWith(
                    hintText: null,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                    label: q.isEmpty
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                            const WebIc('lu_search', size: 14.4, color: Color(0xFF757575)),
                            const SizedBox(width: 4),
                            Text('ابحث عن مادة من المخزن لإضافتها...', style: css(14.4, FontWeight.w400, const Color(0xFF757575), 21.6)),
                          ])
                        : null,
                    floatingLabelBehavior: FloatingLabelBehavior.never,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 8),
      Box(
        key: const Key('lgx-scan'),
        width: 48,
        height: 48,
        radius: 12,
        color: _navy,
        onTap: _scan,
        child: const WebIc('lu_scan_barcode', size: 22, color: Colors.white),
      ),
    ]);
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        // .lg-card: max-height 94vh, laid at the bottom
        padding: EdgeInsets.only(top: top + (MediaQuery.sizeOf(context).height - top) * .06),
        child: Material(
          key: const Key('lgx-sheet'),
          color: Colors.white,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 63,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 17.3, end: 16),
                child: Row(children: [
                  Transform.translate(offset: const Offset(0, -3.1), child: WebIc(_isX ? 'lu_repeat' : (_editing ? 'lu_pencil' : 'lu_trash'), size: 19.2, color: _text)),
                  const SizedBox(width: 3.2),
                  Expanded(child: Text(_isX ? 'مناقلة بين الصيدليات' : (_editing ? 'تعديل سجل منتهي / تالف' : 'تسجيل مادة منتهية / تالفة'), style: css(16, FontWeight.w700, _text, 25.4))),
                  Box(key: const Key('lgx-close'), width: 34, height: 34, radius: 17, color: const Color(0xFFF1F5F9), onTap: () => Navigator.pop(context, false), child: const WebIc('lu_x', size: 18, color: Colors.black)),
                ]),
              ),
            ),
            Flexible(
              child: ListView(key: const Key('lgx-body'), shrinkWrap: true, padding: const EdgeInsets.fromLTRB(14, 12, 14, 12), children: [
                if (_isX) ...[
                _labelled(
                    'الصيدلية',
                    _select(names.isEmpty ? '— أضف صيدلية أولاً —' : _ph, 'lgx-ph', () async {
                      if (names.isEmpty) return;
                      final v = await regChoose(context, [for (final n in names) (n, n)], _ph, 'lgx-ph');
                      if (v != null) setState(() => _ph = v);
                    })),
                const SizedBox(height: 8),
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                      child: _labelled(
                          'الاتجاه',
                          _select(xferDirs.firstWhere((x) => x.$1 == _dir).$2, 'lgx-dir', () async {
                            final v = await regChoose(context, xferDirs, _dir, 'lgx-dir');
                            if (v != null) setState(() => _dir = v);
                          }))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _labelled(
                          'نوع المناقلة',
                          _select(xferModes.firstWhere((x) => x.$1 == _mode).$2, 'lgx-mode', () async {
                            final v = await regChoose(context, xferModes, _mode, 'lgx-mode');
                            if (v != null) setState(() => _mode = v);
                          }))),
                ]),
                const SizedBox(height: 8),
                Row(children: [Expanded(child: _labelled('التاريخ', _dateBox())), const SizedBox(width: 8), const Expanded(child: SizedBox())]),
                ] else
                  // the reason, then the date beside it
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                        child: _labelled(
                            'السبب',
                            _select(_reason, 'lgx-reason', () async {
                              final v = await regChoose(context, [for (final r in {...lgExpReasons, _reason}) (r, r)], _reason, 'lgx-reason');
                              if (v != null) setState(() => _reason = v);
                            }))),
                    const SizedBox(width: 8),
                    Expanded(child: _labelled('التاريخ', _dateBox())),
                  ]),
                const SizedBox(height: 10),
                if (_lines.isEmpty)
                  Padding(padding: const EdgeInsets.all(30), child: Text('ابحث عن مادة لإضافتها.', textAlign: TextAlign.center, style: css(16, FontWeight.w700, _mute, 24)))
                else
                  for (var i = 0; i < _lines.length; i++) ...[if (i > 0) const SizedBox(height: 6), _lineBox(i)],
                const SizedBox(height: 10),
                searchRow,
                const SizedBox(height: 10),
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SizedBox(height: 18.23, child: Text('ملاحظات', style: css(12.16, FontWeight.w800, _slate, 18.23))),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 42,
                    child: TextField(
                      key: const Key('lgx-note'),
                      controller: _note,
                      textDirection: bidiDir(_note.text),
                      style: css(14.72, FontWeight.w400, _navy, 22),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        filled: true,
                        fillColor: Colors.white,
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _line, width: 1.5)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _navy, width: 1.5)),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ]),
                // an edit leaves the stock: the switch shows off and does nothing
                const SizedBox(height: 10),
                GestureDetector(
                  key: const Key('lgx-stock'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _editing ? null : () => setState(() => _stock = !_stock),
                  child: SizedBox(
                    height: 44,
                    child: Row(children: [
                      WebSwitch(on: _stock, onTap: _editing ? () {} : () => setState(() => _stock = !_stock)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_isX ? 'تعديل المخزن (إنقاص عند الإرسال / زيادة عند الاستلام)' : 'إنقاص الكميات من المخزن', style: css(13.12, FontWeight.w700, const Color(0xFF334155), 19.7))),
                    ]),
                  ),
                ),
              ]),
            ),
            Container(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFE5EAF2)))),
              padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
              child: Row(children: [
                Text.rich(TextSpan(children: [const TextSpan(text: 'المبلغ: '), TextSpan(text: fmtNum(_sum), style: const TextStyle(fontWeight: FontWeight.w700)), const TextSpan(text: ' د.ع')]),
                    style: css(16, FontWeight.w400, _text, 24)),
                const Spacer(),
                Box(
                  key: const Key('lgx-save'),
                  height: 48,
                  radius: 12,
                  color: const Color(0xFFF9A825),
                  border: const Color(0xFFF9A825),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  onTap: _save,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const WebIc('lu_save', size: 16.3, color: _navy),
                    const SizedBox(width: 6),
                    Text('حفظ', style: css(13.6, FontWeight.w800, _navy, 20.4)),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  /// A warning with «حسناً» (Swal icon warning).
  Future<void> _warn(String t) => webAlert(context, t);

  /// lgxSave_ for a transfer.
  Future<void> _save() async {
    if (_busy) return;
    _busy = true;
    try {
      final lines = _lines.where((l) => l.qty > 0).toList();
      final date = _date.isEmpty ? _iso(_s.today) : _date;
      if (_isX && _ph.isEmpty) return await _warn('اختر الصيدلية، أو أضف صيدلية جديدة من تبويب المناقلة');
      if (lines.isEmpty) return await _warn('أضف مادة واحدة على الأقل بعدد صحيح');
      final touch = !_editing && _stock;
      if (touch) {
        final why = _s.listEditBlocked;
        if (why != null) return await _warn(why);
        if (!_isX || _dir == 'out') {
          final setup = _s.engine.setupMode;
          final short = [
            for (final l in lines)
              if (_s.product('${l.pid}') case final p? when !(setup && p['counted'] != true) && l.qty > (l.part && subCountOf(p) > 0 ? intOf(p['qty']) * subCountOf(p) + intOf(p['loose']) : intOf(p['qty']))) l.name
          ];
          if (short.isNotEmpty) {
            final ok = await webSheet(context, kind: SheetKind.question, title: 'الكمية أكبر من الموجود في المخزن', text: '${short.join('، ')} — سيصبح رصيدها صفراً. متابعة؟', confirm: 'متابعة', cancel: 'رجوع');
            if (ok != 'ok' || !mounted) return;
          }
        }
      }
      final ev = <String, dynamic>{
        'id': _evId, 'kind': widget.kind, 'date': date,
        'items': [for (final l in lines) {'pid': l.pid, 'name': l.name, 'qty': l.qty, 'cost': tidy(l.cost), 'expiry': l.expiry, if (l.part) 'unit': 'part'}],
        'amount': tidy(_sum), 'note': _note.text.trim(), 'stockApplied': touch, 'createdTs': _s.ledgerNow,
        if (_isX) ...{'pharmacy': _ph, 'dir': _dir, 'mode': _mode} else 'reason': _reason,
      };
      final xl = <XLine>[for (final l in lines) (pid: l.pid, name: l.name, qty: l.qty, cost: l.cost, expiry: l.expiry, part: l.part)];
      final why = await _s.busy(() => _editing ? _s.expEdit(ev) : _s.xferCreate(ev, xl, touch: touch));
      if (!mounted) return;
      // a save that reached the server though its answer did not: it is saved
      if (why != null && why != xferTwice) return await _warn(why);
      webToast(context, 'تم الحفظ', kind: SheetKind.info, ms: 1800);
      Navigator.pop(context, true);
    } finally {
      _busy = false;
    }
  }
}
