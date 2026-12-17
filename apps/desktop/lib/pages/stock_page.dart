import 'dart:async';
import 'dart:io';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'stock_filters.dart';
import 'stock_views.dart';

import '../providers.dart';
import '../ui_bits.dart';

int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

String qtyText(Map<String, dynamic> p) {
  final q = _i(p['qty']), l = _i(p['loose']);
  final st = (p['subType'] ?? '').toString();
  return l > 0 ? '$q + $l ${st.isEmpty ? 'جزء' : st}' : '$q';
}

class StockPage extends ConsumerStatefulWidget {
  const StockPage({super.key, this.tab = 'all', this.query = '', this.openId});
  final String tab, query;
  final int? openId;
  @override
  ConsumerState<StockPage> createState() => _StockPageState();
}

class _StockPageState extends ConsumerState<StockPage> {
  late final TextEditingController _q = TextEditingController(text: widget.query);
  final _focus = FocusNode();
  Timer? _deb;
  late int _tab = widget.tab == 'out' ? 1 : 0;
  List<int> _ids = const [];
  int? _sel;
  int _searchMs = 0;
  CatalogState? _lastSt;
  bool _cards = false;
  StockQuery _qy = const StockQuery();
  StockFacets? _fac;

  @override
  void initState() {
    super.initState();
    _sel = widget.openId;
    SharedPreferences.getInstance().then((p) {
      if (mounted) _qy = _qy.copyWith(sort: p.getString('stock.sort') ?? '');
      if (mounted) _search();
      if (mounted) setState(() => _cards = kFixtureDir != null ? Platform.environment['DIWAN_CARDS'] == '1' : (p.getBool('stock.cards') ?? false));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _search());
    if (kFixtureDir != null && (Platform.environment['DIWAN_DIALOG'] ?? '').isNotEmpty) {
      // وضع التطوير فقط: فتح النافذة تلقائياً لالتقاط لقطة
      Future.delayed(const Duration(seconds: 2), () {
        final st = ref.read(catalogProvider).value;
        if (!mounted || st == null) return;
        final f = Platform.environment['DIWAN_DIALOG'] == 'sort';
        if (f) {
          showSortDialog(context, f: st.engine.facets(const StockQuery()), current: 'alpha', onPick: (_) {});
        } else {
          showFilterDialog(context, engine: st.engine, initial: _qy.copyWith(brands: {'GSK'}), owner: true, onChanged: (_) {});
        }
      });
    }
  }

  @override
  void didUpdateWidget(StockPage old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) {
      _q.text = widget.query;
      _search();
    }
    if (old.openId != widget.openId) _sel = widget.openId;
  }

  @override
  void dispose() {
    _deb?.cancel();
    _q.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _setCards(bool v) async {
    setState(() => _cards = v);
    (await SharedPreferences.getInstance()).setBool('stock.cards', v);
  }

  Future<void> _setSort(String k) async {
    setState(() => _qy = _qy.copyWith(sort: k));
    _search();
    (await SharedPreferences.getInstance()).setString('stock.sort', k);
  }

  void _search() {
    final st = ref.read(catalogProvider).value;
    if (st == null) return;
    final sw = Stopwatch()..start();
    final qy = _qy.copyWith(q: _q.text, tab: _tab == 1 ? 'out' : 'all');
    final ids = st.engine.query(qy);
    _fac ??= st.engine.facets(const StockQuery());
    setState(() {
      _ids = ids;
      _searchMs = sw.elapsedMilliseconds;
      // مسح باركود يطابق مادة واحدة يفتحها مباشرة
      if (ids.length == 1 && RegExp(r'^\d{6,}$').hasMatch(_q.text.trim())) _sel = ids.first;
    });
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(catalogProvider).value;
    if (st == null) return const Center(child: CircularProgressIndicator(color: DiwanColors.gold));
    if (!identical(st, _lastSt)) {
      _lastSt = st;
      _fac = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _search() : null);
    }
    final user = ref.watch(sessionProvider).value;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => _focus.requestFocus()},
      child: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 1050;
        final detail = _sel == null ? null : st.byId[_sel!];
        final list = Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _q,
                  focusNode: _focus,
                  autofocus: true,
                  onChanged: (_) {
                    _deb?.cancel();
                    _deb = Timer(const Duration(milliseconds: 120), _search);
                  },
                  decoration: InputDecoration(
                    hintText: 'بحث بالاسم أو الباركود أو الشركة أو المادة الفعالة   (Ctrl+K)',
                    prefixIcon: const Icon(LucideIcons.search, size: 18),
                    suffixIcon: _q.text.isEmpty ? null : IconButton(icon: const Icon(LucideIcons.x, size: 16), onPressed: () { _q.clear(); _search(); }),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              if (_fac != null) ...[
                DeptDropdown(depts: _fac!.depts, active: _qy.dept, onSelect: (d) { setState(() => _qy = _qy.copyWith(dept: d, cats: {}, depts: {}, brands: {}, forms: {}, inStock: false, noCost: false)); _search(); }),
                const SizedBox(width: 8),
              ],
              IconSquare(icon: LucideIcons.arrowUpDown, tip: 'ترتيب المواد', on: _qy.sort.isNotEmpty, accent: true, onTap: () => showSortDialog(context, f: _fac ?? st.engine.facets(const StockQuery()), current: _qy.sort, onPick: _setSort)),
              const SizedBox(width: 8),
              IconSquare(icon: LucideIcons.listFilter, tip: 'تصفية الأصناف', on: _qy.filterCount > 0, badge: _qy.filterCount, onTap: () => showFilterDialog(context, engine: st.engine, initial: _qy.copyWith(q: _q.text, tab: _tab == 1 ? 'out' : 'all'), owner: user?.isOwner ?? false, onChanged: (n) { setState(() => _qy = n); _search(); })),
              const SizedBox(width: 10),
              ViewToggle(cards: _cards, onChanged: _setCards),
            ]),
          ),
          ActiveFilters(q: _qy, onChanged: (n) { setState(() => _qy = n); _search(); }),
          SizedBox(
            width: 340,
            child: DiwanTabs(labels: const ['الكل', 'غير متوفر'], index: _tab, onChanged: (i) { setState(() { _tab = i; _qy = _qy.copyWith(cats: {}, depts: {}, brands: {}, forms: {}, inStock: false, noCost: false); }); _search(); }),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(children: [
                Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4), decoration: BoxDecoration(color: DiwanColors.navy, borderRadius: BorderRadius.circular(14)), child: Text('${fmtNum(_ids.length)} صنف', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13))),
                const SizedBox(width: 10),
                Text('${_qy.dept ?? 'كل الأقسام'} • ${_tab == 1 ? 'غير متوفر' : 'جميع الأصناف'}   (البحث $_searchMs ملي ثانية)', style: TextStyle(color: context.cTextSub, fontSize: 12.5, fontWeight: FontWeight.w700)),
              ]),
          ),
          const SizedBox(height: 4),
          if (!_cards) _HeaderRow(owner: user?.isOwner ?? false),
          Expanded(
            child: _cards
                ? GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 270, mainAxisExtent: ProductCard.cardHeight, crossAxisSpacing: 14, mainAxisSpacing: 14),
                    itemCount: _ids.length,
                    itemBuilder: (_, i) {
                      final id = _ids[i];
                      final p = st.byId[id];
                      final r = st.rowById[id];
                      if (p == null || r == null) return const SizedBox.shrink();
                      return ProductCard(p: p, r: r, selected: id == _sel, showStepper: user?.can('stockEdit') ?? false, onTap: () => setState(() => _sel = id));
                    },
                  )
                : ListView.builder(
              itemExtent: 46,
              itemCount: _ids.length,
              itemBuilder: (_, i) {
                final id = _ids[i];
                final p = st.byId[id];
                final r = st.rowById[id];
                if (p == null || r == null) return const SizedBox.shrink();
                return _Row(p: p, r: r, selected: id == _sel, onTap: () => setState(() => _sel = id));
              },
            ),
          ),
        ]);
        final panel = detail == null
            ? null
            : Inspector(key: ValueKey(_sel), p: detail, row: st.rowById[_sel!], engine: st.engine, owner: user?.isOwner ?? false, onClose: () => setState(() => _sel = null));
        if (wide) {
          return Row(children: [
            Expanded(child: list),
            if (panel != null) SizedBox(width: 400, child: panel) else if (!_cards) SizedBox(width: 400, child: Center(child: Text('اختر مادة لعرض تفاصيلها', style: TextStyle(color: context.cTextSub)))),
          ]);
        }
        return Stack(children: [
          list,
          if (panel != null) Positioned.fill(child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor, child: panel)),
        ]);
      }),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.owner});
  final bool owner;
  @override
  Widget build(BuildContext context) {
    final t = TextStyle(color: context.cTextSub, fontSize: 12, fontWeight: FontWeight.w700);
    return Container(
      height: 32,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: context.cSurface, border: Border(bottom: BorderSide(color: context.cBorder))),
      child: Row(children: [
        Expanded(flex: 5, child: Text('المادة', style: t)),
        Expanded(flex: 2, child: Text('الكمية', style: t)),
        Expanded(flex: 2, child: Text('السعر', style: t)),
        Expanded(flex: 2, child: Text('أقرب انتهاء', style: t)),
        SizedBox(width: 78, child: Text('الحالة', style: t)),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.p, required this.r, required this.selected, required this.onTap});
  final Map<String, dynamic> p;
  final CatalogRow r;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    Widget chip(String t, Color c) => Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)), child: Text(t, style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w700)));
    final status = r.arch ? chip('مؤرشفة', context.cTextSub) : !r.inStock ? chip('غير متوفر', DiwanColors.danger) : r.expired ? chip('منتهية', DiwanColors.danger) : r.low ? chip('قليلة', DiwanColors.goldDark) : r.m6 ? chip('تنتهي قريباً', DiwanColors.goldDark) : chip('متوفر', DiwanColors.success);
    return InkWell(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: selected ? DiwanColors.goldSoft.withValues(alpha: context.isDark ? 0.15 : 1) : context.cSurface, border: Border(bottom: BorderSide(color: context.cBorder.withValues(alpha: 0.6)))),
        child: Row(children: [
          Expanded(flex: 5, child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(flex: 2, child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text(qtyText(p))))),
          Expanded(flex: 2, child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text(fmtNum(_i(p['price'])))))),
          Expanded(flex: 2, child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text(r.date.isEmpty ? '—' : r.date)))),
          SizedBox(width: 78, child: Align(alignment: Alignment.centerRight, child: status)),
        ]),
      ),
    );
  }
}

/// فاحص المادة: تفاصيل كاملة للقراءة، والكلفة للمالك فقط (التخطيط ثابت).
class Inspector extends StatelessWidget {
  const Inspector({super.key, required this.p, required this.row, required this.engine, required this.owner, required this.onClose});
  final Map<String, dynamic> p;
  final CatalogRow? row;
  final CatalogEngine engine;
  final bool owner;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final id = _i(p['id']);
    final batches = engine.batches(id);
    String s(String k) => (p[k] ?? '').toString();
    Widget kv(String k, String v, {bool ltr = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 110, child: Text(k, style: TextStyle(color: context.cTextSub, fontSize: 13))),
            Expanded(child: ltr ? Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: SelectableText(v.isEmpty ? '—' : v))) : SelectableText(v.isEmpty ? '—' : v)),
          ]),
        );
    final sub = _i(p['subCount']);
    final bcs = (p['barcodes'] is List ? (p['barcodes'] as List).join('  ') : s('barcode'));
    final img = s('img');
    return Container(
      margin: const EdgeInsets.fromLTRB(0, 14, 16, 16),
      decoration: BoxDecoration(color: context.cSurface, borderRadius: BorderRadius.circular(14), border: Border.all(color: context.cBorder)),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
          child: Row(children: [
            Expanded(child: Text('فاحص المادة', style: ruqaa(size: 18, color: context.cTitle))),
            IconButton(onPressed: onClose, icon: const Icon(LucideIcons.x, size: 18)),
          ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14), children: [
            if (img.startsWith('http'))
              Center(child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(img, height: 120, errorBuilder: (_, _, _) => const SizedBox.shrink()))),
            const SizedBox(height: 8),
            Text(row?.name ?? s('name'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const Divider(height: 18),
            kv('السعر', fmtNum(_i(p['price'])), ltr: true),
            if (sub > 1) kv('سعر الجزء', '${fmtNum(_i(p['subPrice']))}  (العبوة = $sub ${s('subType')})', ltr: true),
            kv('الكمية', qtyText(p), ltr: true),
            kv('الحد الأدنى', s('minQty'), ltr: true),
            kv('الجرد', p['counted'] == true ? 'مجرودة' : 'غير مجرودة'),
            if (owner) ...[
              const Divider(height: 18),
              kv('سعر الشراء', fmtNum(_i(p['costPrice'])), ltr: true),
              kv('آخر وارد', s('lastPurchase'), ltr: true),
            ],
            const Divider(height: 18),
            Text('الدفعات وتواريخ الانتهاء', style: TextStyle(color: context.cTextSub, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            if (batches.isEmpty) Text('لا توجد دفعات مسجّلة', style: TextStyle(color: context.cTextSub)) else for (final b in batches) _BatchRow(b: b, subType: s('subType')),
            const Divider(height: 18),
            kv('الباركود', bcs, ltr: true),
            kv('الشركة', s('brand')),
            kv('المادة الفعالة', s('activeIngredient'), ltr: true),
            kv('القسم', s('department')),
            kv('التصنيف', s('category')),
            kv('الشكل الدوائي', s('form')),
            kv('الوصف', s('details')),
          ]),
        ),
      ]),
    );
  }
}

class _BatchRow extends StatelessWidget {
  const _BatchRow({required this.b, required this.subType});
  final Map<String, dynamic> b;
  final String subType;
  @override
  Widget build(BuildContext context) {
    final e = (b['e'] ?? '').toString();
    final q = _i(b['q']), l = _i(b['l']), pr = _i(b['pr']);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: DiwanColors.bg.withValues(alpha: context.isDark ? 0.1 : 1), borderRadius: BorderRadius.circular(10), border: Border.all(color: context.cBorder)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(children: [
          Expanded(child: Text(e.isEmpty ? 'بلا تاريخ' : e, style: const TextStyle(fontWeight: FontWeight.w700))),
          Text(l > 0 ? '$q + $l ${subType.isEmpty ? 'جزء' : subType}' : '$q'),
          if (pr > 0) ...[const SizedBox(width: 14), Text(fmtNum(pr), style: TextStyle(color: context.cTextSub))],
        ]),
      ),
    );
  }
}
