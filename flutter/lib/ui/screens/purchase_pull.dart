// «حركات المواد» (admin.html #puPane-pull, pullrep.js): the company, the year
// and the items, then their report. The app's own: the name of the tab, and a
// search by name or barcode that opens one item's report at once.
import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/pulls.dart';
import '../../core/purchases.dart';
import '../app_state.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/switch.dart';
import 'purchase_entry.dart' show pickRow;
import 'purchase_log.dart' show dmy;
import 'purchase_month.dart' show regChoose, regSelect;
import 'purchase_return_new.dart' show bidiDir;
import 'scanner.dart' show scanProduct;

const _navy = wNavy, _mute = wMute, _line = wSoftLine, _control = Color(0xFF64748B), _ink = Color(0xFF111111);

class PurchasePulls extends StatefulWidget {
  const PurchasePulls({super.key});
  @override
  State<PurchasePulls> createState() => _PurchasePullsState();
}

class _PurchasePullsState extends State<PurchasePulls> {
  final _find = TextEditingController();
  String _brand = '';
  String? _year;
  Set<int> _sel = {};
  bool _open = false;

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  Map<int, Json> _byId(AppState s) => {for (final p in s.products) intOf(p['id']): p};

  /// The web's: this year when the lists have it, else the latest; '' is all.
  String _yearOf(AppState s, PurData d) {
    final years = pullYears(d);
    final y = _year;
    if (y != null && (y.isEmpty || years.contains(y))) return y;
    final now = '${s.today.year}';
    return years.contains(now) ? now : (years.firstOrNull ?? '');
  }

  void _report(AppState s, PurData d, Set<int> sel, String year, String brand) {
    final rows = pullRows(d, _byId(s), sel, year, s.forms.dispName);
    if (rows.isEmpty) {
      webAlert(context, 'لا توجد مشتريات لهذه المواد في الفترة المحددة', info: true);
      return;
    }
    Navigator.push<void>(context, PageRouteBuilder<void>(pageBuilder: (c, _, _) => PullReport(rows: rows, brand: brand, year: year, today: s.today)));
  }

  /// The app's own: one item, from the search or the camera. A year without it
  /// gives all the time.
  void _show(AppState s, PurData d, int pid) {
    final p = _byId(s)[pid];
    if (p == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    // never bought: said so, and the form stays as it was
    if (pullRows(d, _byId(s), {pid}, '', s.forms.dispName).isEmpty) {
      webAlert(context, 'لا توجد مشتريات لهذه المادة', info: true);
      return;
    }
    var year = _yearOf(s, d);
    if (pullRows(d, _byId(s), {pid}, year, s.forms.dispName).isEmpty) year = '';
    final brand = str(p['brand']).trim();
    setState(() {
      _find.clear();
      // without a company the form has no list to hold the item
      _brand = pullBrands(d, _byId(s)).contains(brand) ? brand : '';
      _sel = _brand.isEmpty ? {} : {pid};
      _open = false;
      _year = year;
    });
    _report(s, d, {pid}, year, brand);
  }

  Future<void> _scan(AppState s) async {
    final id = await scanProduct(context);
    // the lists as they are now: they may have been read while the camera was open
    final d = s.purchases.data;
    if (id != null && d != null && mounted) _show(s, d, intOf(id));
  }

  /// A typed barcode is that item or none, never a near number.
  List<Json> _found(AppState s) {
    final q = _find.text.trim();
    if (RegExp(r'^\d{6,}$').hasMatch(q)) {
      final hit = s.barcodes.find(q);
      return hit == null ? const [] : [hit];
    }
    return s.search(q, archived: true).take(6).toList();
  }

  Widget _results(AppState s, PurData d) {
    final found = _found(s);
    return Container(
      constraints: const BoxConstraints(maxHeight: 280),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _line), boxShadow: const [BoxShadow(color: Color(0x330F1C38), blurRadius: 28, offset: Offset(0, 10))]),
      child: Material(
        type: MaterialType.transparency,
        child: found.isEmpty
            ? Padding(padding: const EdgeInsets.all(14), child: Text('لا توجد نتائج', textAlign: TextAlign.center, style: css(14, FontWeight.w700, _mute, 20.4)))
            : ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [for (final p in found) pickRow(s, p, 'pl-found-${jsStr(p['id'])}', '', () => _show(s, d, intOf(p['id'])))]),
      ),
    );
  }

  Widget _search(AppState s, PurData d) {
    OutlineInputBorder border(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: 1.5));
    return SizedBox(
      height: 48,
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: TextField(
            key: const Key('pl-find'),
            controller: _find,
            textDirection: bidiDir(_find.text),
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.center,
            style: css(16, FontWeight.w400, _ink),
            onChanged: (_) => setState(() {}),
            // a hand reader types the code and presses Enter
            onSubmitted: (_) {
              final found = _found(s);
              if (found.length == 1) _show(s, d, intOf(found.first['id']));
            },
            decoration: InputDecoration(
              hintText: 'ابحث عن مادة بالاسم أو الباركود...',
              hintStyle: css(14, FontWeight.w400, const Color(0xFF757575)),
              filled: true,
              fillColor: Colors.white,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              enabledBorder: border(_line),
              focusedBorder: border(_navy),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Box(key: const Key('pl-scan'), width: 48, height: 48, color: _navy, radius: 12, label: 'مسح باركود', onTap: () => _scan(s), child: const WebIc('lu_scan_barcode', size: 22, color: Colors.white)),
      ]),
    );
  }

  /// The filter labels, where the web draws them.
  Widget _label(String text, Color color) => SizedBox(height: 18, child: Text(text, style: css(12, FontWeight.w700, color, 18)));

  Widget _field(String label, Widget control) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_label(label, _mute), const SizedBox(height: 4), control]);

  Widget _inset(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: child);

  /// .pl-box: the items button and, opened, their switches.
  List<Widget> _items(List<({int pid, String name})> items) {
    final n = items.where((x) => _sel.contains(x.pid)).length;
    final none = _brand.isEmpty;
    Widget op(String label, String key, Set<int> to) => Expanded(
          child: Box(key: Key(key), height: 44, radius: 12, color: const Color(0xFFF8FAFC), border: _control, onTap: () => setState(() => _sel = to), child: Text(label, style: css(12, FontWeight.w700, _ink, 18))),
        );
    return [
      _label('المواد', const Color(0xFF475569)),
      const SizedBox(height: 4),
      Box(
        key: const Key('pl-items'),
        height: 48,
        radius: 12,
        color: none ? const Color(0xFFE2E8F0) : Colors.white,
        border: _control,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        onTap: none ? null : () => setState(() => _open = !_open),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(none ? 'اختر الشركة أولاً' : (n == items.length ? 'كل المواد (${fmtNum(n)})' : '${fmtNum(n)} من ${fmtNum(items.length)} مواد'), style: css(13.6, FontWeight.w700, none ? _control : _ink, 20.4)),
        ),
      ),
      if (_open && !none) ...[
        const SizedBox(height: 4),
        Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .4),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _control)),
          child: ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0)))),
              child: Row(children: [op('تحديد الكل', 'pl-all', {for (final x in items) x.pid}), const SizedBox(width: 4), op('إلغاء التحديد', 'pl-none', <int>{})]),
            ),
            for (final x in items)
              GestureDetector(
                key: Key('pl-item-${x.pid}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _sel = _sel.contains(x.pid) ? ({..._sel}..remove(x.pid)) : {..._sel, x.pid}),
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0)))),
                  child: Row(children: [
                    IgnorePointer(child: WebSwitch(on: _sel.contains(x.pid), onTap: () {})),
                    const SizedBox(width: 10),
                    Expanded(child: Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14, FontWeight.w400, _ink, 20.4))),
                  ]),
                ),
              ),
          ]),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data!;
    final byId = _byId(s);
    final brands = pullBrands(d, byId);
    // pullInit: a company gone from the lists takes its chosen items with it
    if (_brand.isNotEmpty && !brands.contains(_brand)) {
      _brand = '';
      _sel = {};
    }
    final brand = _brand;
    final items = pullItems(d, byId, brand, s.forms.dispName);
    final year = _yearOf(s, d);
    final rows = pullRows(d, byId, _sel, year, s.forms.dispName);
    final sum = brand.isEmpty && _sel.isEmpty
        ? 'اختر الشركة والمواد والسنة ثم اضغط «عرض التقرير».'
        : (rows.isEmpty ? 'لا توجد مشتريات لهذه المواد في الفترة المحددة.' : '${fmtNum(rows.length)} سطر شراء · إجمالي الكمية ${fmtNum(rows.fold<int>(0, (t, x) => t + x.qty))}');
    return ListView(
      key: const Key('pl-list'),
      padding: EdgeInsets.fromLTRB(10, 10, 10, 55.9 + MediaQuery.paddingOf(context).bottom),
      children: [
        _search(s, d),
        if (_find.text.trim().isNotEmpty) ...[const SizedBox(height: 6), _results(s, d)],
        const SizedBox(height: 10),
        // .lg-filters and .pl-box stand 2 px in from the page
        _inset(Row(children: [
          Expanded(
            child: _field('الشركة', regSelect(brand.isEmpty ? '— اختر الشركة —' : brand, key: const Key('pl-brand'), onTap: () async {
              final v = await regChoose(context, [('', '— اختر الشركة —'), for (final b in brands) (b, b)], brand, 'pl-brand');
              if (v != null) {
                setState(() {
                  _brand = v;
                  _sel = {for (final x in pullItems(d, byId, v, s.forms.dispName)) x.pid};
                  _open = false;
                });
              }
            })),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _field('السنة', regSelect(year.isEmpty ? 'كل المدة' : year, key: const Key('pl-year'), onTap: () async {
              final v = await regChoose(context, [('', 'كل المدة'), for (final y in pullYears(d)) (y, y)], year, 'pl-year');
              if (v != null) setState(() => _year = v);
            })),
          ),
        ])),
        const SizedBox(height: 30),
        for (final w in _items(items)) _inset(w),
        Padding(padding: const EdgeInsets.fromLTRB(2, 18, 2, 20), child: Text(sum, key: const Key('pl-sum'), style: css(14, FontWeight.w700, const Color(0xFF475569), 20.4))),
        Container(
          color: const Color(0xFFE8ECF3),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Box(
            key: const Key('pl-show'),
            height: 44,
            radius: 12,
            color: Colors.white,
            border: _line,
            onTap: () {
              if (brand.isEmpty && _sel.isEmpty) {
                webAlert(context, 'اختر الشركة أولاً', info: true);
              } else if (_sel.isEmpty) {
                webAlert(context, 'اختر مادة واحدة على الأقل', info: true);
              } else {
                _report(s, d, _sel, year, brand);
              }
            },
            child: Text('عرض التقرير', style: css(12.48, FontWeight.w800, _navy, 18.7)),
          ),
        ),
      ],
    );
  }
}

/// openReport: one item's title is its name (and its column goes), else the company's.
class PullReport extends StatelessWidget {
  const PullReport({super.key, required this.rows, required this.brand, required this.year, required this.today});
  final List<PullRow> rows;
  final String brand, year;
  final DateTime today;

  /// .rv-tb: quantities and numbers in the middle, the rest at the start.
  Widget _table(List<double> flex, List<(List<String>, bool)> lines) => Table(
        columnWidths: {for (final (i, f) in flex.indexed) i: FlexColumnWidth(f)},
        border: TableBorder.all(color: const Color(0xFFCBD5E1)),
        children: [
          for (final (i, (cells, bold)) in lines.indexed)
            TableRow(decoration: BoxDecoration(color: i == 0 ? const Color(0xFFF1F5F9) : (bold ? const Color(0xFFF8FAFC) : Colors.white)), children: [
              for (final c in cells)
                Padding(
                  padding: const EdgeInsets.fromLTRB(7, 6.5, 7, 6.5),
                  child: Text(c, textAlign: i > 0 && RegExp(r'^\d+$').hasMatch(c) ? TextAlign.center : TextAlign.start, style: css(12.48, i == 0 || bold ? FontWeight.w800 : FontWeight.w400, _navy, 18.7)),
                ),
            ]),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final byItem = <int, List<PullRow>>{};
    for (final r in rows) {
      (byItem[r.pid] ??= []).add(r);
    }
    final one = byItem.length == 1;
    final grand = rows.fold<int>(0, (t, x) => t + x.qty);
    final title = 'حركات ${one ? rows.first.name : brand} — ${year.isEmpty ? 'كل المدة' : year}';
    final main = <(List<String>, bool)>[
      ([if (!one) 'المادة', 'المذخر', 'التاريخ', 'رقم القائمة', 'الكمية'], false),
      for (final list in byItem.values) ...[
        for (final x in list) ([if (!one) x.name, x.sup, dmy(x.date), x.no, '${x.qty}'], false),
        if (!one) (['المجموع — ${list.first.name}', '', '', '', '${list.fold<int>(0, (t, x) => t + x.qty)}'], true),
      ],
      ([one ? 'المجموع' : 'المجموع الكلي', if (!one) '', '', '', '$grand'], true),
    ];
    final meta = s.invMeta;
    final top = MediaQuery.paddingOf(context).top;
    final todayIso = '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    Widget button(String label, String? icon, Key key, VoidCallback onTap, {bool primary = false, Color ink = _navy}) => Expanded(
          child: Box(
            key: key,
            height: 48,
            radius: 12,
            color: primary ? _navy : Colors.white,
            border: primary ? _navy : const Color(0xFFCBD5E1),
            borderWidth: 2,
            onTap: onTap,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (icon != null) ...[WebIc(icon, size: 16, color: primary ? Colors.white : ink), const SizedBox(width: 7)],
              Text(label, style: css(13.6, FontWeight.w400, primary ? Colors.white : ink, 22)),
            ]),
          ),
        );
    void later() => webAlert(context, 'الطباعة وملف Excel لم يُبنيا بعد في التطبيق الجديد', info: true);
    return Scaffold(
      backgroundColor: const Color(0xFFF2F4F8),
      body: Column(children: [
        Container(
          width: double.infinity,
          constraints: BoxConstraints(minHeight: 78 + top),
          color: _navy,
          padding: EdgeInsets.fromLTRB(14, top + 12, 14, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: css(16, FontWeight.w800, Colors.white, 24))),
            const SizedBox(width: 10),
            Box(key: const Key('pl-close'), width: 24, height: 38, color: const Color(0x24FFFFFF), radius: 10, label: 'إغلاق', onTap: () => Navigator.pop(context), child: const WebIc('lu_x', size: 21, color: Colors.white)),
          ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(12), children: [
            Container(
              key: const Key('pl-report'),
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(const Color(0x1F0F1C38), 0, 1, 4)]),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  height: 57,
                  alignment: Alignment.topCenter,
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0)))),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.asset('assets/images/logo.jpg', width: 48, height: 48, fit: BoxFit.cover)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('صيدلية الديوان', style: css(17.6, FontWeight.w800, _navy, 26)),
                          if (meta.phone.isNotEmpty) Text('هاتف: \u2066${meta.phone}\u2069', style: css(12, FontWeight.w400, const Color(0xFF475569), 18)),
                        ]),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 8),
                Text(title, textAlign: TextAlign.center, style: css(17.6, FontWeight.w800, _navy, 26.4)),
                const SizedBox(height: 2),
                Text(dmy(todayIso), textAlign: TextAlign.center, style: css(12.48, FontWeight.w400, _mute, 18.7)),
                const SizedBox(height: 12),
                _table(one ? const [92, 78, 83, 54] : const [92, 66, 72, 56, 40], main),
                const SizedBox(height: 14),
                _table(const [123, 111, 73], [
                  (['المذخر', 'عدد القوائم', 'الكمية'], false),
                  for (final x in pullBySupplier(rows)) ([x.sup, '${x.lists}', '${x.qty}'], false),
                  (['المجموع', '', '$grand'], true),
                ]),
              ]),
            ),
          ]),
        ),
        Container(
          color: Colors.white,
          padding: EdgeInsets.fromLTRB(12, 11, 12, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            button('Excel', 'lu_download', const Key('pl-csv'), later),
            const SizedBox(width: 8),
            button('طباعة', 'lu_printer', const Key('pl-print'), later, primary: true),
            const SizedBox(width: 8),
            button('إغلاق', null, const Key('pl-done'), () => Navigator.pop(context), ink: const Color(0xFF475569)),
          ]),
        ),
      ]),
    );
  }
}
