// «حاسبة الاحتياج» (ndcOpen): pick an item, see its page and weigh an offer.
// An item with no record is worked from a similar one or a typed monthly use.
import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/search.dart';
import '../app_state.dart';
import '../web/css.dart';

const _navy = Color(0xFF0F1C38), _muted = Color(0xFF64748B), _edge = Color(0xFFE2E8F0);

/// The items under [q] out of [from], eight at most.
List<Json> _find(AppState s, String q, Iterable<Json> from) {
  final query = normSearch(q), tokens = query.split(' ');
  if (query.isEmpty) return const [];
  return [for (final p in from) if (!truthy(p['arch']) && searchScore(s.indexOf(p), query, tokens) > 0) p].take(8).toList();
}

Widget _search(String key, String hint, ValueChanged<String> on) => TextField(
      key: Key(key),
      onChanged: on,
      style: css(15, FontWeight.w400, _navy, 22),
      decoration: InputDecoration(isDense: true, filled: true, fillColor: Colors.white, hintText: hint, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
    );

Widget _hit(AppState s, String key, Json p, String note, VoidCallback onTap) => InkWell(
      key: Key(key),
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: _edge)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.forms.dispName(p), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(13.5, FontWeight.w800, _navy, 21)),
          if (note.isNotEmpty) Text(note, style: css(11.5, FontWeight.w400, _muted, 18)),
        ]),
      ),
    );

class NeedCalcScreen extends StatefulWidget {
  const NeedCalcScreen({super.key, required this.onPick});

  final ValueChanged<Json> onPick;
  @override
  State<NeedCalcScreen> createState() => _CalcState();
}

class _CalcState extends State<NeedCalcScreen> {
  var _q = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return ListView(key: const Key('need-calc'), padding: const EdgeInsets.all(12), children: [
      _search('nc-q', 'ابحث عن المادة', (v) => setState(() => _q = v)),
      for (final p in _find(s, _q, s.products)) _hit(s, 'nc-${intOf(p['id'])}', p, '', () => widget.onPick(p)),
      Padding(padding: const EdgeInsets.only(top: 12), child: Text('اختر المادة، وبعدها تظهر حاسبتها ورسومها وتقييم العروض.', style: css(12, FontWeight.w400, _muted, 19))),
    ]);
  }
}

/// For an item with no estimate: a monthly use, from a similar item or typed.
Future<({double monthly, String note})?> askUse(BuildContext context, Json item, Map<int, double> rates) {
  var similar = true, q = '', percent = 100.0, typed = 0.0;
  Json? like;
  return showDialog<({double monthly, String note})>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      final s = AppScope.read(context);
      final monthly = similar ? (like == null ? 0.0 : rates[intOf(like!['id'])]! * 30 * percent / 100) : typed;
      Widget number(String key, String label, String text, ValueChanged<double> on) => TextFormField(
            key: ValueKey(key),
            initialValue: text,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(isDense: true, labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
            onChanged: (v) => set(() => on(double.tryParse(v) ?? 0)),
          );
      return Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('لا يتوفر تقدير لهذه المادة', textAlign: TextAlign.center, style: css(16, FontWeight.w800, _navy, 24)),
            Row(children: [
              for (final (v, k, label) in const [(true, 'nc-similar', 'مادة مشابهة'), (false, 'nc-typed', 'إدخال الاستهلاك')])
                Expanded(
                  child: InkWell(
                    key: Key(k),
                    onTap: () => set(() => similar = v),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: similar == v ? const Color(0xFFF59E0B) : _edge, width: similar == v ? 3 : 1))),
                      child: Text(label, textAlign: TextAlign.center, style: css(13.5, FontWeight.w800, similar == v ? _navy : _muted, 20)),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 10),
            if (similar) ...[
              if (like == null) ...[
                _search('nc-like', 'ابحث عن المادة المشابهة', (v) => set(() => q = v)),
                for (final p in _find(s, q, [for (final p in s.products) if (rates.containsKey(intOf(p['id'])) && intOf(p['id']) != intOf(item['id'])) p]))
                  _hit(s, 'nc-like-${intOf(p['id'])}', p, '${fmtNum((rates[intOf(p['id'])]! * 300).round() / 10)} عبوة شهرياً', () => set(() => like = p)),
              ] else ...[
                _hit(s, 'nc-chosen', like!, 'المس لتغييرها', () => set(() => like = null)),
                const SizedBox(height: 8),
                number('nc-percent', 'نسبة التعديل (%) من استهلاكها', '100', (v) => percent = v),
              ],
            ] else
              number('nc-monthly', 'الاستهلاك الشهري المتوقع (عبوة)', '', (v) => typed = v),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('nc-go'),
              style: FilledButton.styleFrom(backgroundColor: _navy),
              onPressed: monthly > 0 ? () => Navigator.pop(c, (monthly: monthly, note: similar ? 'مبني على مادة مشابهة: ${str(like!['name'])} بنسبة ${fmtNum(percent)}%' : 'استهلاك مُدخل يدوياً')) : null,
              child: Text('حساب', style: css(14, FontWeight.w800, Colors.white, 21)),
            ),
          ]),
        ),
      );
    }),
  );
}
