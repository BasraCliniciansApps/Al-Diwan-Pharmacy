// The stock list's two sheets: «ترتيب المواد» (data.js openSortSheet) and
// «تصفية الأصناف» (data.js renderFilterSheet, with taxfilter.js's tree).
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/sort.dart';
import '../../core/stock_filter.dart';
import '../web/css.dart';

const _line = Color(0xFFDFE4EE);
const _sub = Color(0xFF5B6578);

// ------------------------------------------------------------------ sort

/// The key chosen ('' to cancel the order), or null when closed.
Future<String?> showSortSheet(BuildContext context, String current) => showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x730F1C38),
      transitionDuration: const Duration(milliseconds: 200),
      transitionBuilder: (c, a, _, child) => SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)), child: child),
      pageBuilder: (c, _, _) {
        Widget row(String k, String title, {bool first = false, bool cancel = false}) {
          final on = !cancel && current == k;
          return Box(
            key: Key('sort-$k'),
            height: 50,
            color: on ? const Color(0xFFFFF8E1) : null,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            onTap: () => Navigator.pop(c, k),
            child: DecoratedBox(
              decoration: BoxDecoration(border: first ? null : const Border(top: BorderSide(color: Color(0xFFEEF2F7)))),
              child: Row(mainAxisAlignment: cancel ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween, children: [
                Text(title, maxLines: 1, style: css(15.2, on ? FontWeight.w800 : FontWeight.w700, cancel ? wRed : wNavy, 22.8)),
                if (on) const WebIc('st_check', size: 20),
              ]),
            ),
          );
        }

        Widget card(List<Widget> rows) => Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(const Color(0x0F0F1C38), 0, 1, 3)]),
              child: Column(children: rows),
            );
        final bottom = MediaQuery.paddingOf(c).bottom;
        return Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              key: const Key('sort-sheet'),
              width: double.infinity,
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .82),
              padding: EdgeInsets.only(bottom: bottom),
              decoration: const BoxDecoration(color: Color(0xFFEEF2F7), borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 42, height: 2.8, margin: const EdgeInsets.only(top: 8), decoration: BoxDecoration(color: wSoftLine, borderRadius: BorderRadius.circular(2))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text('ترتيب المواد', style: css(16.8, FontWeight.w700, wNavy, 25.2)),
                    Box(key: const Key('sort-x'), width: 44, height: 44, color: Colors.white, radius: 10, label: 'إغلاق', onTap: () => Navigator.pop(c), child: const WebIc('lu_x', size: 19.2, color: wSec)),
                  ]),
                ),
                Flexible(
                  child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
                    for (final (group, keys) in sortGroups) ...[
                      Padding(padding: const EdgeInsets.fromLTRB(6, 12, 6, 6), child: SizedBox(height: 18.72, child: Text(group, style: css(12.48, FontWeight.w800, const Color(0xFF5B6B82), 18.72)))),
                      card([for (var i = 0; i < keys.length; i++) row(keys[i], sorts[keys[i]]!.title, first: i == 0)]),
                    ],
                    if (current.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: card([row('', 'إلغاء الترتيب (الافتراضي)', first: true, cancel: true)])),
                  ]),
                ),
              ]),
            ),
          ),
        );
      },
    );

// ------------------------------------------------------------------ filter

/// What the filter sheet shows and changes. [changed] redraws the list behind
/// it as each choice is made (the web's renderAll); [shown] counts the items
/// the filters leave.
class FilterSheetData {
  FilterSheetData({required this.filters, required this.owner, required this.forms, required this.brands, required this.tree, required this.count, required this.shown, required this.changed});
  final StockFilters filters;
  final bool owner;
  final List<(String, int)> forms, brands;
  final List<TaxDept> tree;
  final int Function(String kind, String key) count;
  final int Function() shown;
  final VoidCallback changed;
}

Future<void> showFilterSheet(BuildContext context, FilterSheetData d) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x8C0A1428),
      transitionDuration: const Duration(milliseconds: 250),
      transitionBuilder: (c, a, _, child) => BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 3 * a.value, sigmaY: 3 * a.value),
        child: SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)), child: child),
      ),
      pageBuilder: (c, _, _) => _FilterSheet(d),
    );

class _FilterSheet extends StatefulWidget {
  const _FilterSheet(this.d);
  final FilterSheetData d;
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  String _open = '';
  final _q = {'form': TextEditingController(), 'brand': TextEditingController(), 'tree': TextEditingController()};
  final _treeOpen = <String>{};

  StockFilters get f => widget.d.filters;

  @override
  void dispose() {
    for (final c in _q.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _change(VoidCallback fn) {
    setState(fn);
    widget.d.changed();
  }

  void _toggleDd(String k) => setState(() {
        _open = _open == k ? '' : k;
        _q[k]?.clear();
      });

  Widget _switch(String key, String label, bool on, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Box(
          key: Key(key),
          height: 48,
          radius: 14,
          border: _line,
          padding: const EdgeInsets.symmetric(horizontal: 15),
          onTap: onTap,
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(label, style: css(13.3333, FontWeight.w800, wNavy, 17)),
            _Toggle(on),
          ]),
        ),
      );

  Widget _section(String kind, String title, String summary, bool has, Widget Function() panel) {
    final open = _open == kind;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        padding: const EdgeInsets.only(top: 12),
        decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(16), border: Border.all(color: _line)),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: open ? wNavy : _line)),
          child: Column(children: [
            Box(
              key: Key('dd-$kind'),
              height: 50,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              onTap: () => _toggleDd(kind),
              child: Row(children: [
                Text(title, style: css(14.4, FontWeight.w800, wNavy, 17)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.left, style: css(13.12, has ? FontWeight.w800 : FontWeight.w400, has ? wNavy : _sub, 16)),
                ),
                const SizedBox(width: 10),
                SizedBox(width: 15.4, child: RotatedBox(quarterTurns: open ? 2 : 0, child: const WebIc('lu_chevron_down', size: 13.3))),
              ]),
            ),
            if (open)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                decoration: const BoxDecoration(color: Color(0xFFF7F9FC), border: Border(top: BorderSide(color: _line))),
                child: panel(),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _search(String kind, String hint, {double height = 42, Color fill = Colors.white, double radius = 12, Color border = wSoftLine, double width = 1.5}) => SizedBox(
        height: height,
        child: TextField(
          key: Key('dd-q-$kind'),
          controller: _q[kind],
          onChanged: (_) => setState(() {}),
          style: css(16, FontWeight.w400, wNavy),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: css(16, FontWeight.w400, const Color(0xFF94A3B8)),
            filled: true,
            fillColor: fill,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: BorderSide(color: border, width: width)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: BorderSide(color: border, width: width)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: BorderSide(color: wNavy, width: width)),
          ),
        ),
      );

  Widget _list(String kind, List<(String, int)> items, Set<String> set) {
    final q = _q[kind]!.text.trim().toLowerCase();
    final shown = q.isEmpty ? items : items.where((x) => x.$1.toLowerCase().contains(q)).toList();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (items.length > 8) Padding(padding: const EdgeInsets.only(bottom: 8), child: _search(kind, 'ابحث...')),
      ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 240),
        child: shown.isEmpty
            ? Padding(padding: const EdgeInsets.all(12), child: Text('لا نتائج', textAlign: TextAlign.center, style: css(13.12, FontWeight.w400, _sub)))
            : ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
                for (final (name, n) in shown)
                  Box(
                    key: Key('dd-row-$kind-$name'),
                    height: 44,
                    radius: 10,
                    color: set.contains(name) ? const Color(0x2EF4B73F) : null,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    onTap: () => _change(() => set.contains(name) ? set.remove(name) : set.add(name)),
                    child: Row(children: [
                      _Check(set.contains(name)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: kind == 'brand' ? TextDirection.ltr : null,
                            textAlign: kind == 'brand' ? TextAlign.left : TextAlign.right,
                            style: css(14.08, FontWeight.w700, wNavy, 21.12)),
                      ),
                      const SizedBox(width: 10),
                      Text('$n', style: css(12, FontWeight.w900, _sub, 18)),
                    ]),
                  ),
              ]),
      ),
    ]);
  }

  Widget _tree() {
    final q = taxNorm(_q['tree']!.text.trim());
    final rows = <Widget>[];
    for (final dd in widget.d.tree) {
      final dm = q.isNotEmpty && taxNorm(dd.n).contains(q);
      final cats = q.isNotEmpty && !dm ? dd.cats.where((c) => taxNorm(c).contains(q)).toList() : dd.cats;
      if (q.isNotEmpty && !dm && cats.isEmpty) continue;
      final op = q.isNotEmpty || _treeOpen.contains(dd.k);
      final st = f.deptState(dd);
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 4));
      rows.add(Container(
        key: Key('tf-d-${dd.k}'),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          _TfBox(st, key: Key('tf-ck-${dd.k}'), onTap: () => _change(() => f.tapDept(dd))),
          const SizedBox(width: 9),
          Expanded(
            child: Box(
              alignment: AlignmentDirectional.centerStart,
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
              onTap: () => setState(() => _treeOpen.contains(dd.k) ? _treeOpen.remove(dd.k) : _treeOpen.add(dd.k)),
              child: Row(children: [
                Expanded(child: Text(dd.n, style: css(13.3333, FontWeight.w400, wNavy, 17))),
                const SizedBox(width: 8),
                Text(fmtNum(widget.d.count('d', dd.k)), style: css(12, FontWeight.w700, const Color(0xFF64748B), 14)),
                if (dd.cats.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  RotatedBox(quarterTurns: op ? 3 : 0, child: const WebIc('lu_chevron_left', size: 16)),
                ],
              ]),
            ),
          ),
        ]),
      ));
      if (op && cats.isNotEmpty) {
        rows.add(const SizedBox(height: 4));
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(0, 2, 22, 4),
          child: Column(children: [
            for (final c in cats)
              Box(
                key: Key('tf-c-$c'),
                padding: const EdgeInsets.all(6),
                radius: 12,
                onTap: () => _change(() => f.tapCat(dd, c)),
                child: Row(children: [
                  _TfBox(f.catOn(dd, c) ? 'on' : ''),
                  const SizedBox(width: 9),
                  Expanded(child: Text(c, style: css(13.3333, FontWeight.w400, wNavy, 17))),
                  Text(fmtNum(widget.d.count('c', c)), style: css(12, FontWeight.w700, const Color(0xFF64748B), 14)),
                ]),
              ),
          ]),
        ));
      }
    }
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: wLine), boxShadow: [cssShadow(const Color(0x38080E1E), 0, 14, 36)]),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _search('tree', 'ابحث عن قسم أو تصنيف', fill: const Color(0xFFF8FAFC), border: wSoftLine, width: 1),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .46),
          child: rows.isEmpty
              ? Padding(padding: const EdgeInsets.all(14), child: Text('لا توجد نتائج', style: css(12.8, FontWeight.w400, const Color(0xFF64748B))))
              : SingleChildScrollView(child: Column(children: rows)),
        ),
      ]),
    );
  }

  String _summary(Set<String> set) => set.isEmpty ? 'الكل' : (set.length == 1 ? set.first : '${set.length} مختارة');

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final n = f.count;
    final treeN = f.depts.length + f.cats.length;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          key: const Key('filter-sheet'),
          width: double.infinity,
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .86),
          padding: const EdgeInsets.only(top: 12),
          decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 44, height: 5, margin: const EdgeInsets.only(bottom: 8), decoration: BoxDecoration(color: const Color(0xFFCDD4E2), borderRadius: BorderRadius.circular(10))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Padding(padding: const EdgeInsets.only(bottom: 9.4 - 8), child: Text('تصفية الأصناف', style: cssRuqaa(16.8, wNavy, 25.2).copyWith(fontWeight: FontWeight.w700))),
                Box(key: const Key('filter-x'), width: 44, height: 44, color: const Color(0xFFF1F4F9), radius: 12, label: 'إغلاق', onTap: () => Navigator.pop(context), child: const WebIc('lu_x', size: 19.2)),
              ]),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _switch('fs-instock', 'المتوفر فقط', f.inStock, () => _change(() => f.inStock = !f.inStock)),
                  if (d.owner) _switch('fs-nocost', 'بلا سعر شراء', f.noCost, () => _change(() => f.noCost = !f.noCost)),
                  if (d.forms.isNotEmpty) _section('form', 'الشكل الدوائي', _summary(f.forms), f.forms.isNotEmpty, () => _list('form', d.forms, f.forms)),
                  _section('tree', 'الأقسام والتصنيفات', treeN > 0 ? '$treeN مختارة' : 'الكل', treeN > 0, _tree),
                  if (d.brands.isNotEmpty) _section('brand', 'الشركة', _summary(f.brands), f.brands.isNotEmpty, () => _list('brand', d.brands, f.brands)),
                ]),
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottom),
              decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: _line))),
              child: Row(children: [
                Opacity(
                  opacity: n > 0 ? 1 : .45,
                  child: Box(
                    key: const Key('fs-clear'),
                    height: 48,
                    radius: 12,
                    border: _line,
                    color: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 17),
                    onTap: n > 0 ? () => _change(f.clear) : null,
                    child: Text('مسح الكل', style: css(14.08, FontWeight.w700, wNavy)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Box(
                    key: const Key('fs-apply'),
                    height: 48,
                    radius: 12,
                    color: wNavy,
                    border: wNavy,
                    onTap: () => Navigator.pop(context),
                    child: Text('عرض ${d.shown()} صنف', style: css(14.08, FontWeight.w700, Colors.white)),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// .fs-switch i: 44×26, the knob on the right when off.
class _Toggle extends StatelessWidget {
  const _Toggle(this.on);
  final bool on;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 44,
        height: 26,
        padding: const EdgeInsets.all(3),
        alignment: on ? Alignment.centerLeft : Alignment.centerRight,
        decoration: BoxDecoration(color: on ? const Color(0xFF16A34A) : wSoftLine, borderRadius: BorderRadius.circular(13)),
        child: Container(width: 20, height: 20, decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [cssShadow(const Color(0x4D000000), 0, 1, 3)])),
      );
}

/// The list's checkbox (accent navy), 18×18.
class _Check extends StatelessWidget {
  const _Check(this.on);
  final bool on;
  @override
  Widget build(BuildContext context) => Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(color: on ? wNavy : Colors.white, borderRadius: BorderRadius.circular(3), border: Border.all(color: on ? wNavy : const Color(0xFF767676), width: 1)),
        child: on ? const WebIc('lu_check', size: 14, color: Colors.white) : null,
      );
}

/// taxfilter.js .tf-ck: 26×26; 'on' ✓, 'part' −.
class _TfBox extends StatelessWidget {
  const _TfBox(this.state, {super.key, this.onTap});
  final String state;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final on = state == 'on', part = state == 'part';
    return Box(
      width: 26,
      height: 26,
      radius: 8,
      borderWidth: 2,
      color: on ? const Color(0xFF0F766E) : (part ? const Color(0xFF99D3CB) : Colors.white),
      border: on || part ? const Color(0xFF0F766E) : const Color(0xFF94A3B8),
      label: onTap == null ? null : 'تحديد القسم',
      onTap: onTap,
      child: on ? Text('✓', style: css(15.2, FontWeight.w900, Colors.white, 15.2)) : (part ? Text('−', style: css(15.2, FontWeight.w900, const Color(0xFF0F766E), 15.2)) : null),
    );
  }
}
