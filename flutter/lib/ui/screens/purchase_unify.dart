// «السجلات» → «سجل توحيد الوارد» (unify.js): the items of the incoming lists
// by name and company; some ticked and made one under an item of the stock,
// or a new one; the option «الحالة» in lg_opts (unSt) as the web keeps it.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/js.dart';
import '../../core/ledger_unify.dart';
import '../../core/search.dart';
import '../app_state.dart';
import '../list_edits.dart';
import '../selling.dart' show Refused;
import '../stock_changes.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/tools.dart' show headerTools;
import 'purchase_month.dart';
import 'purchase_return_new.dart' show bidiDir;

const _mute = Color(0xFF5B6B82), _navy = Color(0xFF0F1C38), _ink = Color(0xFF0F172A), _line = Color(0xFFCBD5E1), _field = Color(0xFF718096), _slate = Color(0xFF475569), _grey = Color(0xFF64748B);

/// unSel: the ticked names, kept while the app runs (one set for each
/// signed-in state), as the web's.
final _unSel = Expando<Set<String>>();

class PurchaseUnify extends StatefulWidget {
  const PurchaseUnify({super.key, required this.onBack});
  final VoidCallback onBack;

  @override
  State<PurchaseUnify> createState() => _PurchaseUnifyState();
}

class _PurchaseUnifyState extends State<PurchaseUnify> {
  bool _open = false, _busy = false;
  String _st = 'todo';
  int _limit = 200;
  final _q = TextEditingController();
  Set<String> get _sel => _unSel[AppScope.read(context)] ??= {};
  final _scroll = ScrollController();
  final _slot = GlobalKey(), _stack = GlobalKey();
  double _lift = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_place);
    Future(() async {
      final s = AppScope.read(context);
      Json o = {};
      try {
        o = (jsonDecode(await s.db.getDevice('lg_opts') ?? '{}') as Map).cast<String, dynamic>();
      } catch (_) {}
      if (!mounted) return;
      if (unifyStates.any((t) => t.$1 == o['unSt'])) setState(() => _st = o['unSt']);
    });
  }

  @override
  void dispose() {
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// .un-bar is sticky at the bottom: under the last row when it is in view,
  /// else at the bottom of the page.
  void _place() {
    final slot = _slot.currentContext?.findRenderObject() as RenderBox?, stack = _stack.currentContext?.findRenderObject() as RenderBox?;
    if (slot == null || stack == null || !slot.attached || !stack.attached) return;
    final bottom = slot.localToGlobal(Offset(0, slot.size.height), ancestor: stack).dy;
    final lift = (stack.size.height - bottom).clamp(0.0, double.infinity);
    if ((lift - _lift).abs() > .01) setState(() => _lift = lift);
  }

  String _summary() => [
        unifyStates.firstWhere((t) => t.$1 == _st).$2,
        if (_q.text.isNotEmpty) '«${_q.text}»',
      ].join(' • ');

  Widget _filters() {
    Widget pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);
    return pair(
      regField('الحالة', regSelect(unifyStates.firstWhere((t) => t.$1 == _st).$2, key: const Key('un-st'), onTap: () async {
        final v = await regChoose(context, unifyStates, _st, 'un-st');
        if (v == null || !mounted) return;
        setState(() {
          _st = v;
          _limit = 200;
        });
        lgOptPut(AppScope.read(context).db, {'unSt': v});
      })),
      regField(
        'بحث',
        SizedBox(
          height: 48,
          child: TextField(
            key: const Key('un-q'),
            controller: _q,
            style: css(16, FontWeight.w400, _navy, 24),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'اسم المادة أو الشركة',
              hintStyle: css(16, FontWeight.w400, const Color(0xFF757575), 24),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              filled: true,
              fillColor: Colors.white,
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _field)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
            ),
            onChanged: (_) => setState(() => _limit = 200),
          ),
        ),
      ),
    );
  }

  /// #un-sum: how many want linking or making one, of how many, how many shown.
  Widget _sum(int pend, int all, int shown) {
    final small = 'مادة بحاجة لربط أو توحيد من أصل ${fmtNum(all)} • المعروض ${fmtNum(shown)}';
    return Container(
      key: const Key('un-sum'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('سجل توحيد الوارد', style: css(16, FontWeight.w400, Colors.white, 24)),
        const SizedBox(height: 4),
        LayoutBuilder(builder: (c0, box) {
          final big = Text(fmtNum(pend), style: css(22.4, FontWeight.w700, const Color(0xFFF4B73F), 33.6));
          final smallStyle = css(40 / 3, FontWeight.w400, Colors.white.withValues(alpha: .8), 20);
          double w(String text, TextStyle st) {
            final tp = TextPainter(text: TextSpan(text: text, style: st), textDirection: TextDirection.rtl, maxLines: 1)..layout();
            final out = tp.width;
            tp.dispose();
            return out;
          }

          if (w(fmtNum(pend), css(22.4, FontWeight.w700, Colors.white, 33.6)) + 12 + w(small, smallStyle) <= box.maxWidth) {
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

  /// .bill-actions: «تحديد كل المعروض».
  Widget _actions(List<UnGroup> shown) => Container(
        color: const Color(0xFFE8ECF3),
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Box(
          key: const Key('un-selall'),
          height: 44,
          radius: 12,
          color: Colors.white,
          border: _line,
          onTap: () => setState(() => _sel.addAll([for (final g in shown) g.key])),
          child: Text('تحديد كل المعروض', style: css(12.48, FontWeight.w800, _navy, 18.72)),
        ),
      );

  /// The browser's own checkbox, in the navy of accent-color.
  Widget _check(bool on) => Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(color: on ? _navy : Colors.white, borderRadius: BorderRadius.circular(2), border: on ? null : Border.all(color: const Color(0xFF767676))),
        child: on ? const Center(child: WebIc('lu_check', size: 15, color: Colors.white)) : null,
      );

  Widget _tag(UnGroup g) {
    if (g.state == 'ok') {
      // an inline <em>: «✓» and the item's name, broken over lines (each of
      // the span's 24 px) when it does not fit, 8 px clear at each end
      return Text.rich(
        TextSpan(children: [
          const WidgetSpan(child: SizedBox(width: 8)),
          const WidgetSpan(alignment: PlaceholderAlignment.middle, child: WebIc('lu_check', size: 14.39, color: _ink)),
          TextSpan(text: ' \u2066${str(g.prod?['name'])}\u2069'),
          const WidgetSpan(child: SizedBox(width: 8)),
        ]),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.right,
        style: css(12, FontWeight.w800, _ink, 24),
      );
    }
    final t = switch (g.state) { 'none' => 'بدون ربط', 'multi' => 'مرتبطة بأكثر من مادة', _ => 'ربط جزئي' };
    return Container(
      height: 16,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(color: const Color(0xFFFFEDD5), borderRadius: BorderRadius.circular(10)),
      child: Text(t, style: css(12, FontWeight.w800, const Color(0xFFC2410C), 16)),
    );
  }

  /// .un-row: the box, the name and company (as typed, left to right), the
  /// state; the latest cost and how many lines.
  Widget _row(UnGroup g) {
    final on = _sel.contains(g.key);
    return GestureDetector(
      key: Key('un-row-${g.key}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => on ? _sel.remove(g.key) : _sel.add(g.key)),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
        decoration: BoxDecoration(color: on ? const Color(0xFFEEF3FB) : Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: on ? _navy : const Color(0xFFE5EAF2))),
        child: Row(children: [
          _check(on),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(g.name, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(14.08, FontWeight.w700, _ink, 21.12)),
              const SizedBox(height: 2),
              Text(g.company.isEmpty ? '—' : g.company, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(12, FontWeight.w400, _mute, 18)),
              const SizedBox(height: 2),
              g.state == 'ok' ? _tag(g) : SizedBox(height: 24, child: Align(alignment: AlignmentDirectional.centerStart, child: _tag(g))),
            ]),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(g.lastCost > 0 ? fmtNum(g.lastCost) : '—', style: css(14.08, FontWeight.w700, _ink, 21.12)),
              const SizedBox(height: 2),
              Text('${fmtNum(g.n)} فاتورة', style: css(12, FontWeight.w400, _mute, 18)),
            ]),
          ),
        ]),
      ),
    );
  }

  /// #un-bar: how many ticked, «🧩 توحيد المحدد», «مسح».
  Widget _bar(AppState s, List<UnGroup> all) => Container(
        key: const Key('un-bar'),
        height: 68,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Expanded(child: Text('${fmtNum(_sel.length)} محددة', style: css(16, FontWeight.w700, Colors.white, 24))),
          const SizedBox(width: 8),
          Box(
            key: const Key('un-apply'),
            width: 132.89,
            height: 48,
            radius: 12,
            color: _navy,
            border: _navy,
            onTap: () => _apply(s, all),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const WebIc('lu_puzzle', size: 16.31, color: Colors.white),
              const SizedBox(width: 8.16),
              Text('توحيد المحدد', style: css(13.6, FontWeight.w800, Colors.white, 20.4)),
            ]),
          ),
          const SizedBox(width: 8),
          Box(
            key: const Key('un-clear'),
            width: 63.38,
            height: 48,
            radius: 12,
            color: Colors.white,
            border: _line,
            onTap: () => setState(_sel.clear),
            child: Text('مسح', style: css(13.6, FontWeight.w800, _navy, 20.4)),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data;
    if (d == null) return const SizedBox.shrink();
    final all = unifyRows(d, s.products), pend = all.where((g) => g.state != 'ok').length;
    final shown = unifyShown(all, st: _st, q: _q.text);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final bar = _sel.isNotEmpty;
    if (bar) WidgetsBinding.instance.addPostFrameCallback((_) => _place());
    Widget pad(Widget w) => SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 10), sliver: SliverToBoxAdapter(child: w));
    return Stack(key: _stack, children: [
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          _place();
          return false;
        },
        child: CustomScrollView(key: const Key('un-list'), controller: _scroll, slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 14)),
          pad(regHead('سجل توحيد الوارد', 'توحيد أسماء مواد الوارد وربطها بالمخزن', widget.onBack)),
          const SliverToBoxAdapter(child: SizedBox(height: 10)),
          pad(RegOpts(open: _open, summary: _summary(), onToggle: () => setState(() => _open = !_open), child: _filters())),
          const SliverToBoxAdapter(child: SizedBox(height: 10)),
          pad(_sum(pend, all.length, shown.length)),
          const SliverToBoxAdapter(child: SizedBox(height: 2)),
          // .bill-actions is sticky: it goes up under the strip of tabs until
          // its last few px only are seen
          SliverPersistentHeader(pinned: true, delegate: _Sticky(_actions(shown))),
          const SliverToBoxAdapter(child: SizedBox(height: 10)),
          pad(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (shown.isEmpty)
              Padding(padding: const EdgeInsets.all(30), child: Text('لا توجد مواد بهذه الحالة.', textAlign: TextAlign.center, style: css(16, FontWeight.w700, _mute, 24)))
            else
              for (final (i, g) in shown.take(_limit).indexed) ...[if (i > 0) const SizedBox(height: 6), _row(g)],
            if (shown.length > _limit)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Box(
                  key: const Key('un-more'),
                  height: 44,
                  radius: 12,
                  color: Colors.white,
                  border: _line,
                  onTap: () => setState(() => _limit += 200),
                  child: Text('عرض المزيد (${fmtNum(shown.length - _limit)})', style: css(12.48, FontWeight.w800, _navy, 18.72)),
                ),
              ),
            // where the bar sits once the page's end is in view
            if (bar) ...[const SizedBox(height: 8), SizedBox(key: _slot, height: 68)] else const SizedBox(height: 6),
          ])),
          SliverToBoxAdapter(child: SizedBox(height: 63.8 + bottom)),
        ]),
      ),
      if (bar) Positioned(left: 10, right: 10, bottom: _lift.clamp(63.8 + bottom, double.infinity), child: _bar(s, all)),
    ]);
  }

  // ---- unApply; writes through list_edits.dart ----

  Future<void> _apply(AppState s, List<UnGroup> all) async {
    final sel = [for (final g in all) if (_sel.contains(g.key)) g];
    if (sel.isEmpty || _busy) return;
    final out = await Navigator.push<Object>(
        context, PageRouteBuilder<Object>(pageBuilder: (c, _, _) => _UnifyPage(sel: sel, products: s.products, index: s.indexOf, dispName: s.forms.dispParts, actions: headerTools(c))));
    if (out == null || !mounted) return;
    setState(() => _busy = true);
    try {
      int? pid;
      if (out is Json) {
        pid = intOf(out['id']);
      } else if (out is ({String name, String company})) {
        // a new item of the stock: no quantity and no price yet (its cost
        // comes with the next list)
        final why = s.listEditBlocked;
        if (why != null) {
          await webAlert(context, why);
          return;
        }
        try {
          final done = await s.busy(() => s.saveNewItem(id: s.outbox.serverNow.millisecondsSinceEpoch, item: {
                'name': out.name,
                'brand': out.company,
                'department': 'قسم غير مصنّف',
                'category': 'غير مصنّف',
                'price': 0,
                'pricing': 'manual',
                'incomplete': true,
                'rows': const [],
              }));
          if (!mounted) return;
          if (!done.sent || s.product('${done.id}') == null) {
            await webAlert(context, 'تعذر إنشاء المادة', text: 'حُفظت المادة على الهاتف وتنتظر الإرسال. وحّد بعد وصولها.');
            return;
          }
          pid = done.id;
        } on Refused catch (e) {
          if (mounted) await webAlert(context, 'تعذر إنشاء المادة', text: e.message);
          return;
        }
      }
      if (pid == null) return;
      final target = pid;
      final r = await s.busy(() => s.unifyApply(sel, target));
      if (!mounted) return;
      if (r.why != null) {
        await webAlert(context, 'تعذر التوحيد', text: '${r.why}${r.lists > 0 ? '\nحُفظ التوحيد في ${fmtNum(r.lists)} فاتورة قبل التوقف.' : ''}');
        return;
      }
      setState(_sel.clear);
      final text = '${fmtNum(sel.length)} مادة ← «${r.name.isEmpty ? str(s.product('$target')?['name']) : r.name}» (${fmtNum(r.lists)} فاتورة)'
          '${r.skipped > 0 ? ' — تُرك ${fmtNum(r.skipped)} سطر مرتبط بمادة أخرى أُضيفت كميته لها، لتجنّب خطأ المخزن عند إلغائه. لدمج المادتين استخدم «ضم» من سجل الأدوية.' : ''}';
      await webSheet(context, kind: r.skipped > 0 ? SheetKind.warning : SheetKind.info, title: 'تم التوحيد', text: text, confirm: 'حسناً');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _Sticky extends SliverPersistentHeaderDelegate {
  _Sticky(this.child);
  final Widget child;
  static const _full = 60.0, _hidden = 47.19;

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

/// The «توحيد N مادة» page: an item of the stock ([Json]) or a new name
/// ({name, company}) back.
class _UnifyPage extends StatefulWidget {
  const _UnifyPage({required this.sel, required this.products, required this.index, required this.dispName, required this.actions});
  final List<UnGroup> sel;
  final List<Json> products;
  final SearchIndex Function(Json) index;
  final ({String name, List<String> mid, String brand}) Function(Map p, {bool part}) dispName;
  final List<Widget> actions;

  @override
  State<_UnifyPage> createState() => _UnifyPageState();
}

class _UnifyPageState extends State<_UnifyPage> {
  int _mode = 1;
  String? _pick, _why;
  final _find = TextEditingController();
  late final _name = TextEditingController(text: widget.sel.first.name), _company = TextEditingController(text: widget.sel.first.company);

  @override
  void dispose() {
    _find.dispose();
    _name.dispose();
    _company.dispose();
    super.dispose();
  }

  InputDecoration _deco(String? hint) => InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: css(16, FontWeight.w400, const Color(0xFF757575), 24),
        hintTextDirection: TextDirection.rtl,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        filled: true,
        fillColor: Colors.white,
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
      );

  /// unFind: the eight best items for the words typed.
  List<Json> get _results {
    final qn = normSearch(_find.text);
    if (qn.isEmpty) return const [];
    final toks = qn.split(' ');
    final hits = [
      for (final p in widget.products)
        if (searchScore(widget.index(p), qn, toks) case final sc when sc > 0) (p, sc)
    ];
    final at = List.generate(hits.length, (i) => i)
      ..sort((a, b) {
        final c = hits[b].$2.compareTo(hits[a].$2);
        return c != 0 ? c : a - b;
      });
    return [for (final i in at.take(8)) hits[i].$1];
  }

  void _ok() {
    if (_mode == 2) {
      final n = _name.text.trim();
      if (n.isEmpty) return setState(() => _why = 'اكتب الاسم الموحد');
      Navigator.pop(context, (name: n, company: _company.text.trim()));
      return;
    }
    final p = widget.products.where((x) => jsStr(x['id']) == _pick).firstOrNull;
    if (p == null) return setState(() => _why = 'اختر مادة من المخزن');
    Navigator.pop(context, p);
  }

  /// #unM1 / #unM2 (.un-tab): the chosen one navy.
  Widget _tab(int m, String label) {
    final on = _mode == m;
    return Expanded(
      child: Box(
        key: Key('un-m$m'),
        height: 44,
        radius: 12,
        color: on ? _navy : Colors.white,
        border: on ? _navy : _field,
        onTap: () => setState(() => _mode = m),
        child: Text(label, maxLines: 1, softWrap: false, style: css(13.6, FontWeight.w800, on ? Colors.white : _navy, 20.4)),
      ),
    );
  }

  Widget _radio(bool on) => Container(
        width: 13,
        height: 13,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, border: Border.all(color: on ? const Color(0xFF0075FF) : const Color(0xFF767676), width: on ? 4 : 1)),
      );

  /// A result: the item's full name (dispNameHtml), «|» in grey between the parts.
  Widget _row(Json p) {
    final id = jsStr(p['id']);
    final d = widget.dispName(p, part: false);
    final parts = [d.name, d.mid.join(' '), d.brand].where((x) => x.isNotEmpty).toList();
    final base = css(12.8, FontWeight.w900, _slate, 22.4);
    return GestureDetector(
      key: Key('un-opt-$id'),
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _pick = id),
      child: Container(
        padding: const EdgeInsets.fromLTRB(4, 7, 4, 7),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE5EAF2)))),
        child: Row(children: [
          _radio(_pick == id),
          const SizedBox(width: 8),
          Expanded(
            child: SizedBox(
              height: 22.39,
              child: Text.rich(
                TextSpan(children: [
                  for (var i = 0; i < parts.length; i++) ...[
                    if (i > 0) ...[
                      const TextSpan(text: ' '),
                      TextSpan(text: '|', style: base.copyWith(color: _mute, fontWeight: FontWeight.w700)),
                      const TextSpan(text: ' '),
                    ],
                    TextSpan(text: parts[i]),
                  ]
                ]),
                maxLines: 1,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.right,
                style: base,
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _label(String text) => SizedBox(height: 23.39, child: Text(text, style: css(12.8, FontWeight.w800, _slate, 21)));

  Widget _note(String text) => Text(text, style: css(12.48, FontWeight.w600, _grey, 21.22));

  @override
  Widget build(BuildContext context) {
    final sel = widget.sel;
    final refs = sel.fold<int>(0, (a, g) => a + g.n);
    final names = [for (final g in sel.take(8)) g.name, if (sel.length > 8) '...'].join('\n');
    final res = _results;
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, Key key) =>
        Expanded(child: Box(key: key, height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: 'توحيد ${fmtNum(sel.length)} مادة', titleTop: 57.5, actions: widget.actions, onClose: () => Navigator.pop(context)),
        if (_why != null)
          Container(
            key: const Key('un-why'),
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
            key: const Key('un-body'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 90),
                child: SingleChildScrollView(child: Text(names, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(13.12, FontWeight.w400, _slate, 22.31))),
              ),
              const SizedBox(height: 8),
              Row(children: [_tab(1, 'من المخزن'), const SizedBox(width: 6), _tab(2, 'اسم موحد جديد')]),
              const SizedBox(height: 8),
              if (_mode == 1) ...[
                SizedBox(
                  height: 46,
                  child: TextField(
                    key: const Key('un-find'),
                    controller: _find,
                    textDirection: bidiDir(_find.text),
                    style: css(16, FontWeight.w400, _navy, 24),
                    decoration: _deco('ابحث عن المادة بالمخزن...'),
                    onChanged: (_) => setState(() => _pick = null),
                  ),
                ),
                if (normSearch(_find.text).isNotEmpty)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .34),
                    child: res.isEmpty
                        ? Container(height: 38.97, padding: const EdgeInsets.all(8), alignment: AlignmentDirectional.centerStart, child: Text('لا توجد نتائج', style: css(13.12, FontWeight.w400, _grey, 22.97)))
                        : SingleChildScrollView(key: const Key('un-opts'), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final p in res) _row(p)])),
                  ),
              ] else ...[
                _label('الاسم الموحد'),
                const SizedBox(height: 4),
                SizedBox(height: 46, child: TextField(key: const Key('un-name'), controller: _name, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(16, FontWeight.w400, _navy, 24), decoration: _deco(null))),
                _label('الشركة'),
                const SizedBox(height: 4),
                SizedBox(height: 46, child: TextField(key: const Key('un-company'), controller: _company, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(16, FontWeight.w400, _navy, 24), decoration: _deco(null))),
                const SizedBox(height: 6),
                _note('تُنشأ كمادة جديدة بالمخزن بكمية صفر وبدون سعر بيع.'),
              ],
              const SizedBox(height: 8),
              _note('يُطبَّق على ${fmtNum(refs)} سطراً في فواتير الوارد. أسعار الفواتير لا تتغير.'),
            ]),
          ),
        ),
        Container(
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
          padding: EdgeInsets.fromLTRB(14, 11, 14, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            action('توحيد', wPop, Colors.white, _ok, const Key('un-save')),
            const SizedBox(width: 8),
            action('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context), const Key('un-cancel')),
          ]),
        ),
      ]),
    );
  }
}
