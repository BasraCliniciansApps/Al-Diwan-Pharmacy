// «تقدير الاحتياج» (expenses.js ndmHtml, ndwHtml) and «الصلاحية والمناقلة»
// (xfHtml): the manager's, from what is on the phone.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/estimate.dart';
import '../../core/js.dart';
import '../../core/needs.dart';
import '../../core/search.dart';
import '../../core/wanted.dart';
import '../app_state.dart';
import '../wanted_data.dart';
import '../web/css.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/tab_strip.dart';
import '../web/tools.dart';
import 'item_analysis.dart';
import 'need_calc.dart';
import 'needs.dart' show NeedStore;
import 'purchase_xfer.dart' show showLgxSheet;

/// Lucide's sliders, as on the web's tools button.
const _sliders = '<svg viewBox="0 0 24 24" fill="none" stroke="#0F1C38" stroke-width="2" stroke-linecap="round"><path d="M4 7h10M18 7h2M4 17h2M10 17h10"/><circle cx="16" cy="7" r="2"/><circle cx="8" cy="17" r="2"/></svg>';
const _navy = Color(0xFF0F1C38), _muted = Color(0xFF64748B), _line = Color(0xFFE2E8F0), _bg = Color(0xFFF8FAFC);
const _colors = {'order': Color(0xFFB91C1C), 'ok': Color(0xFF047857), 'over': Color(0xFFB45309)};

/// Today's note of what is out of stock, kept on this phone; no one types it.
Future<Json> zeroDaysSnapshot(AppState s) async {
  Json old = {};
  try {
    old = (jsonDecode(await s.pref('ndZero') ?? '{}') as Map).cast<String, dynamic>();
  } catch (_) {}
  if (!s.ready) return old;
  final next = zeroSnap(old, s.products, isoDay(s.today));
  if (next == null) return old;
  await s.setPref('ndZero', jsonEncode(next));
  return next;
}

void openEstimate(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const EstimateScreen(transfer: false)));
void openExpiryTransfer(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const EstimateScreen(transfer: true)));
void openNeedCalc(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const EstimateScreen(transfer: false, calc: true)));

class EstimateScreen extends StatefulWidget {
  const EstimateScreen({super.key, required this.transfer, this.calc = false});
  final bool transfer, calc;
  @override
  State<EstimateScreen> createState() => _EstimateState();
}

class _EstimateState extends State<EstimateScreen> {
  final _q = TextEditingController();
  var _src = 's', _f = 'order', _range = 'all', _shown = 60;
  NeedStore? _store;
  int? Function(Json)? _canon;
  Map<int, Set<String>> _zero = const {};
  var _target = 7, _urgent = 3, _over = 90;
  EstData? _data;

  /// The warehouse the manager chose for an item, kept on this phone.
  final _chosen = <int, String>{};

  /// The numbers of the last build, worked out again only when their data changes.
  Object? _of;
  List<Est> _sales = const [], _lists = const [];
  List<TransferRow> _xf = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    s.purchases.refresh();
    final store = NeedStore(s);
    await store.load();
    int days(String? v, int d, int lo, int hi) {
      final n = int.tryParse(v ?? '') ?? d;
      return n >= lo && n <= hi ? n : d;
    }

    _target = days(await s.pref('ndwTarget'), 7, 1, 365);
    _urgent = days(await s.pref('ndwUrgent'), 3, 1, 120);
    _over = days(await s.pref('ndwOver'), 90, 7, 730);
    try {
      for (final e in (jsonDecode(await s.pref('ndwSup') ?? '{}') as Map).entries) {
        _chosen[intOf(e.key)] = str(e.value);
      }
    } catch (_) {}
    final names = catalogueNames(s), aliases = await readAliases(s), zero = zeroDays(await zeroDaysSnapshot(s));
    if (!mounted) return;
    setState(() {
      _store = store;
      _zero = zero;
      _canon = (r) => wantedCanon(r, names, aliases).pid;
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _work(AppState s) {
    final data = s.purchases.data;
    final key = Object.hash(s.products, s.invoices.list, data, s.wanted.records.length, _store, _target, _urgent, _over);
    if (key == _of) return;
    _of = key;
    final orders = receiveOrders(_store?.orders ?? const [], data?.purchases ?? const <Json>[]);
    final d = EstData(
      products: s.products,
      invoices: s.invoices.list,
      purchases: data?.purchases ?? const [],
      ledger: data?.ledger ?? const [],
      requests: s.wanted.records,
      orders: _store?.orders ?? const [],
      onOrder: onOrder(orders, s.today),
      alertMonths: s.alertMonths,
      today: s.today,
      canon: _canon,
      zero: _zero,
      target: _target,
      urgent: _urgent,
      overDays: _over,
    );
    _data = d;
    _sales = estFromSales(d);
    _lists = estFromPurchases(d, _sales);
    if (widget.transfer) _xf = transferRows(d);
    for (final r in [..._sales, ..._lists]) {
      final name = _chosen[intOf(r.p['id'])];
      if (name != null && r.suppliers.any((x) => x.name == name)) r.supplier = name;
    }
  }

  Future<void> _toNeeds(List<Est> rows, [int? qty]) async {
    final store = _store;
    if (store == null || rows.isEmpty) return;
    for (final r in rows) {
      final id = intOf(r.p['id']);
      store.state.off.remove(id);
      if (!store.state.extra.contains(id)) store.state.extra.add(id);
      store.state.qty[id] = qty ?? r.sug;
    }
    await store.saveState();
    if (mounted) webToast(context, 'أُضيفت ${fmtNum(rows.length)} مادة إلى «قائمتي» في النواقص والطلبية', ms: 2600);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final ready = _store != null && s.isOwner;
    if (ready) _work(s);
    final title = widget.calc ? 'حاسبة الاحتياج' : (widget.transfer ? 'الصلاحية والمناقلة' : 'تقدير الاحتياج');
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        WebPageHeader(title: title, icon: WebIc(widget.transfer ? 'lu_arrow_left_right' : 'lu_chart_column', size: 20.16, color: wTitle), titleTop: 57.9, actions: headerTools(context), onClose: () => Navigator.pop(context)),
        if (!ready)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (widget.calc)
          Expanded(child: NeedCalcScreen(onPick: (p) => _pick(s, p)))
        else
          ...(widget.transfer ? _transfer(s) : _estimate(s)),
      ]),
    );
  }

  String _num(double v) => fmtNum(v >= 10 ? v.round() : (v * 10).round() / 10);

  String _cover(double? d) => d == null
      ? 'بلا استهلاك'
      : d < 1
          ? 'أقل من يوم'
          : d < 60
              ? '${fmtNum(d.floor())} يوماً'
              : d < 365
                  ? '${fmtNum((d / 30 * 10).round() / 10)} شهر'
                  : 'أكثر من سنة';

  List<Widget> _estimate(AppState s) {
    final all = _src == 's' ? _sales : _lists;
    int count(String k) => all.where((r) => r.status == k).length;
    final query = normSearch(_q.text), tokens = query.split(' ');
    final rows = [
      for (final r in all)
        if (query.isNotEmpty ? searchScore(s.indexOf(r.p), query, tokens) > 0 : (_f == 'all' || (_f == 'exp' ? r.ex.flag : r.status == _f))) r
    ];
    final wanted = [for (final r in all) if (r.status == 'order' && r.sug > 0) r];
    String tab(String label, int n) => '$label ${fmtNum(n)}';
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
          Expanded(child: TextField(
            key: const Key('es-q'),
            controller: _q,
            onChanged: (_) => setState(() => _shown = 60),
            style: css(15, FontWeight.w400, _navy, 22),
            decoration: InputDecoration(isDense: true, filled: true, fillColor: Colors.white, hintText: 'ابحث عن مادة', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
          )),
          IconButton(key: const Key('es-settings'), tooltip: 'إعدادات التقدير', onPressed: () => _settings(s), icon: SvgPicture.string(_sliders, width: 22, height: 22)),
          ]),
          const SizedBox(height: 8),
          TabStrip(tabs: [
            ('order', 'es-f-order', tab('اطلب الآن', count('order'))),
            ('over', 'es-f-over', tab('زائد', count('over'))),
            if (_src == 'i') ('still', 'es-f-still', tab('راكد', count('still'))),
            ('exp', 'es-f-exp', tab('النفاذ', all.where((r) => r.ex.flag).length)),
            ('all', 'es-f-all', 'الكل'),
          ], on: _f, onTap: (v) => setState(() {
                    _f = v;
                    _shown = 60;
                  })),
          const SizedBox(height: 6),
          Text(_src == 's' ? 'من مبيعات آخر 12 أسبوعاً. المواد التي لم تُسجَّل لها مبيعات لا تظهر هنا.' : 'من سجل الوارد: ما اشتُري ناقص الرصيد الحالي. يصلح حين لا تُسجَّل المبيعات كلها.', style: css(11.5, FontWeight.w400, _muted, 18)),
        ]),
      ),
      Expanded(
        child: ListView(key: const Key('estimate'), padding: const EdgeInsets.fromLTRB(12, 4, 12, 12), children: [
          if (rows.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('لا توجد مواد في هذا القسم.', textAlign: TextAlign.center, style: css(14, FontWeight.w400, _muted, 22))),
          for (final r in rows.take(_shown)) _estRow(s, r),
          if (rows.length > _shown) _button('es-more', 'عرض المزيد (${fmtNum(rows.length - _shown)})', () => setState(() => _shown += 60)),
        ]),
      ),
      if (wanted.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: _button('es-needs', 'إضافة المواد المطلوبة (${fmtNum(wanted.length)}) إلى النواقص', () => _toNeeds(wanted), fill: true)),
      Container(
        color: Colors.white,
        padding: EdgeInsets.fromLTRB(12, 6, 12, 6 + MediaQuery.paddingOf(context).bottom),
        child: TabStrip(tabs: const [('s', 'es-src-s', 'من المبيعات'), ('i', 'es-src-i', 'من الوارد')], on: _src, onTap: (v) => setState(() {
              _src = v;
              if (v == 's' && _f == 'still') _f = 'order';
              _shown = 60;
            })),
      ),
    ];
  }

  List<String> _expiryNotes(Est r) {
    String f(double v) => fmtNum((v * 10).round() / 10);
    return [
      if (r.ex.expired > 0) 'منتهية الصلاحية: ${f(r.ex.expired)} عبوة (لا تُحتسب من المتوفر)',
      if (r.ex.near > 0) 'تنتهي خلال ${fmtNum(r.ex.nearDays ?? 0)} يوماً: ${f(r.ex.near)} عبوة',
      if (r.ex.risk > 0.5) 'قد يتلف ${f(r.ex.risk)} عبوة قبل بيعها',
    ];
  }

  Widget _card(String key, Map p, List<Widget> lines, String badge, Color color, VoidCallback onTap) => InkWell(
        key: Key(key),
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: _line)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(AppScope.read(context).forms.dispName(p.cast<String, dynamic>()), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14, FontWeight.w800, _navy, 21)),
                ...lines,
              ]),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)),
              child: Text(badge, style: css(12, FontWeight.w800, color, 18)),
            ),
          ]),
        ),
      );

  Widget _estRow(AppState s, Est r) => _card(
        'es-row-${intOf(r.p['id'])}',
        r.p,
        [
          Text(r.status == 'low' ? 'بيانات غير كافية' : 'الشهري ${_num(r.rate * 30)} • ${r.counted ? 'يكفي ${_cover(r.cover)}' : 'غير مجرودة'}', style: css(12.5, FontWeight.w400, _muted, 19)),
          if (r.fromSales) Text('محسوب من المبيعات', style: css(11.5, FontWeight.w400, _muted, 18)),
          if (r.conf == 'منخفضة' && !r.fromSales) Text('تقدير أولي لقلة البيانات', style: css(11.5, FontWeight.w400, _muted, 18)),
          for (final t in _expiryNotes(r)) Text(t, style: css(11.5, FontWeight.w700, const Color(0xFFB91C1C), 18)),
        ],
        r.status == 'order' && r.sug > 0 ? 'اطلب ${fmtNum(r.sug)}' : estStates[r.status]!,
        _colors[r.status] ?? _muted,
        () => _detail(s, r),
      );

  /// ndcPick: the item's page, by its sales before its lists; one with neither
  /// is worked from a use the manager gives.
  Future<void> _pick(AppState s, Json p) async {
    final id = intOf(p['id']);
    final bySales = _sales.where((x) => intOf(x.p['id']) == id).firstOrNull, byLists = _lists.where((x) => intOf(x.p['id']) == id && x.method != 'none').firstOrNull;
    final r = bySales ?? byLists;
    if (r != null) return _detail(s, r, other: bySales != null ? byLists : null);
    final rates = {
      for (final x in [..._lists, ..._sales])
        if (x.method != 'none' && x.rate > 0) intOf(x.p['id']): x.rate
    };
    final use = await askUse(context, p, rates);
    if (use != null && mounted && _data != null) await _detail(s, useRow(_data!, p, use.monthly), note: use.note);
  }

  /// ndwSetRows: how many days an order and «اطلب الآن» cover.
  Future<void> _settings(AppState s) async {
    final typed = {'ndwUrgent': '$_urgent', 'ndwTarget': '$_target', 'ndwOver': '$_over'};
    const labels = {'ndwUrgent': 'أدنى تغطية قبل «اطلب الآن» (يوماً)', 'ndwTarget': 'أدنى مدة تغطية بعد الطلب (يوماً)', 'ndwOver': 'حد الفائض: يكفي أكثر من (يوماً)'};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: Colors.white,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('إعدادات التقدير', textAlign: TextAlign.center, style: css(16, FontWeight.w800, _navy, 24)),
            for (final k in typed.keys)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextFormField(
                  key: Key(k),
                  initialValue: typed[k],
                  keyboardType: TextInputType.number,
                  onChanged: (v) => typed[k] = v,
                  decoration: InputDecoration(isDense: true, labelText: labels[k], border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                ),
              ),
            const SizedBox(height: 14),
            _button('es-set-save', 'حفظ', () => Navigator.pop(c, true), fill: true),
          ]),
        ),
      ),
    );
    if (ok != true) return;
    int days(String k, int now, int lo, int hi) => (int.tryParse(typed[k]!) ?? now).clamp(lo, hi);
    final target = days('ndwTarget', _target, 1, 365), urgent = days('ndwUrgent', _urgent, 1, 120), over = days('ndwOver', _over, 7, 730);
    await s.setPref('ndwTarget', '$target');
    await s.setPref('ndwUrgent', '$urgent');
    await s.setPref('ndwOver', '$over');
    if (mounted) {
      setState(() {
        _target = target;
        _urgent = urgent;
        _over = over;
      });
    }
  }

  Future<void> _detail(AppState s, Est r, {Est? other, String note = ''}) => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ItemAnalysis(
            row: r,
            other: other,
            note: note,
            onAdd: (q) => _toNeeds([r], q),
            onSupplier: (name) async {
              _chosen[intOf(r.p['id'])] = name;
              r.supplier = name;
              await s.setPref('ndwSup', jsonEncode({for (final e in _chosen.entries) '${e.key}': e.value}));
            },
          ),
        ),
      );

  List<Widget> _transfer(AppState s) {
    final limit = _range == 'all' ? 1000000000 : int.parse(_range);
    final rows = [for (final r in _xf) if (r.days == null || r.days! <= limit) r];
    final boxes = rows.fold(0.0, (a, r) => a + r.waste);
    Widget stat(String label, String value) => Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: _line)),
            child: Column(children: [Text(label, textAlign: TextAlign.center, style: css(11.5, FontWeight.w400, _muted, 17)), Text(value, style: css(17, FontWeight.w800, _navy, 25))]),
          ),
        );
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(9, 10, 9, 4),
        child: Row(children: [
          stat('مواد معرضة', fmtNum(rows.length)),
          stat('عبوات متوقع تلفها', fmtNum(boxes.round())),
          stat('أقرب نفاذ', rows.isNotEmpty && rows.first.days != null ? '${fmtNum(rows.first.days!)} يوماً' : '—'),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Text('تُقارَن كل دفعة بتاريخ نفاذها مع ما يُتوقع بيعه منها حتى ذلك التاريخ. المقترح للمناقلة هو المتوقع تلفه.', style: css(11.5, FontWeight.w400, _muted, 18)),
      ),
      Expanded(
        child: ListView(key: const Key('transfer'), padding: const EdgeInsets.fromLTRB(12, 4, 12, 12), children: [
          if (rows.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('لا توجد مواد متوقع تلفها ضمن هذا النطاق.', textAlign: TextAlign.center, style: css(14, FontWeight.w400, _muted, 22))),
          for (final r in rows)
            _card(
              'xf-row-${intOf(r.p['id'])}',
              r.p,
              [
                Text('يتلف ${fmtNum((r.waste * 10).round() / 10)} عبوة${r.days != null ? ' • بعد ${fmtNum(r.days!)} يوماً${r.expiry.length >= 7 ? ' (${r.expiry.substring(5, 7)}/${r.expiry.substring(0, 4)})' : ''}' : ''}', style: css(12.5, FontWeight.w400, _muted, 19)),
                if (!r.known) Text('بلا تقدير استهلاك: تُعرض القريبة النفاذ فقط', style: css(11.5, FontWeight.w400, _muted, 18)),
                if (r.known && r.conf == 'منخفضة') Text('تقدير أولي لقلة البيانات', style: css(11.5, FontWeight.w400, _muted, 18)),
              ],
              'ناقل ${fmtNum(r.qty)}',
              _colors['order']!,
              // xfOpen: the item's own details, from the sales before the lists
              () {
                final e = [..._sales, ..._lists].where((x) => intOf(x.p['id']) == intOf(r.p['id'])).firstOrNull;
                if (e != null) _detail(s, e);
              },
            ),
        ]),
      ),
      if (rows.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: _button('xf-go', 'فتح مناقلة بهذه المواد (${fmtNum(rows.length)})', () => showLgxSheet(context, pids: [for (final r in rows) intOf(r.p['id'])], qtys: {for (final r in rows) intOf(r.p['id']): r.qty}), fill: true),
        ),
      Container(
        color: Colors.white,
        padding: EdgeInsets.fromLTRB(12, 6, 12, 6 + MediaQuery.paddingOf(context).bottom),
        child: TabStrip(tabs: const [('all', 'xf-all', 'الكل'), ('90', 'xf-90', '3 أشهر'), ('180', 'xf-180', '6 أشهر'), ('365', 'xf-365', 'سنة')], on: _range, onTap: (v) => setState(() => _range = v)),
      ),
    ];
  }
}

Widget _button(String key, String label, VoidCallback onTap, {bool fill = false}) => InkWell(
      key: Key(key),
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: fill ? _navy : Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: _navy)),
        child: Text(label, textAlign: TextAlign.center, style: css(14, FontWeight.w800, fill ? Colors.white : _navy, 21)),
      ),
    );
