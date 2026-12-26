// homeplus.js price calculator (same syndCalc as the items).
import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/pricing.dart';
import '../app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

Future<void> showPriceCalc(BuildContext context) => showDialog<void>(context: context, barrierLabel: 'إغلاق', builder: (_) => const PriceCalc());

double calcInput(String s) =>
    num0(s.replaceAllMapped(RegExp(r'[\u0660-\u0669]'), (m) => '${m[0]!.codeUnitAt(0) - 0x660}').replaceAll(RegExp(r'[,\s،]'), ''));

/// data.js syndBookText.
String syndBookText(Map cfg) {
  final date = str(cfg['bookDate']);
  final d = date.isEmpty ? '' : date.split('-').reversed.map((x) => '${intOf(x)}').join('/');
  return 'كتاب نقابة الصيادلة${truthy(cfg['bookNo']) ? ' رقم ${cfg['bookNo']}' : ''}${d.isNotEmpty ? ' بتاريخ $d' : ''}';
}

class PriceCalc extends StatefulWidget {
  const PriceCalc({super.key});
  @override
  State<PriceCalc> createState() => _PriceCalcState();
}

class _PriceCalcState extends State<PriceCalc> {
  final _cost = TextEditingController();

  @override
  void dispose() {
    _cost.dispose();
    super.dispose();
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Expanded(child: Text(k, style: ts(14, FontWeight.w500, textSub))),
          Text(v, style: ts(14, FontWeight.w800, navy)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cost = calcInput(_cost.text);
    final r = syndCalc(cost, s.pricing);
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: navy,
            child: CustomPaint(
              painter: Ornament(),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
                child: Row(children: [
                  const Ic('lu_calculator', color: Colors.white),
                  const SizedBox(width: 8),
                  Expanded(child: Text('حاسبة الأسعار', maxLines: 1, style: rq(19, Colors.white))),
                  IconButton(tooltip: 'إغلاق', onPressed: () => Navigator.pop(context), icon: const Ic('lu_x', color: Colors.white)),
                ]),
              ),
            ),
          ),
          Container(height: 1.5, color: gold),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('سعر الشراء (د.ع)', style: ts(13.5, FontWeight.w800, const Color(0xFF475569))),
              const SizedBox(height: 6),
              AppField(key: const Key('calcCost'), controller: _cost, hint: 'أدخل سعر الشراء', ltr: true, autofocus: true, align: TextAlign.right, weight: FontWeight.w800, keyboard: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {})),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
                child: r == null
                    ? Text('أدخل سعر الشراء ليظهر سعر البيع.', textAlign: TextAlign.center, style: ts(13.5, FontWeight.w500, textSub))
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text('سعر البيع', textAlign: TextAlign.center, style: ts(13, FontWeight.w700, textSub)),
                        Text('${fmtNum(r['price'])} د.ع', key: const Key('calcPrice'), textAlign: TextAlign.center, style: ts(28, FontWeight.w800, const Color(0xFF0F766E))),
                        _row('المعادل بالدولار', '${fmtNum(jsRound((r['usd'] as double) * 100) / 100)} \$'),
                        // slab and profit are cost information: owner only
                        if (s.isOwner) ...[
                          _row('نسبة الشريحة', '${jsStr(r['pct'])}%'),
                          _row('الربح', '${fmtNum((r['price'] as num) - cost)} د.ع'),
                        ],
                      ]),
              ),
              const SizedBox(height: 10),
              Text('${syndBookText(s.pricing)} · سعر الصرف ${fmtNum(s.pricing['rate'])}', textAlign: TextAlign.center, style: ts(12, FontWeight.w400, textSub)),
            ]),
          ),
        ]),
      ),
    );
  }
}
