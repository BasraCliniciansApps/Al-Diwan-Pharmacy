// The stock list (data.js renderAll / productCardHtml): the header's «+», the
// search row with its sort and filter buttons, the chips of the filters, the
// grid of cards with their quick −/+ (data.js quickQty).
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/display.dart';
import '../../core/js.dart';
import '../../core/sort.dart';
import '../../core/stock.dart';
import '../../core/stock_filter.dart';
import '../app_state.dart';
import '../stock_changes.dart';
import '../theme.dart';
import '../web/css.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/tools.dart';
import '../widgets/common.dart';
import 'item_actions.dart' show openCountDialog;
import 'item_sheet.dart';
import 'scanner.dart';
import 'stock_forms.dart';
import 'stock_sheets.dart';

const _sub = Color(0xFF5B6578);

/// The phone's Tajawal Latin letters are 0.24 px a letter wider than the
/// browser's (Flutter spaces each letter twice over: -0.12 here): the card's Latin name and pack line take it back, so that a
/// name breaks into lines where the web breaks it.
const _latin = -.12;

class StockScreen extends StatefulWidget {
  const StockScreen({super.key, this.filter = StockFilter.all, this.focusSearch = false});

  /// The home page's tiles open the list on one kind of item (the app's own).
  final StockFilter filter;
  final bool focusSearch;
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  final _q = TextEditingController();
  final _scroll = ScrollController();
  late StockFilter _filter = widget.filter;
  String _sort = '';
  bool _sortLoaded = false;
  final _quick = QuickQty();

  @override
  void initState() {
    super.initState();
    _quick.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sortLoaded) return;
    _sortLoaded = true;
    AppScope.read(context).pref('sort').then((v) {
      if (mounted && v != null && sorts.containsKey(v)) setState(() => _sort = v);
    });
  }

  @override
  void dispose() {
    _quick.dispose();
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// A new search, filter or order starts at the top; data updates keep the place.
  void _change(VoidCallback f) {
    setState(f);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _scan() async {
    final id = await scanProduct(context, offerNew: true);
    if (id != null && mounted) showItemSheet(context, id);
  }

  Future<void> _sortSheet() async {
    final picked = await showSortSheet(context, _sort);
    if (picked == null || !mounted) return;
    AppScope.read(context).setPref('sort', picked);
    _change(() => _sort = picked);
  }

  List<Json> _items(AppState s) {
    final f = s.stockFilters;
    return s.search(_q.text, filter: _filter, sort: _sort, where: f.count == 0 ? null : (p) => f.matches(p, form: s.forms.badge(p).txt, owner: s.isOwner));
  }

  Future<void> _filterSheet() async {
    final s = AppScope.read(context);
    // data.js getBaseFilteredByTab: what the lists count (no archived items)
    final base = s.search('', filter: _filter);
    final dm = <String, int>{}, cm = <String, int>{};
    for (final p in base) {
      for (final k in deptsOf(p)) {
        dm[k] = (dm[k] ?? 0) + 1;
      }
      for (final k in catsOf(p)) {
        cm[k] = (cm[k] ?? 0) + 1;
      }
    }
    await showFilterSheet(
      context,
      FilterSheetData(
        filters: s.stockFilters,
        owner: s.isOwner,
        forms: countsBy(base, (p) => s.forms.badge(p).txt, byCount: true),
        brands: countsBy(base, brandOf),
        tree: taxTree(s.engine.settings, s.products),
        count: (kind, k) => (kind == 'd' ? dm : cm)[k] ?? 0,
        shown: () => _items(s).length,
        changed: () => _change(() {}),
      ),
    );
    if (mounted) setState(() {});
  }

  void _resetFilters() => _change(AppScope.read(context).stockFilters.clear);

  void _add() {
    final s = AppScope.read(context);
    if (!s.canEditStock) {
      webToast(context, 'لا تملك صلاحية إضافة المواد من هذا الهاتف', kind: SheetKind.warning);
      return;
    }
    openNewItem(context);
  }

  /// data.js filter-btn / sort-open-btn: 44×48, gold when on.
  Widget _square(String icon, String label, VoidCallback onTap, {bool on = false, int badge = 0, Key? key}) => SizedBox(
        key: key,
        width: 44,
        height: 48,
        child: Stack(clipBehavior: Clip.none, children: [
          Box(width: 44, height: 48, radius: 12, color: on ? wGold : Colors.white, border: on ? wGold : wSoftLine, label: label, onTap: onTap, child: WebIc(icon, size: 20)),
          if (badge > 0)
            Positioned(
              top: -5,
              right: -5,
              child: Container(
                height: 20,
                constraints: const BoxConstraints(minWidth: 20),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: wNavy, borderRadius: BorderRadius.circular(10)),
                child: Text('$badge', key: const Key('filter-count'), style: css(12, FontWeight.w900, Colors.white, 14)),
              ),
            ),
        ]),
      );

  Widget _searchRow(AppState s) => SizedBox(
        height: 48,
        child: Row(children: [
          Expanded(
            child: AppField(
              key: const Key('search'),
              controller: _q,
              autofocus: widget.focusSearch,
              hint: 'ابحث بالاسم التجاري، المادة الفعالة، أو الاستخدام...',
              onChanged: (_) => _change(() {}),
              prefix: const Padding(padding: EdgeInsets.all(14), child: Ic('lu_search', color: textSub)),
              // the barcode button, then the room of the ✕ that clears (shown with text)
              suffix: Row(mainAxisSize: MainAxisSize.min, children: [
                Semantics(
                  button: true,
                  label: 'مسح باركود',
                  child: GestureDetector(
                    onTap: _scan,
                    child: Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: goldSoft, borderRadius: BorderRadius.circular(8)),
                      child: const Ic('barcode_btn', size: 19.2),
                    ),
                  ),
                ),
                SizedBox(
                  width: 26,
                  child: _q.text.isEmpty
                      ? null
                      : Box(
                          key: const Key('search-clear'),
                          width: 26,
                          height: 26,
                          radius: 13,
                          color: const Color(0xFFC3CAD8),
                          label: 'مسح البحث',
                          onTap: () => _change(_q.clear),
                          child: const WebIc('lu_x', size: 14, color: Colors.white),
                        ),
                ),
                const SizedBox(width: 10),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          _square('st_filter', 'تصفية', _filterSheet, on: s.stockFilters.count > 0, badge: s.stockFilters.count, key: const Key('filter-btn')),
          const SizedBox(width: 8),
          _square('st_sort', 'ترتيب المواد', _sortSheet, on: _sort.isNotEmpty, key: const Key('sort-btn')),
        ]),
      );

  /// data.js renderFilterChips: under the search row, while a chip filter is on.
  Widget _chips(AppState s) {
    final f = s.stockFilters;
    Widget chip(String key, String label, VoidCallback onTap) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 6),
          child: Box(
            key: Key('chip-$key'),
            height: 34,
            radius: 18,
            color: Colors.white.withValues(alpha: .12),
            border: Colors.white.withValues(alpha: .25),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            onTap: () => _change(onTap),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(label, maxLines: 1, style: css(12.48, FontWeight.w700, Colors.white, 14)),
              const SizedBox(width: 6),
              const SizedBox(width: 16.3, child: Opacity(opacity: .8, child: WebIc('lu_x', size: 14.4, color: Colors.white))),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 8, 2, 2),
      child: SizedBox(
        height: 34,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final v in f.brands.toList()) chip('brand-$v', v, () => f.brands.remove(v)),
          for (final v in f.forms.toList()) chip('form-$v', v, () => f.forms.remove(v)),
          if (f.inStock) chip('stock', 'متوفر فقط', () => f.inStock = false),
          if (f.noCost) chip('nocost', 'بلا سعر شراء', () => f.noCost = false),
          Box(
            key: const Key('chip-clear'),
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            onTap: _resetFilters,
            child: Text('مسح الكل', style: css(12.48, FontWeight.w800, wGold, 14)),
          ),
        ]),
      ),
    );
  }

  Widget _empty(AppState s) {
    final raw = _q.text.trim();
    final out = _filter == StockFilter.out && raw.isEmpty;
    final filtered = s.stockFilters.count > 0;
    final text = out
        ? 'لا توجد نواقص الآن'
        : raw.isNotEmpty
            ? 'لا توجد نتائج لـ «$raw»'
            : filtered
                ? 'لا توجد أصناف تطابق الفلاتر المختارة'
                : 'لا توجد أصناف هنا بعد';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 40, 16, 0),
      child: Column(children: [
        SizedBox(height: 57.6, child: Align(alignment: const Alignment(0, -.88), child: out ? Text('🎉', style: ts(32, FontWeight.w400, _sub)) : const WebIc('lu_search', size: 38.4, color: _sub))),
        Padding(padding: const EdgeInsets.only(top: 6), child: Text(text, key: const Key('stock-empty'), textAlign: TextAlign.center, style: css(14.08, FontWeight.w400, _sub, 25.3))),
        if (raw.isNotEmpty || filtered)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: UnconstrainedBox(
              child: Box(
              key: const Key('empty-btn'),
              height: 44,
              radius: 12,
              color: wNavy,
              padding: const EdgeInsets.symmetric(horizontal: 22),
              onTap: raw.isNotEmpty ? () => _change(_q.clear) : _resetFilters,
              child: Text(raw.isNotEmpty ? 'مسح البحث' : 'مسح الفلاتر', style: css(13.3333, FontWeight.w800, Colors.white)),
              ),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final items = s.ready ? _items(s) : const <Json>[];
    final editor = s.can('stockEdit');
    final kpiLabel = switch (_filter) { StockFilter.low => 'كمية قليلة', StockFilter.expiring => 'قريب الانتهاء', StockFilter.out => 'غير متوفر', _ => null };
    final extent = editor ? 341.3 : 287.3;
    final Widget countRow = Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
          child: SizedBox(
            height: 22,
            child: Row(children: [
              if (kpiLabel == null)
                Expanded(child: Text('كل الأقسام • جميع الأصناف', maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13.12, FontWeight.w700, _sub, 19.7)))
              else ...[
                // the home page's tile: one kind of item, ✕ shows them all
                GestureDetector(
                  onTap: () => _change(() => _filter = StockFilter.all),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(color: goldSoft, borderRadius: BorderRadius.circular(999), border: Border.all(color: gold)),
                    child: Row(children: [Text(kpiLabel, style: css(13, FontWeight.w800, navy, 20)), const SizedBox(width: 6), const Ic('lu_x', size: 14)]),
                  ),
                ),
                const Spacer(),
              ],
              if (s.ready)
                Container(
                  key: const Key('count'),
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: wNavy, borderRadius: BorderRadius.circular(999)),
                  child: Text('${fmtNum(items.length)} صنف', style: css(12, FontWeight.w700, Colors.white, 18)),
                ),
            ]),
          ),
        );
    return Scaffold(
      body: Stack(clipBehavior: Clip.none, children: [Column(children: [
        WebHeader(
          title: 'المخزن',
          // the stock bar's title (.stk-pg) has its icon a little further off
          icon: const Padding(padding: EdgeInsetsDirectional.only(end: 3.5), child: Ic('lu_warehouse', size: 20.16, color: titleGrey)),
          brandExtra: 2,
          gap: 4,
          belowSide: 16,
          belowTop: 2,
          belowBottom: 4,
          // the stock bar: the bell, «⋯» and «إضافة صنف»
          actions: [
            ...headerTools(context).where((w) => w is WebHeaderButton && (w.icon == 'hd_bell' || w.icon == 'hd_more')),
            Transform.translate(
              offset: const Offset(0, -2),
              child: Box(
                key: const Key('new-item'),
                width: 38,
                height: 40,
                radius: 12,
                color: Colors.white.withValues(alpha: .08),
                border: Colors.white.withValues(alpha: .14),
                label: 'إضافة صنف',
                onTap: _add,
                child: const WebIc('lu_plus', size: 20, color: Colors.white),
              ),
            ),
          ],
          below: Column(children: [_searchRow(s), if (s.stockFilters.hasChips) _chips(s)]),
        ),
        Expanded(
          child: !s.ready
              ? Column(children: [countRow, Expanded(child: _Loading(count: s.engine.loaded, failed: s.engine.errors.isNotEmpty))])
              : items.isEmpty
                  ? SingleChildScrollView(child: Column(children: [countRow, _empty(s)]))
                  // the line «كل الأقسام • N صنف» scrolls away with the cards (web)
                  : CustomScrollView(
                      controller: _scroll,
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        SliverToBoxAdapter(child: countRow),
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
                          sliver: SliverGrid.builder(
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisExtent: extent, mainAxisSpacing: 12, crossAxisSpacing: 12),
                            itemCount: items.length,
                            itemBuilder: (c, i) => ProductCard(items[i], quick: _quick, key: ValueKey(items[i]['id'])),
                          ),
                        ),
                      ],
                    ),
        ),
      ]),
        // the web's item sheet waits closed under the screen's bottom edge,
        // and its shadow shows over the list's bottom (Saad wants it too,
        // 31/12/2026)
        const _ClosedSheetShadow(),
      ]),
    );
  }
}

/// data.js quickQty + flushQty: each press shows at once; the presses of one
/// item are gathered and saved as one difference 900 ms after the last.
class QuickQty extends ChangeNotifier {
  /// How long after the last press the presses are saved (tests change it).
  static Duration delay = const Duration(milliseconds: 900);

  final _pending = <int, int>{}, _sending = <int, int>{};
  final _timers = <int, Timer>{};
  final _busy = <int>{};
  bool _gone = false;

  /// What the card shows: the stock plus the presses not yet in it.
  int shown(Map p) {
    final id = intOf(p['id']);
    final q = intOf(p['qty']) + (_pending[id] ?? 0) + (_sending[id] ?? 0);
    return q < 0 ? 0 : q;
  }

  void press(BuildContext context, Map p, int delta) {
    final s = AppScope.read(context);
    if (!s.canEditStock) {
      webToast(context, 'لا تملك صلاحية تعديل المخزون من هذا الهاتف', kind: SheetKind.warning);
      return;
    }
    final id = intOf(p['id']);
    final before = shown(p), after = before + delta < 0 ? 0 : before + delta;
    if (after == before) return;
    _pending[id] = (_pending[id] ?? 0) + after - before;
    notifyListeners();
    _timers[id]?.cancel();
    _timers[id] = Timer(delay, () => _flush(context, id));
  }

  Future<void> _flush(BuildContext context, int id) async {
    if (_gone || _busy.contains(id)) return;
    final d = _pending.remove(id) ?? 0;
    if (d == 0) return;
    _busy.add(id);
    _sending[id] = d;
    final s = AppScope.read(context);
    try {
      await s.saveStock(pid: id, type: 'quick', body: {'dq': d}, onQueued: () => _sending.remove(id));
    } on StockRefused catch (e) {
      if (context.mounted) webToast(context, e.message, kind: SheetKind.danger);
    } finally {
      _sending.remove(id);
      _busy.remove(id);
      if (!_gone) notifyListeners();
    }
    // presses made while it was being saved
    if (!_gone && (_pending[id] ?? 0) != 0 && context.mounted) _flush(context, id);
  }

  @override
  void dispose() {
    _gone = true;
    for (final t in _timers.values) {
      t.cancel();
    }
    super.dispose();
  }
}

class _Loading extends StatelessWidget {
  const _Loading({required this.count, required this.failed});
  final int count;
  final bool failed;

  @override
  Widget build(BuildContext context) => Column(children: [
        Text(failed ? 'تعذّر تحميل الأصناف. تحقق من الإنترنت، وستُعاد المحاولة.' : 'جاري تحميل الأصناف... ${count > 0 ? fmtNum(count) : ''}',
            textAlign: TextAlign.center, style: ts(14, FontWeight.w700, textSub)),
        const SizedBox(height: 10),
        Expanded(
          child: GridView.count(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: .65,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (var i = 0; i < 4; i++)
                Container(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: border))),
            ],
          ),
        ),
      ]);
}

class ProductCard extends StatelessWidget {
  const ProductCard(this.p, {super.key, this.quick});
  final Map<String, dynamic> p;

  /// The list's −/+; without it the card shows none.
  final QuickQty? quick;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final badge = s.forms.badge(p);
    final q = quick;
    final shownQty = q == null ? intOf(p['qty']) : q.shown(p);
    final shownItem = {...p, 'qty': shownQty};
    final dot = isInStock(shownItem) ? (isLowStock(shownItem, s.lowThreshold) ? amber : okGreen) : danger;
    final (badgeBg, badgeFg) = badgeColors(badge.cls);
    final retail = hasRetail(p);
    return GestureDetector(
      onTap: () => showItemSheet(context, jsStr(p['id'])),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 140,
            child: Stack(children: [
              Positioned.fill(
                child: ColoredBox(
                  color: soft,
                  // productCardHtml's own picture of a missing image, as big as the box
                  child: Padding(padding: const EdgeInsets.all(12), child: ProductImage(p['img'], blank: const Center(child: WebIc('st_noimg', size: 116, color: Color(0xFF94A3B8))))),
                ),
              ),
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle, boxShadow: const [BoxShadow(color: Colors.white, spreadRadius: 3)]),
                ),
              ),
              if (badge.txt.isNotEmpty)
                Positioned(
                  top: 8,
                  left: 8,
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 130), child: Pill(badge.txt, badgeBg, badgeFg)),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: 18, child: Text(str(p['brand']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, FontWeight.w800, goldDark, 1.4))),
              const SizedBox(height: 3),
              SizedBox(
                height: 40,
                child: Text(str(p['name']), maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: ts(14.72, FontWeight.w800, navy, 1.35).copyWith(letterSpacing: _latin)),
              ),
              const SizedBox(height: 6),
              SizedBox(height: 22, child: Text(truthy(p['price']) ? '${fmtNum(p['price'])} د.ع' : '0 د.ع', key: const Key('price'), maxLines: 1, style: ts(14.4, FontWeight.w800, priceColor, 1.4))),
              const SizedBox(height: 5),
              SizedBox(
                height: 24,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: s.forms.packLine(p).isEmpty
                      ? const SizedBox()
                      : Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0xFFEAEEF6), borderRadius: BorderRadius.circular(7)),
                          child: Text(s.forms.packLine(p), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: ts(12, FontWeight.w700, const Color(0xFF1B2C52), 1.4).copyWith(letterSpacing: _latin)),
                        ),
                ),
              ),
              if (q != null && s.can('stockEdit')) ...[
                const SizedBox(height: 10),
                Row(key: const Key('quickQty'), children: [
                  _qtyButton(context, '−', 'إنقاص الكمية', () => q.press(context, p, -1)),
                  Expanded(
                    child: GestureDetector(
                      key: Key('qs-${p['id']}'),
                      onTap: retail ? () => openCountDialog(context, p) : null,
                      child: Center(
                        child: Stack(clipBehavior: Clip.none, children: [
                          packsLooseText(shownItem, ts(16.8, FontWeight.w900, navy, 1.5), key: const Key('qtyText')),
                          // the web's dotted underline of a count in packs and parts
                          if (retail) const Positioned(left: 0, right: 0, bottom: 7.4, height: 1.6, child: CustomPaint(painter: DotsPainter())),
                        ]),
                      ),
                    ),
                  ),
                  _qtyButton(context, '+', 'زيادة الكمية', () => q.press(context, p, 1)),
                ]),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _qtyButton(BuildContext context, String t, String label, VoidCallback onTap) => Box(
        key: Key('qty${t == '+' ? 'up' : 'down'}-${p['id']}'),
        width: 44,
        height: 44,
        radius: 12,
        color: Colors.white,
        border: border,
        label: label,
        onTap: onTap,
        child: Text(t, style: ts(20.8, FontWeight.w800, navy, 1.1)),
      );
}

/// A dotted line across the box (text-decoration: underline dotted).
class DotsPainter extends CustomPainter {
  const DotsPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = navy;
    final d = size.height;
    for (var x = 0.0; x + d <= size.width; x += d * 2) {
      canvas.drawRect(Rect.fromLTWH(x, 0, d, d), paint);
    }
  }

  @override
  bool shouldRepaint(DotsPainter old) => false;
}


/// The shadow of the web's closed item sheet (`.bottom-sheet`: 0 -12px 36px
/// rgba(10,20,40,.25), at most 650 px wide, 28 px corners), the sheet itself
/// just under the screen's bottom edge.
class _ClosedSheetShadow extends StatelessWidget {
  const _ClosedSheetShadow();

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final sheetW = w < 650 ? w : 650.0;
    return Positioned(
      left: (w - sheetW) / 2,
      width: sheetW,
      bottom: -200,
      height: 200,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: [cssShadow(const Color(0x400A1428), 0, -12, 36)],
          ),
        ),
      ),
    );
  }
}


/// A count in packs and parts (Saad, 31/12/2026: one cannot tell which is
/// which in «3+4»): the packs in [big], the parts beside them smaller and
/// lighter, no words. Left to right, the packs first, as the card's «3+4».
TextSpan packsLoose(Map p, TextStyle big) {
  final q = intOf(p['qty']), l = intOf(p['loose']);
  if (!(hasRetail(p) && l > 0)) return TextSpan(text: '$q', style: big);
  final small = big.copyWith(fontSize: (big.fontSize ?? 14) * .82, fontWeight: FontWeight.w700, color: (big.color ?? navy).withValues(alpha: .7));
  return TextSpan(children: [TextSpan(text: '$q', style: big), TextSpan(text: '+$l', style: small)], style: big);
}

/// The item card's count between − and + (Saad, 31/12/2026): the words kept,
/// «3 عبوة» in [big], «+ 4 جزء» smaller and lighter, as [packsLoose]: the word
/// «جزء» for every item (Saad), not the item's own part name.
TextSpan packsLooseWords(Map p, TextStyle big) {
  final q = intOf(p['qty']), l = intOf(p['loose']);
  if (!(hasRetail(p) && l > 0)) return TextSpan(text: '$q', style: big);
  final small = big.copyWith(fontSize: (big.fontSize ?? 14) * .82, fontWeight: FontWeight.w700, color: (big.color ?? navy).withValues(alpha: .7));
  return TextSpan(children: [TextSpan(text: '$q عبوة', style: big), TextSpan(text: ' + $l جزء', style: small)], style: big);
}

/// [packsLoose] as one piece, left to right, inside Arabic words; [brackets]
/// in the same piece, so the count reads «(3+4)» whatever the line's direction.
Widget packsLooseText(Map p, TextStyle big, {Key? key, TextStyle? brackets}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Text.rich(
        brackets == null ? packsLoose(p, big) : TextSpan(children: [TextSpan(text: '(', style: brackets), packsLoose(p, big), TextSpan(text: ')', style: brackets)]),
        key: key,
        maxLines: 1,
        textAlign: TextAlign.center,
      ),
    );
