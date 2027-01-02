// «تقييم العرض» on an item's page (ndwOfHtml): up to three offers side by side.
import 'package:flutter/material.dart';

import '../../core/estimate.dart';
import '../../core/js.dart';
import '../../core/offer.dart';
import '../../core/sim.dart';
import '../app_state.dart';
import '../web/charts.dart';
import '../web/css.dart';
import '../web/drop_list.dart';
import 'purchase_month.dart' show regPickMonth;

const _navy = Color(0xFF0F1C38), _muted = Color(0xFF64748B), _edge = Color(0xFFE2E8F0);

class OfferTab extends StatefulWidget {
  const OfferTab({super.key, required this.row, required this.model, required this.offers});
  final Est row;
  final DemandModel? model;

  /// Kept by the page, so leaving the tab loses nothing typed.
  final List<Offer> offers;
  @override
  State<OfferTab> createState() => _OfferState();
}

class _OfferState extends State<OfferTab> {
  var _usual = 0.0, _capital = 2.0;
  Est get r => widget.row;

  @override
  void initState() {
    super.initState();
    AppScope.read(context).pref('ndwCap').then((v) {
      final c = double.tryParse(v ?? '');
      if (mounted && c != null && c >= 0 && c <= 20) setState(() => _capital = c);
    });
  }

  String _iqd(double v) => '${fmtNum(v.round())} د.ع';

  Widget _field(String key, String label, String text, ValueChanged<double> on) => Expanded(
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: TextFormField(
            key: Key(key),
            initialValue: text,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: css(15, FontWeight.w400, _navy, 22),
            decoration: InputDecoration(isDense: true, labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
            onChanged: (v) => setState(() => on(double.tryParse(v) ?? 0)),
          ),
        ),
      );

  Widget _pick(String key, String label, String value, Future<void> Function(BuildContext) open) => Expanded(
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Builder(
            builder: (c) => InkWell(
              key: Key(key),
              onTap: () => open(c),
              child: InputDecorator(
                decoration: InputDecoration(isDense: true, labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
                child: Text(value.isEmpty ? '—' : value, style: css(15, FontWeight.w400, _navy, 22)),
              ),
            ),
          ),
        ),
      );

  static String _n(double v) => v > 0 ? jsStr(v == v.roundToDouble() ? v.toInt() : v) : '';

  Widget _row(String a, String b) => Container(
        padding: const EdgeInsets.symmetric(vertical: 5),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _edge))),
        child: Row(children: [Text(a, style: css(12, FontWeight.w400, _muted, 18)), const SizedBox(width: 8), Expanded(child: Text(b, textAlign: TextAlign.left, style: css(12.5, FontWeight.w800, _navy, 18)))]),
      );

  Widget _banner(Color c, String title, String sub) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: c.withValues(alpha: .09), borderRadius: BorderRadius.circular(10), border: Border.all(color: c.withValues(alpha: .4))),
        child: Column(children: [Text(title, textAlign: TextAlign.center, style: css(15, FontWeight.w800, c, 23)), Text(sub, textAlign: TextAlign.center, style: css(11.5, FontWeight.w400, _muted, 18))]),
      );

  List<Widget> _result(OfferResult? e) {
    if (e == null) return [_banner(chartAmber, 'أدخل كمية العرض', 'ثم السعر والبونص لتظهر النتيجة.')];
    final f = e.full, today = AppScope.read(context).today;
    String day(double d) => d >= 3650 ? 'أكثر من 10 سنوات' : today.add(Duration(days: d.round())).toIso8601String().substring(0, 10).split('-').reversed.join('/');
    final diff = e.usual > 0 ? ((1 - e.unit / e.usual) * 100).round() : 0;
    return [
      if (!e.ok)
        _banner(chartAmber, 'أدخل سعر العبوة', 'لحساب الربح وتقييم العرض.')
      else if (e.verdict == 'take')
        _banner(chartTeal, 'اطلبها: العرض مربح', 'تُباع كلها قبل النفاذ بصافي ربح ${_iqd(e.best.net)}')
      else if (e.verdict == 'less')
        _banner(chartAmber, 'اطلب ${fmtNum(e.best.paid)} عبوة فقط', 'الكمية الأكبر قد يتلف جزء منها. صافي الربح ${_iqd(e.best.net)}')
      else
        _banner(chartRed, 'لا تطلبها', f.dead ? 'تاريخ النفاذ المُدخل منتهٍ.' : 'لا تحقق ربحاً بعد التلف وتجميد المبلغ.'),
      const SizedBox(height: 6),
      if (e.total != f.paid) _row('إجمالي الدفعة مع البونص', '${fmtNum(e.total)} عبوة'),
      if (e.ok) _row('سعر العبوة الفعلي', '${_iqd(e.unit)} • ${fmtNum(diff.abs())}% ${diff >= 0 ? 'أرخص' : 'أغلى'} من المعتاد'),
      _row('ينفد بعد التوريد', day(f.plan.runOutAfter[1])),
      _row('المدى المتوقع', '${day(f.plan.runOutAfter[0])} – ${day(f.plan.runOutAfter[2])}'),
      if (e.hasDate && !f.dead) ...[_row('احتمال بقاء كمية بلا بيع', '${(f.plan.pWaste * 100).round()}%'), _row('التلف المتوقع', '${chartNum(f.waste)} عبوة'), _row('أكبر كمية آمنة', '${fmtNum(f.plan.safeQty)} عبوة')],
      if (!e.hasDate) Text('أدخل تاريخ النفاذ ليُحسب التلف المتوقع.', style: css(11, FontWeight.w400, _muted, 18)),
      if (e.ok) ...[_row('الوفر على المباع', _iqd(f.saving)), _row('خسارة التلف المتوقع', _iqd(-f.loss)), _row('كلفة تجميد المبلغ', _iqd(-f.hold)), _row('صافي الربح', _iqd(f.net))],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.model, today = AppScope.read(context).today;
    Widget box(List<Widget> c) => Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _edge)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: c),
        );
    if (m == null) return box([Text('يلزم تقدير الاستهلاك أولاً.', textAlign: TextAlign.center, style: css(13, FontWeight.w400, _muted, 21))]);
    final results = [for (final o in widget.offers) weighOffer(r, m, o, today, usual: _usual, capital: _capital)];
    final ranked = [for (var i = 0; i < results.length; i++) if (results[i]?.ok ?? false) (i, results[i]!)]..sort((a, b) => b.$2.best.net.compareTo(a.$2.best.net));
    final names = {for (final x in r.suppliers) x.name};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('يجيئك المندوب بعرض؟ أدخل الكمية والسعر والبونص وتاريخ النفاذ، والنتيجة تخبرك: اطلب أو لا تطلب.', style: css(12.5, FontWeight.w400, _muted, 20))),
      for (final (i, o) in widget.offers.indexed)
        box([
          Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('العرض ${i + 1}', style: css(13.5, FontWeight.w800, _navy, 20))),
          if (names.isNotEmpty)
            Row(children: [
              _pick('of-sup-$i', 'المذخر (اختياري)', o.supplier, (c) async {
                dropFrom(c);
                final v = await dropList<String>(context, [('', '—'), for (final n in names) (n, n)], o.supplier, 'of-sup');
                if (v != null && mounted) setState(() => o.supplier = v.$1);
              }),
            ]),
          Row(children: [_field('of-q-$i', 'الكمية (عبوة)', _n(o.qty), (v) => o.qty = v), _field('of-c-$i', 'سعر العبوة', _n(o.price), (v) => o.price = v)]),
          Row(children: [_field('of-b-$i', 'البونص (%)', _n(o.bonus), (v) => o.bonus = v), _field('of-r-$i', 'أيام الآجل', _n(o.credit.toDouble()), (v) => o.credit = v.round())]),
          Row(children: [
            _pick('of-e-$i', 'تاريخ النفاذ', o.expiry.length == 7 ? '${o.expiry.substring(5)}/${o.expiry.substring(0, 4)}' : '', (c) async {
              final v = await regPickMonth(context, o.expiry.isNotEmpty ? o.expiry : today.toIso8601String().substring(0, 7), noDate: true);
              if (v != null && mounted) setState(() => o.expiry = v);
            }),
          ]),
          ..._result(results[i]),
        ]),
      if (widget.offers.length < 3)
        OutlinedButton(key: const Key('of-add'), onPressed: () => setState(() => widget.offers.add(Offer())), child: Text('إضافة عرض آخر للمقارنة', style: css(13.5, FontWeight.w800, _navy, 20))),
      if (ranked.length >= 2)
        ranked.first.$2.best.net > 0
            ? _banner(chartTeal, 'الأفضل: العرض ${ranked.first.$1 + 1}', 'بصافي ${_iqd(ranked.first.$2.best.net)}')
            : _banner(chartRed, 'لا يحقق أي من العروض ربحاً صافياً', ''),
      const SizedBox(height: 10),
      box([
        Text('إعدادات الحساب', style: css(13, FontWeight.w800, _navy, 20)),
        Row(children: [
          _field('of-usual', 'السعر المعتاد للعبوة', _n(_usual), (v) => _usual = v),
          _field('of-cap', 'تكلفة المال شهرياً (%)', _n(_capital), (v) {
            _capital = v.clamp(0, 20).toDouble();
            AppScope.read(context).setPref('ndwCap', '$_capital');
          }),
        ]),
        Text('السعر المعتاد هو أرخص آخر سعر شراء مسجل ما لم تدخل غيره.', style: css(11, FontWeight.w400, _muted, 17)),
      ]),
    ]);
  }
}
