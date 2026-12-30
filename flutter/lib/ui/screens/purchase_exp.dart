// «المنتهي والتالف» of the incoming «السجلات» tab: a copy of the web's
// #puPane-exp (ledger3.js lgInitExp, lgExpData, lgRenderExp, lgExpOpen,
// lgDelEvent; ledger4.js lgOptWrap); its sheet is the transfer sheet's other
// kind (purchase_xfer.dart showLgxSheet, lgxOpen('exp')).
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/ledger.dart';
import '../../core/ledger_pay.dart';
import '../../core/ledger_xfer.dart';
import '../app_state.dart';
import '../list_edits.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/header.dart' show WebOrnament;
import '../web/overlays.dart';
import '../web/table.dart';
import 'purchase_bonus.dart' show monthText;
import 'purchase_log.dart' show dmy;
import 'purchase_month.dart';
import 'purchase_returns.dart' show webAsk;
import 'purchase_xfer.dart' show showLgxSheet;

const _mute = Color(0xFF5B6B82), _navy = Color(0xFF0F1C38), _ink = Color(0xFF111111), _field = Color(0xFF718096);
const _red = Color(0xFFB91C1C), _line = Color(0xFFCBD5E1), _slate = Color(0xFF475569), _sub = Color(0xFF5B6578);

class PurchaseExp extends StatefulWidget {
  const PurchaseExp({super.key, required this.onBack});
  final VoidCallback onBack;

  @override
  State<PurchaseExp> createState() => _PurchaseExpState();
}

class _PurchaseExpState extends State<PurchaseExp> {
  bool _open = false, _busy = false;
  String _type = 'month', _month = '', _why = '';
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
        if (payTypes.any((t) => t.$1 == o['lgeType'])) _type = o['lgeType'];
        if (o['lgeMonth'] is String && RegExp(r'^\d{4}-\d{2}$').hasMatch(o['lgeMonth'])) _month = o['lgeMonth'];
        if (o['lgeYear'] is String && RegExp(r'^\d+$').hasMatch(o['lgeYear'])) _year.text = o['lgeYear'];
        // lgOptRestore: a reason only while the list has it
        if (o['lgeWhy'] is String && lgExpReasons.contains(o['lgeWhy'])) _why = o['lgeWhy'];
        _yearWas = _opts();
      });
    });
  }

  @override
  void dispose() {
    _year.dispose();
    super.dispose();
  }

  Json _opts() => {'lgeType': _type, 'lgeMonth': _month, 'lgeYear': _year.text, 'lgeWhy': _why};

  /// lgOptSave: only the choice that changed is kept on this phone.
  void _set(VoidCallback f, [Json? before]) {
    final was = before ?? _opts();
    setState(f);
    final now = _opts();
    lgOptPut(AppScope.read(context).db, {for (final e in now.entries) if (was[e.key] != e.value) e.key: e.value});
  }

  PayRange _range(AppState s) => payRange(_type, month: _month, year: RegExp(r'^\d+$').hasMatch(_year.text.trim()) ? _year.text.trim() : '', now: s.today);

  String get _summary => [
        payTypes.firstWhere((t) => t.$1 == _type).$2,
        if (_type == 'month' && _month.isNotEmpty) _month,
        if (_type == 'year' && _year.text.isNotEmpty) _year.text,
        if (_why.isNotEmpty) _why,
      ].join(' • ');

  // ---- the page ----

  Widget _filters() {
    Widget pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);
    final type = regField('الفترة', regSelect(payTypes.firstWhere((t) => t.$1 == _type).$2, key: const Key('ex-type'), onTap: () async {
      final v = await regChoose(context, payTypes, _type, 'ex-type');
      if (v != null) _set(() => _type = v);
    }));
    final second = switch (_type) {
      'month' => regField('الشهر', regSelect(monthText(_month), key: const Key('ex-month'), icon: 'lu_calendar_days', onTap: () async {
          final v = await regPickMonth(context, _month);
          if (v != null) _set(() => _month = v);
        })),
      'year' => regField(
          'السنة',
          SizedBox(
            height: 48,
            child: TextField(
              key: const Key('ex-year'),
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
    final why = regField('السبب', regSelect(_why.isEmpty ? 'الكل' : _why, key: const Key('ex-why'), onTap: () async {
      final v = await regChoose(context, [('', 'الكل'), for (final r in lgExpReasons) (r, r)], _why, 'ex-why');
      if (v != null) _set(() => _why = v);
    }));
    final cells = [type, if (second != null) second, why];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < cells.length; i += 2) ...[
        if (i > 0) const SizedBox(height: 8),
        pair(cells[i], i + 1 < cells.length ? cells[i + 1] : const SizedBox()),
      ],
    ]);
  }

  /// «＋ تسجيل منتهي / تالف», then Excel and print.
  Widget _actions() {
    final style = css(12.48, FontWeight.w800, Colors.white, 18.7);
    return regActions(context,
        lead: Box(
          key: const Key('ex-new'),
          height: 44,
          radius: 12,
          color: _navy,
          border: _navy,
          onTap: () => showLgxSheet(context, kind: 'exp'),
          // «＋» (a full-width plus): the plain «+» in its 12.5 px
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            SizedBox(width: 12.5, child: Center(child: Text('+', style: style))),
            Text(' تسجيل منتهي / تالف', style: style),
          ]),
        ));
  }

  /// #lge-sum: the loss of the period, its packs and records.
  Widget _sum(ExpData x, PayRange rg) => Container(
        key: const Key('ex-sum'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('خسارة المنتهي والتالف — ${rg.label}', style: css(16, FontWeight.w400, Colors.white, 24)),
          const SizedBox(height: 4),
          // the amount, then <small> pushed to the end: beside it when both fit, else under it
          LayoutBuilder(builder: (c, box) {
            final bigText = '${fmtNum(x.total)} د.ع';
            final big = Text(bigText, style: css(22.4, FontWeight.w700, const Color(0xFFF4B73F), 33.6));
            final smallStyle = css(40 / 3, FontWeight.w400, Colors.white.withValues(alpha: .8), 20);
            final small = '${fmtNum(x.packs)} عبوة • ${x.arr.length} سجل (بسعر الشراء)';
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

  /// One .bill-card: the items, the reason, the line under, the amount, ✏️.
  Widget _card(AppState s, Json e) {
    final n = e['items'] is List ? (e['items'] as List).length : 0;
    final line = [dmy(e['date']), '$n مادة', if (str(e['note']).isNotEmpty) str(e['note'])].join(' • ');
    final id = jsStr(e['id']);
    return Container(
      key: Key('ex-card-$id'),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(const Color(0x140F1C38), 0, 1, 3)]),
      padding: const EdgeInsets.all(10),
      child: Row(children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openOne(s, id),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                // <b dir="ltr">: on a line of its own when too long, from the left
                Text(expTitle(e), textDirection: TextDirection.ltr, textAlign: TextAlign.left, textWidthBasis: TextWidthBasis.parent, style: css(14.72, FontWeight.w700, _ink, 22.1)),
                Container(
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(color: const Color(0xFFFFEDD5), borderRadius: BorderRadius.circular(10)),
                  child: Center(widthFactor: 1, child: Text(str(e['reason']), maxLines: 1, style: css(12, FontWeight.w800, const Color(0xFFC2410C), 18))),
                ),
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
        const SizedBox(width: 16),
        Box(key: Key('ex-edit-$id'), width: 40, height: 40, radius: 10, color: Colors.white, border: _line, label: 'تعديل', onTap: () => _edit(s, id), child: const WebIc('lu_pencil', size: 19.2, color: Colors.black)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data;
    if (d == null) return const SizedBox.shrink();
    final rg = _range(s);
    final x = expData(d, rg, why: _why);
    // the web's page is never shorter than the screen and 6 px (#purchView min-height)
    return LayoutBuilder(
      builder: (c, box) => SingleChildScrollView(
        key: const Key('ex-list'),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight + 27),
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, 14, 10, 63.8 + MediaQuery.paddingOf(context).bottom),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              regHead('المنتهي والتالف', 'خسارة ما لم يُبَع', widget.onBack),
              const SizedBox(height: 10),
              RegOpts(open: _open, summary: _summary, onToggle: () => setState(() => _open = !_open), child: _filters()),
              const SizedBox(height: 10),
              _actions(),
              const SizedBox(height: 10),
              _sum(x, rg),
              if (x.arr.isEmpty)
                Padding(padding: const EdgeInsets.all(30), child: Text('لا توجد مواد منتهية مسجّلة في هذه الفترة.', textAlign: TextAlign.center, style: css(16, FontWeight.w700, _mute, 24)))
              else
                for (final e in x.arr) _card(s, e),
            ]),
          ),
        ),
      ),
    );
  }

  // ---- the actions; writes through list_edits.dart ----

  Future<void> _run(Future<String?> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    final s = AppScope.read(context);
    final why = await s.busy(f);
    if (!mounted) return;
    setState(() => _busy = false);
    if (why != null) await webAlert(context, why);
  }

  Json? _live(AppState s, String id) => s.purchases.data?.ledger.where((x) => jsStr(x['id']) == id && !truthy(x['del'])).firstOrNull;

  /// lgxOpen('exp', {edit}).
  Future<void> _edit(AppState s, String id) async {
    final e = _live(s, id);
    if (e != null) await showLgxSheet(context, kind: 'exp', edit: e);
  }

  /// lgExpOpen, then «تعديل» or lgDelEvent.
  Future<void> _openOne(AppState s, String id) async {
    final what = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (c, _, _) => _ExpSheet(id: id),
    );
    if (what == null || !mounted) return;
    final e = _live(s, id);
    if (e == null) return;
    if (what == 'edit') return _edit(s, id);
    final items = e['items'] is List ? e['items'] as List : const [];
    if (truthy(e['stockApplied']) && items.isNotEmpty) {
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
// lgExpOpen: the record in a popup, «تعديل» and «حذف»

class _ExpSheet extends StatelessWidget {
  const _ExpSheet({required this.id});
  final String id;

  Widget _button(BuildContext c, String label, String icon, String what, {Color bg = Colors.white, Color fg = _navy, Color border = _line}) => Box(
        key: Key('ex-do-$what'),
        height: 48,
        color: bg,
        radius: 12,
        border: border,
        onTap: () => Navigator.pop(c, what),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          WebIc(icon, size: 16.3, color: fg),
          const SizedBox(width: 6),
          Text(label, style: css(13.6, FontWeight.w800, fg, 20.4)),
        ]),
      );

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
            key: const Key('ex-sheet'),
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
                      Padding(padding: const EdgeInsets.fromLTRB(70, 10, 12, 19.8), child: Text('${fmtNum(e['amount'])} د.ع — ${str(e['reason'])}', style: cssRuqaa(19.2, Colors.white, 28.4))),
                      PositionedDirectional(
                        end: 10,
                        top: 14,
                        child: Box(key: const Key('ex-sheet-close'), width: 48, height: 48, onTap: () => Navigator.pop(context), child: Text('×', style: css(40, FontWeight.w400, const Color(0xFFCCCCCC), 46))),
                      ),
                    ]),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 18, 10, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(dmy(e['date']), style: css(13.6, FontWeight.w400, _sub, 23.8)),
                  const SizedBox(height: 14),
                  WebTable(top: 0, [
                    WRow([for (final h in const ['المادة', 'العدد', 'السعر', 'النفاذ']) WCell(h, weight: FontWeight.w700, color: Colors.white, bg: _navy, line: _navy, start: true, pad: const EdgeInsets.symmetric(horizontal: 2, vertical: 7))]),
                    for (final l in items)
                      WRow([
                        for (final (k, t) in [lgxItemName(l), fmtNum(l['qty']), fmtNum(l['cost']), str(l['expiry']).isNotEmpty ? str(l['expiry']) : '—'].indexed)
                          WCell(t, color: _sub, start: k == 0, right: k == 0, dir: k == 0 || k == 3 ? TextDirection.ltr : null, pad: const EdgeInsets.symmetric(horizontal: 3, vertical: 6)),
                      ]),
                  ]),
                  if (str(e['note']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(str(e['note']), style: css(12.8, FontWeight.w400, _slate, 22.4))),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: _button(context, 'تعديل', 'lu_pencil', 'edit')),
                    const SizedBox(width: 6),
                    Expanded(child: _button(context, 'حذف', 'lu_trash', 'delete', bg: const Color(0xFFFFF5F5), fg: _red, border: const Color(0xFFFECACA))),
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
