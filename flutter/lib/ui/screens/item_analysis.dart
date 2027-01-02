// An item's own page under «تقدير الاحتياج»: where it stands, its drawings,
// its statistics and its warehouses. The suggested quantity is the estimate's.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/estimate.dart';
import '../../core/js.dart';
import '../../core/offer.dart';
import '../../core/sim.dart';
import '../app_state.dart';
import '../web/charts.dart';
import '../web/css.dart';
import '../web/header.dart';
import '../web/tab_strip.dart';
import '../web/tools.dart';
import 'offer_tab.dart';

const _navy = Color(0xFF0F1C38), _muted = Color(0xFF64748B), _edge = Color(0xFFE2E8F0), _bg = Color(0xFFF8FAFC);
const _service = {'A': '98%', 'B': '95%', 'C': '90%'};

class ItemAnalysis extends StatefulWidget {
  const ItemAnalysis({super.key, required this.row, required this.onAdd, this.onSupplier, this.other, this.note = ''});
  final Est row;

  /// Puts a quantity of it on «قائمتي» in النواقص.
  final Future<void> Function(int qty) onAdd;
  final Future<void> Function(String name)? onSupplier;

  /// The same item worked the other way (sales or the incoming lists).
  final Est? other;

  /// Where a use that is not in the records came from.
  final String note;
  @override
  State<ItemAnalysis> createState() => _ItemState();
}

class _ItemState extends State<ItemAnalysis> {
  var _tab = 'sum', _n = 1, _unit = 30, _safety = true;
  late var _supplier = widget.row.supplier;
  late var r = widget.row;
  final _offers = [Offer()];

  late final _today = AppScope.read(context).today;
  late DemandModel? _model = _newModel();
  DemandModel? _newModel() => r.method == 'none'
      ? null
      : DemandModel(id: intOf(r.p['id']), used: r.used, span: math.max(1, r.span), intervals: [
          for (var i = 0; i + 1 < r.events.length; i++)
            if (_between(r.events[i].day, r.events[i + 1].day) > 0) (u: r.events[i].units, g: _between(r.events[i].day, r.events[i + 1].day))
        ]);

  /// Whole weeks of sales, oldest first, with each one's first day.
  late List<(String, double)> _weeks = _newWeeks();
  List<(String, double)> _newWeeks() => [
    if (r.method == 'sales')
      for (var e = r.daily.length - (r.daily.length ~/ 7 - 1) * 7; e <= r.daily.length; e += 7)
        if (e >= 7) (_add(r.start, e - 7), r.daily.sublist(e - 7, e).fold(0.0, (a, b) => a + b))
  ];
  late var _accuracy = backtest([for (final w in _weeks) w.$2]);
  late var _projection = _newProjection();
  late var _risk = _newRisk();
  List<({int day, double lo, double mid, double hi})>? _newProjection() => _model == null || r.rate <= 0 ? null : projection(_model!, math.max(0, r.pos), [0, 7, 14, 21, 28, 35, 42, 49, 56]);
  double? _newRisk() => _model == null || r.lead <= 0 ? null : stockoutRisk(_model!, math.max(0, r.pos), r.lead);

  /// By the sales or by the incoming lists.
  void _switch(Est to) => setState(() {
        r = to;
        _model = _newModel();
        _weeks = _newWeeks();
        _accuracy = backtest([for (final w in _weeks) w.$2]);
        _projection = _newProjection();
        _risk = _newRisk();
      });

  static DateTime _noon(String iso) => DateTime.parse('${iso}T12:00:00');
  static int _between(String a, String b) => (_noon(b).difference(_noon(a)).inHours / 24).round();
  static String _add(String iso, int days) => _noon(iso).add(Duration(days: days)).toIso8601String().substring(0, 10);
  String _after(int days) => _add(_today.toIso8601String().substring(0, 10), days);
  static String _dm(String iso) => '${iso.substring(8, 10)}/${iso.substring(5, 7)}';
  static String _dmy(String iso) => iso.length < 10 ? '—' : '${_dm(iso)}/${iso.substring(0, 4)}';
  String _f(double v) => chartNum(v);
  String _pct(double v) => '${(v * 100).round()}%';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        WebPageHeader(title: 'تحليل المادة', icon: const WebIc('lu_chart_column', size: 20.16, color: wTitle), titleTop: 57.9, actions: headerTools(context), onClose: () => Navigator.pop(context)),
        Container(
          width: double.infinity,
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Text(s.forms.dispName(r.p), textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: css(15, FontWeight.w800, _navy, 23)),
        ),
        if (widget.other != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: TabStrip(
                tabs: const [('s', 'an-by-s', 'حسب المبيعات'), ('i', 'an-by-i', 'حسب الوارد')],
                on: r.fromPurchases ? 'i' : 's',
                onTap: (v) {
                  final to = [widget.row, widget.other!].firstWhere((x) => x.fromPurchases == (v == 'i'));
                  if (to != r) _switch(to);
                }),
          ),
        if (widget.note.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 0), child: Text(widget.note, textAlign: TextAlign.center, style: css(12, FontWeight.w400, _muted, 19))),
        Expanded(
          child: ListView(
            key: Key('an-$_tab'),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            children: switch (_tab) { 'chart' => _charts(), 'stat' => _stats(), 'sup' => _suppliers(), 'offer' => [OfferTab(key: ValueKey(r), row: r, model: _model, offers: _offers)], _ => _summary() },
          ),
        ),
        Container(
          color: Colors.white,
          padding: EdgeInsets.fromLTRB(12, 6, 12, 6 + MediaQuery.paddingOf(context).bottom),
          child: TabStrip(tabs: const [('sum', 'an-t-sum', 'الخلاصة'), ('chart', 'an-t-chart', 'الرسوم'), ('stat', 'an-t-stat', 'الإحصاءات'), ('sup', 'an-t-sup', 'المذاخر'), ('offer', 'an-t-offer', 'العرض')], on: _tab, onTap: (v) => setState(() => _tab = v)),
        ),
      ]),
    );
  }

  Widget _box(String title, List<Widget> children, {String? note}) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(title, style: css(13.5, FontWeight.w800, _navy, 20))),
          ...children,
          if (note != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(note, style: css(11, FontWeight.w400, _muted, 17))),
        ]),
      );

  Widget _tiles(List<(String, String, String, Color)> t) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(children: [
          for (var i = 0; i < t.length; i += 2)
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var k = i; k < i + 2; k++)
                  Expanded(
                    child: k >= t.length
                        ? const SizedBox()
                        : Container(
                            margin: const EdgeInsets.fromLTRB(3, 0, 3, 6),
                            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Text(t[k].$1, textAlign: TextAlign.center, style: css(11.5, FontWeight.w400, _muted, 17)),
                              Text(t[k].$2, textAlign: TextAlign.center, style: css(18, FontWeight.w800, t[k].$4, 27)),
                              if (t[k].$3.isNotEmpty) Text(t[k].$3, textAlign: TextAlign.center, style: css(10.5, FontWeight.w400, _muted, 16)),
                            ]),
                          ),
                  ),
              ]),
            ),
        ]),
      );

  Widget _fact(String a, String b) => Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _edge))),
        child: Row(children: [Text(a, style: css(12.5, FontWeight.w400, _muted, 19)), const SizedBox(width: 10), Expanded(child: Text(b, textAlign: TextAlign.left, style: css(13, FontWeight.w800, _navy, 19)))]),
      );

  Widget _table(List<String> head, List<List<String>> rows, {int? best}) => Table(
        columnWidths: const {0: FlexColumnWidth(1.5)},
        border: const TableBorder(horizontalInside: BorderSide(color: _edge)),
        children: [
          TableRow(children: [for (final h in head) Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Text(h, style: css(11, FontWeight.w400, _muted, 17)))]),
          for (var i = 0; i < rows.length; i++)
            TableRow(
              decoration: BoxDecoration(color: i == best ? chartTeal.withValues(alpha: .10) : null),
              children: [for (final v in rows[i]) Padding(padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2), child: Text(v, style: css(12, i == best ? FontWeight.w800 : FontWeight.w400, _navy, 18)))],
            ),
        ],
      );

  Widget _addButton(String key, int qty) => InkWell(
        key: Key(key),
        onTap: () => widget.onAdd(qty),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(10)),
          child: Text('إضافة ${fmtNum(qty)} إلى النواقص', style: css(14, FontWeight.w800, Colors.white, 21)),
        ),
      );

  List<Widget> _summary() {
    final known = r.counted && r.method != 'none';
    final cur = math.max(0.0, r.stock - r.ex.expired), days = r.rate > 0 ? cur / r.rate : null;
    final color = switch (r.status) { 'order' => chartRed, 'over' => chartAmber, 'ok' => chartTeal, _ => _muted };
    final period = _n * _unit, cons = r.rate * period, extra = _safety ? 1.65 * r.sdw * math.sqrt(period / 7) : 0.0;
    final buy = math.max(0, (cons + extra - r.pos - 1e-9).ceil());
    return [
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(color: color.withValues(alpha: .09), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withValues(alpha: .4))),
        child: Text(r.status == 'order' && r.sug > 0 ? 'اطلب ${fmtNum(r.sug)} عبوة' : estStates[r.status]!, textAlign: TextAlign.center, style: css(20, FontWeight.w800, color, 30)),
      ),
      if (r.method == 'none')
        _box('', [Text('لا يتوفر تقدير لهذه المادة بعد. يلزم وارد مسجل منذ 14 يوماً فأكثر للمجرودة، أو ثلاث مرات شراء لغير المجرودة.', style: css(13, FontWeight.w400, _muted, 21))])
      else ...[
        _tiles([
          ('الاحتياج الشهري', _f(r.rate * 30), 'عبوة', _navy),
          ('الاحتياج السنوي', _f(r.rate * 365), 'عبوة', _navy),
          ('يكفي المتوفر', !known || days == null ? '—' : days < 1 ? 'أقل من يوم' : days >= 3650 ? '+10 سنوات' : '${fmtNum(days.floor())} يوماً', known ? '' : 'غير مجرودة', color),
          ('ينفد بتاريخ', !known || days == null || days >= 3650 ? '—' : cur <= 0 ? 'نفدت' : _dmy(_after(days.floor())), days == null && known ? 'بلا استهلاك' : '', color),
        ]),
        if (r.counted) _box('موقع الرصيد الآن', [Gauge(pos: math.max(0, r.pos), ss: r.ss, rop: r.rop, tgt: r.tgt)]),
        _box('الاحتياج لمدة محددة', [
          Row(children: [
            SizedBox(
              width: 62,
              child: TextFormField(
                key: const Key('an-n'),
                initialValue: '$_n',
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: css(17, FontWeight.w800, _navy, 24),
                decoration: InputDecoration(isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                onChanged: (v) => setState(() => _n = math.max(1, intOf(v))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: TabStrip(tabs: const [('1', 'an-u-1', 'يوم'), ('7', 'an-u-7', 'أسبوع'), ('30', 'an-u-30', 'شهر')], on: '$_unit', onTap: (v) => setState(() => _unit = int.parse(v)))),
          ]),
          Row(children: [Expanded(child: Text('إضافة مخزون أمان', style: css(13, FontWeight.w400, _navy, 20))), Switch(key: const Key('an-ss'), value: _safety, activeThumbColor: Colors.white, activeTrackColor: chartTeal, onChanged: (v) => setState(() => _safety = v))]),
          _fact('الاستهلاك المتوقع للمدة', _f(cons)),
          if (_safety) _fact('مخزون الأمان المضاف', _f(extra)),
          _fact('المتوفر مع قيد الطلب', _f(r.pos)),
          _fact('المطلوب لتغطية المدة', r.counted ? '${fmtNum(buy)} عبوة' : 'يلزم جرد المادة'),
          if (r.counted && buy > 0) Padding(padding: const EdgeInsets.only(top: 10), child: _addButton('an-add-period', buy)),
        ]),
        if (r.counted && r.sug > 0) _addButton('an-add', r.sug),
      ],
      if (r.ex.flag)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: _box('الصلاحية', [
            if (r.ex.expired > 0) _fact('منتهية الصلاحية', '${_f(r.ex.expired)} عبوة'),
            if (r.ex.near > 0) _fact('تنتهي قريباً', '${_f(r.ex.near)} عبوة خلال ${fmtNum(r.ex.nearDays ?? 0)} يوماً'),
            if (r.ex.risk > 0.5) _fact('مهددة بالتلف', '${_f(r.ex.risk)} عبوة'),
          ]),
        ),
    ];
  }

  List<Widget> _charts() {
    final out = <Widget>[];
    if (r.method == 'sales' && _weeks.isNotEmpty) {
      final avg = r.rate * 7, half = 1.28 * r.sdw;
      out.add(_box('المبيعات الأسبوعية', [
        TouchChart(
          paint: (on) => Columns([for (final w in _weeks) w.$2], [for (final w in _weeks) _dm(w.$1)], avg: avg, band: (math.max(0, avg - half), avg + half), on: on),
          tips: [for (final w in _weeks) 'أسبوع ${_dm(w.$1)}: ${_f(w.$2)} عبوة'],
          legend: [(chartTeal, 'المبيعات'), (chartAmber, 'المتوسط ${_f(avg)} ومجال 80%')],
        ),
      ]));
    } else if (r.events.isNotEmpty) {
      final first = r.events.first.day, total = math.max(1, _between(first, _after(0)));
      var level = 0.0, t = 0;
      final pts = <(double, double)>[(0, 0)], bars = <(double, double)>[];
      for (final e in r.events) {
        final at = _between(first, e.day);
        level = math.max(0, level - r.rate * (at - t));
        pts.add((at.toDouble(), level));
        level += e.units;
        pts.add((at.toDouble(), level));
        bars.add((at.toDouble(), e.units));
        t = at;
      }
      pts.add((total.toDouble(), math.max(0, level - r.rate * (total - t))));
      out.add(_box('الوارد والرصيد التقديري', [
        TouchChart(
          paint: (on) => Area(pts, color: chartTeal, bars: bars, marks: [(r.stock, chartRed)], picks: [for (final b in bars) b.$1], xLabels: [(0, _dm(first)), (total.toDouble(), _dm(_after(0)))], on: on),
          tips: [for (final e in r.events) 'وارد ${_dmy(e.day)}: ${_f(e.units)} عبوة'],
          legend: [(const Color(0xFFCBD5E1), 'الوارد'), (chartTeal, 'الرصيد التقديري'), (chartRed, 'الرصيد الحالي ${_f(r.stock)}')],
        ),
      ]));
    }
    final p = _projection;
    if (p != null && r.counted) {
      out.add(_box('الرصيد المتوقع خلال 8 أسابيع', [
        TouchChart(
          paint: (on) => Area([for (final x in p) (x.day.toDouble(), x.mid)],
              color: chartBlue, band: [for (final x in p) (x.day.toDouble(), x.lo, x.hi)], marks: [(r.rop, chartAmber)], picks: [for (final x in p) x.day.toDouble()], xLabels: [for (final x in p) if (x.day % 14 == 0) (x.day.toDouble(), _dm(_after(x.day)))], on: on),
          tips: [for (final x in p) '${_dm(_after(x.day))}: ${_f(x.mid)} (بين ${_f(x.lo)} و${_f(x.hi)})'],
          legend: [(chartBlue, 'المتوقع'), (const Color(0x404A5FC1), 'مجال 80%'), (chartAmber, 'نقطة الطلب')],
        ),
      ], note: 'إذا لم يصل وارد جديد. المجال يتسع كلما قلّت البيانات أو تذبذب السحب.'));
    }
    if (r.ex.batches.isNotEmpty) {
      final most = r.ex.batches.fold(1.0, (a, b) => math.max(a, b.boxes));
      out.add(_box('الدفعات وتواريخ النفاذ', [
        for (final b in r.ex.batches)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(width: 58, child: Text('${b.e.substring(5, 7)}/${b.e.substring(0, 4)}', style: css(11.5, FontWeight.w400, _muted, 18))),
              Expanded(
                child: FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: (b.boxes / most).clamp(.03, 1.0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Row(children: [
                      if (b.boxes - b.waste > 0.05) Expanded(flex: ((b.boxes - b.waste) * 100).round(), child: Container(height: 12, color: chartTeal)),
                      if (b.waste > 0.05) ...[const SizedBox(width: 2), Expanded(flex: (b.waste * 100).round(), child: Container(height: 12, color: chartRed))],
                    ]),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text('${_f(b.boxes)}${b.waste > 0.5 ? ' (يتلف ${_f(b.waste)})' : ''}', style: css(11.5, FontWeight.w800, _navy, 18)),
            ]),
          ),
        const SizedBox(height: 4),
        const Legend([(chartTeal, 'يُباع قبل النفاذ'), (chartRed, 'يتلف')]),
      ]));
    }
    return out.isEmpty ? [_box('', [Text('لا توجد بيانات كافية للرسم.', textAlign: TextAlign.center, style: css(13, FontWeight.w400, _muted, 21))])] : out;
  }

  List<Widget> _stats() {
    final m = _model;
    if (m == null) return [_box('', [Text('لا تتوفر بيانات كافية للإحصاء.', textAlign: TextAlign.center, style: css(13, FontWeight.w400, _muted, 21))])];
    final weeks = [for (final w in _weeks) w.$2];
    final sold = [for (final v in r.daily) if (v > 0) v];
    double? adi, cv2, cvW;
    if (sold.isNotEmpty) {
      final mean = sold.fold(0.0, (a, b) => a + b) / sold.length;
      adi = r.daily.length / sold.length;
      cv2 = sold.fold(0.0, (a, b) => a + (b - mean) * (b - mean)) / sold.length / (mean * mean);
    }
    if (weeks.length >= 4) {
      final mean = weeks.fold(0.0, (a, b) => a + b) / weeks.length;
      if (mean > 0) cvW = math.sqrt(weeks.fold(0.0, (a, b) => a + (b - mean) * (b - mean)) / weeks.length) / mean;
    }
    final xyz = cvW == null ? null : (cvW < .5 ? 'X' : (cvW < 1 ? 'Y' : 'Z'));
    final trend = kendall(r.method == 'sales' ? weeks : [for (var i = 0; i + 1 < r.events.length; i++) r.events[i].units / math.max(1, _between(r.events[i].day, r.events[i + 1].day))]);
    final best = _accuracy.isEmpty ? null : _accuracy.first;
    return [
      _tiles([
        ('الشهري بثقة 95%', '${_f(m.lo * 30)} – ${_f(m.hi * 30)}', 'عبوة', _navy),
        ('موثوقية التقدير', m.reliability, 'من اتساع المجال', m.reliability == 'عالية' ? chartTeal : (m.reliability == 'متوسطة' ? chartAmber : chartRed)),
        ('احتمال النفاد قبل وصول الطلبية', !r.counted || _risk == null ? '—' : _pct(_risk!), 'خلال ${fmtNum(r.lead)} يوماً', (_risk ?? 0) > .2 ? chartRed : _navy),
        ('مستوى الخدمة المستهدف', _service[r.cls] ?? '95%', 'فئة ${r.cls} من الإيراد', _navy),
        ('الاتجاه', trend == null ? 'غير كافٍ' : (trend.sig ? (trend.tau > 0 ? 'يرتفع' : 'ينخفض') : 'ثابت'), 'اختبار مان كندال', _navy),
        ('الدوران السنوي', !r.counted || r.pos <= 0 ? '—' : _f(r.rate * 365 / r.pos), 'مرة', _navy),
      ]),
      if (adi != null && r.method == 'sales')
        _box('نمط الطلب', [SizedBox(height: 150, child: CustomPaint(painter: Quadrant(adi, cv2!), size: Size.infinite)), const SizedBox(height: 6), _fact('متوسط الأيام بين البيعات', _f(adi)), _fact('تذبذب حجم البيعة', _f(cv2)), if (xyz != null) _fact('تصنيف ABC-XYZ', '${r.cls}$xyz')],
            note: 'تصنيف سينتيتوس وبويلان. X طلب مستقر، وY متوسط، وZ متقلب.'),
      if (best != null)
        _box('دقة التوقع على بياناتك', [
          _table(['الطريقة', 'متوسط الخطأ', 'الانحياز', 'MASE'], [for (final a in _accuracy) [a.name, _f(a.mae), '${a.bias > 0 ? '+' : ''}${(a.bias * 10).round() / 10}', a.mase == null ? '—' : a.mase!.toStringAsFixed(2)]], best: 0),
          const SizedBox(height: 10),
          TouchChart(
            height: 160,
            paint: (on) => Columns(weeks, [for (final w in _weeks) _dm(w.$1)], line: [for (var i = 0; i < weeks.length; i++) i < 4 ? null : best.forecasts[i - 4]], on: on),
            tips: [for (var i = 0; i < weeks.length; i++) 'أسبوع ${_dm(_weeks[i].$1)}: البيع ${_f(weeks[i])}${i < 4 ? '' : '، المتوقع ${_f(best.forecasts[i - 4])}'}'],
            legend: const [(chartTeal, 'البيع الفعلي'), (chartBlue, 'توقع أدق طريقة')],
          ),
        ], note: 'كل أسبوع يُتوقَّع من الأسابيع التي قبله فقط. الخطأ بالعبوة في الأسبوع. MASE أقل من 1 أفضل من تكرار الأسبوع السابق. الكمية المقترحة تبقى على طريقة الويب.'),
      _box('الحسابات', [
        _fact('الأساس', r.method == 'sales' ? 'المبيعات الفعلية' : (r.fromSales ? 'المبيعات الفعلية (متوفرة وكافية)' : (r.method == 'bal' ? 'رصيد الجرد' : 'فترات الشراء'))),
        _fact('المسحوب', '${_f(r.used)} خلال ${fmtNum(r.span)} يوماً'),
        _fact('الاستهلاك اليومي', '${(r.rate * 100).round() / 100}'),
        if (r.missed > 0) _fact('طلبات غير ملباة', fmtNum(r.missed)),
        if (r.zeroDays > 0) _fact('أيام نفاد مستبعدة', fmtNum(r.zeroDays)),
        _fact('مدة التوريد ودورة الطلب', '${fmtNum(r.lead)} و${fmtNum(r.rev)} يوماً'),
        _fact('مخزون الأمان', _f(r.ss)),
        _fact('نقطة إعادة الطلب', _f(r.rop)),
        _fact('المستوى المستهدف', _f(r.tgt)),
        if (intOf(r.p['minQty']) > 0) _fact('الحد الأدنى من بطاقة المادة', fmtNum(intOf(r.p['minQty']))),
        _fact('معامل التشتت', _f(m.phi)),
      ]),
    ];
  }

  List<Widget> _suppliers() {
    if (r.suppliers.isEmpty) return [_box('', [Text('لا يوجد مذخر مسجل في وارد هذه المادة.', textAlign: TextAlign.center, style: css(13, FontWeight.w400, _muted, 21))])];
    final most = r.suppliers.fold(1.0, (a, x) => math.max(a, x.cost));
    return [
      _box('آخر سعر فعلي لكل مذخر', [
        for (final x in r.suppliers)
          InkWell(
            key: Key('an-sup-${x.name}'),
            onTap: widget.onSupplier == null
                ? null
                : () {
                    setState(() => _supplier = x.name);
                    widget.onSupplier!(x.name);
                  },
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: x.name == _supplier ? chartTeal : _edge, width: x.name == _supplier ? 2 : 1)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [Expanded(child: Text(x.name, style: css(13.5, FontWeight.w800, _navy, 20))), Text(x.cost > 0 ? '${fmtNum(x.cost.round())} د.ع' : '—', style: css(13.5, FontWeight.w800, _navy, 20))]),
                const SizedBox(height: 5),
                FractionallySizedBox(alignment: AlignmentDirectional.centerStart, widthFactor: (x.cost / most).clamp(.02, 1.0), child: Container(height: 8, decoration: BoxDecoration(color: x.name == _supplier ? chartTeal : const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(4)))),
                const SizedBox(height: 3),
                Text('آخر شراء ${_dmy(x.last)} • ${fmtNum(x.n)} مرة${x.name == _supplier ? ' • المعتمد' : ''}', style: css(11, FontWeight.w400, _muted, 17)),
              ]),
            ),
          ),
      ], note: 'المقترح هو الأرخص بآخر سعر، وإلا الأكثر شراءً منه. المس مذخراً لتعتمده لهذه المادة.'),
    ];
  }
}
