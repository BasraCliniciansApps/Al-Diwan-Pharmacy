// Stock list: card as data.js productCardHtml.
import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/sort.dart';
import '../../core/stock.dart';
import '../app_state.dart';
import '../theme.dart';
import '../web/header.dart';
import '../web/tools.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';
import 'item_sheet.dart';
import '../stock_changes.dart';
import 'scanner.dart';
import 'stock_forms.dart';

class StockScreen extends StatefulWidget {
  const StockScreen({super.key, this.filter = StockFilter.all, this.focusSearch = false});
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
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// A new search or filter starts at the top; data updates keep the position.
  void _change(VoidCallback f) {
    setState(f);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _scan() async {
    final id = await scanProduct(context, offerNew: true);
    if (id != null && mounted) showItemSheet(context, id);
  }

  Future<void> _sortSheet() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (c) {
        Widget row(String key, String title) => InkWell(
              onTap: () => Navigator.pop(c, key),
              child: SizedBox(
                height: 46,
                child: Row(children: [
                  Expanded(child: Text(title, maxLines: 1, style: ts(15, FontWeight.w700, navy))),
                  if (_sort == key && key.isNotEmpty) const Ic('lu_check', color: okGreen),
                ]),
              ),
            );
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .85),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 16, 20, 16), children: [
              Text('ترتيب المواد', style: ts(17, FontWeight.w800, navy)),
              for (final (group, keys) in sortGroups) ...[
                Padding(padding: const EdgeInsets.only(top: 10), child: Text(group, style: ts(12.5, FontWeight.w800, textSub))),
                for (final k in keys) row(k, sorts[k]!.title),
              ],
              if (_sort.isNotEmpty) row('', 'إلغاء الترتيب (الافتراضي)'),
            ]),
          ),
        );
      },
    );
    if (picked == null || !mounted) return;
    AppScope.read(context).setPref('sort', picked);
    _change(() => _sort = picked);
  }

  Widget _square(String icon, String label, VoidCallback onTap, [bool on = false]) => Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 44,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? goldSoft : Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFCBD5E1))),
            child: Ic(icon),
          ),
        ),
      );

  Widget _tab(String label, StockFilter f) {
    final on = _filter == f;
    return Expanded(
      child: GestureDetector(
        onTap: () => _change(() => _filter = f),
        child: Container(
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? navy : Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? navy : border)),
          child: Text(label, maxLines: 1, style: ts(13.5, FontWeight.w800, on ? Colors.white : navy)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final items = s.search(_q.text, filter: _filter, sort: _sort);
    final editor = s.can('stockEdit');
    final kpiLabel = _filter == StockFilter.low ? 'كمية قليلة' : (_filter == StockFilter.expiring ? 'قريب الانتهاء' : null);
    final extent = editor ? 342.0 : 290.0;
    const columns = 2;
    return Scaffold(
      body: Column(children: [
        AppHeader(
          title: 'المخزن',
          icon: 'lu_warehouse',
          // hdtools.js on the stock bar: the bell and «⋯» only
          actions: headerTools(context).where((w) => w is WebHeaderButton && (w.icon == 'hd_bell' || w.icon == 'hd_more')).toList(),
          below: Row(children: [
            Expanded(
              child: AppField(
                key: const Key('search'),
                controller: _q,
                autofocus: widget.focusSearch,
                hint: 'ابحث بالاسم التجاري، المادة الفعالة، أو الاستخدام...',
                onChanged: (_) => _change(() {}),
                prefix: const Padding(padding: EdgeInsets.all(14), child: Ic('lu_search', color: textSub)),
                suffix: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (_q.text.isNotEmpty)
                    GestureDetector(onTap: () => _change(_q.clear), child: const Padding(padding: EdgeInsets.all(8), child: Ic('lu_x', size: 18, color: textSub))),
                  Semantics(
                    button: true,
                    label: 'مسح باركود',
                    child: GestureDetector(
                      onTap: _scan,
                      child: Container(
                        width: 34,
                        height: 34,
                        margin: const EdgeInsetsDirectional.only(end: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: goldSoft, borderRadius: BorderRadius.circular(9)),
                        child: const Ic('barcode_btn'),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 8),
            _square('sort', 'ترتيب المواد', _sortSheet, _sort.isNotEmpty),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Row(children: [
            _tab('كل المواد', StockFilter.all),
            const SizedBox(width: 8),
            _tab('غير متوفر', StockFilter.out),
            if (s.canEditStock) ...[
              const SizedBox(width: 8),
              Expanded(child: ChoiceBox('إضافة صنف', key: const Key('new-item'), on: true, onTap: () => openNewItem(context))),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
          child: SizedBox(
            height: 28,
            child: Row(children: [
              if (kpiLabel == null)
                Expanded(child: Text('كل الأقسام • جميع الأصناف', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, FontWeight.w700, textSub)))
              else ...[
                GestureDetector(
                  onTap: () => _change(() => _filter = StockFilter.all),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(color: goldSoft, borderRadius: BorderRadius.circular(999), border: Border.all(color: gold)),
                    child: Row(children: [Text(kpiLabel, style: ts(13, FontWeight.w800, navy)), const SizedBox(width: 6), const Ic('lu_x', size: 14)]),
                  ),
                ),
                const Spacer(),
              ],
              if (s.ready) Pill('${fmtNum(items.length)} صنف', navy, Colors.white, size: 12.5),
            ]),
          ),
        ),
        Expanded(
          child: !s.ready
              ? _Loading(count: s.engine.loaded, failed: s.engine.errors.isNotEmpty)
              : items.isEmpty
                  ? Center(
                      child: Text(
                          _filter == StockFilter.out ? 'لا توجد نواقص الآن' : (_q.text.trim().isNotEmpty ? 'لا توجد نتائج لـ «${_q.text.trim()}»' : 'لا توجد أصناف هنا بعد'),
                          textAlign: TextAlign.center,
                          style: ts(15, FontWeight.w700, textSub)))
                  : GridView.builder(
                      controller: _scroll,
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, mainAxisExtent: extent, mainAxisSpacing: 12, crossAxisSpacing: 12),
                      itemCount: items.length,
                      itemBuilder: (c, i) => ProductCard(items[i], key: ValueKey(items[i]['id'])),
                    ),
        ),
      ]),
    );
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
  const ProductCard(this.p, {super.key});
  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final badge = s.forms.badge(p);
    final dot = isInStock(p) ? (isLowStock(p, s.lowThreshold) ? amber : okGreen) : danger;
    final (badgeBg, badgeFg) = badgeColors(badge.cls);
    return GestureDetector(
      onTap: () => showItemSheet(context, jsStr(p['id'])),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 140,
            child: Stack(children: [
              Positioned.fill(child: ColoredBox(color: soft, child: Padding(padding: const EdgeInsets.all(12), child: ProductImage(p['img'])))),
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
                child: Text(str(p['name']), maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: ts(14.7, FontWeight.w800, navy, 1.35)),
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
                          child: Text(s.forms.packLine(p), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: ts(12, FontWeight.w700, const Color(0xFF1B2C52), 1.4)),
                        ),
                ),
              ),
              if (s.can('stockEdit')) ...[
                const SizedBox(height: 10),
                // Editing is not part of this version: shown, but disabled.
                Opacity(
                  key: const Key('quickQty'),
                  opacity: .45,
                  child: Row(children: [
                    _qtyButton('−'),
                    Expanded(child: Text(qtyShort(p), textAlign: TextAlign.center, maxLines: 1, style: ts(16.8, FontWeight.w800, navy))),
                    _qtyButton('+'),
                  ]),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _qtyButton(String t) => Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: border)),
        child: Text(t, style: ts(20.8, FontWeight.w800, navy, 1.1)),
      );
}
