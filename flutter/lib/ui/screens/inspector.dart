// scanner.js «فاحص المادة»: price, part price, expiry, discount; cost for the owner.
import 'package:flutter/material.dart';

import '../../core/discount.dart';
import '../../core/js.dart';
import '../../core/pricing.dart';
import '../../core/stock.dart';
import '../app_state.dart';
import '../theme.dart';
import '../web/header.dart';
import '../widgets/common.dart';
import 'item_sheet.dart';
import 'stock_forms.dart';
import 'scanner.dart';

class InspectorScreen extends StatefulWidget {
  const InspectorScreen(this.id, {super.key});
  final String id;
  @override
  State<InspectorScreen> createState() => _InspectorScreenState();
}

class _InspectorScreenState extends State<InspectorScreen> {
  late String _id = widget.id;
  final _q = TextEditingController();
  final _pct = TextEditingController();
  final _fin = TextEditingController();
  DiscountResult? _result;

  @override
  void dispose() {
    _q.dispose();
    _pct.dispose();
    _fin.dispose();
    super.dispose();
  }

  void _pick(String id) {
    FocusScope.of(context).unfocus();
    setState(() {
      _id = id;
      _q.clear();
      _pct.clear();
      _fin.clear();
      _result = null;
    });
  }

  void _calc(bool fromPct) {
    final s = AppScope.read(context);
    final p = s.product(_id);
    if (p == null) return;
    final r = scCalc(p, fromPct: fromPct, value: fromPct ? _pct.text : _fin.text, owner: s.isOwner, cfg: s.scan);
    final other = fromPct ? _fin : _pct;
    if (r == null) {
      other.clear();
    } else {
      other.text = fromPct ? '${jsRound(r.fin)}' : jsStr(tidy(jsRound(r.pct * 10) / 10));
    }
    setState(() => _result = r);
  }

  Widget _card(String? title, List<Widget> children, {Key? key}) => Container(
        key: key,
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(title, style: ts(14, FontWeight.w800, const Color(0xFF475569)))),
          ...children,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.product(_id);
    final matches = _q.text.trim().isEmpty ? const <Map<String, dynamic>>[] : s.search(_q.text).take(8).toList();
    final show = s.scan['show'] as Map;
    bool on(String k) => show[k] != false;

    final cards = <Widget>[];
    if (p != null) {
      final price = num0(p['price']);
      cards.add(_card(null, [
        Row(children: [
          SizedBox(width: 56, height: 56, child: truthy(p['img']) ? ProductImage(p['img'], placeholder: 28) : const Center(child: Ic('lu_pill', size: 28, color: textSub))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(s.forms.dispName(p), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: ts(16, FontWeight.w800, navy, 1.5)),
              if (s.seesStock) Text('بالمخزن: ${stockLabel(p)}', style: ts(13, FontWeight.w700, textSub)),
            ]),
          ),
        ]),
        StockButtons(p),
      ]));
      if (on('price')) {
        cards.add(_card(null, [
          Text('سعر البيع', textAlign: TextAlign.center, style: ts(13, FontWeight.w700, textSub)),
          Text(price > 0 ? '${fmtNum(price)} د.ع' : '— غير مسعّرة', textAlign: TextAlign.center, style: ts(28, FontWeight.w800, navy)),
          if (hasRetail(p)) Text('سعر ${subTypeOf(p)}: ${fmtNum(subPriceOf(p))} د.ع', textAlign: TextAlign.center, style: ts(14, FontWeight.w500, textMain)),
        ]));
      }
      final cost = num0(p['costPrice']);
      if (s.isOwner && on('cost')) {
        cards.add(_card('سعر الشراء', key: const Key('costCard'), [
          Text(cost > 0 ? '${fmtNum(cost)} د.ع' : 'لا يوجد سعر شراء مسجّل لهذه المادة.',
              style: ts(cost > 0 ? 20 : 13, FontWeight.w800, cost > 0 ? navy : textSub)),
          if (p['lastPurchase'] is Map) LastPurchaseLine(p),
          if (on('margin') && price > 0 && cost > 0)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: price < cost ? const Color(0xFFFEF2F2) : const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(10)),
              child: Text('الربح على آخر سعر شراء: ${fmtNum(price - cost)} د.ع (${((price - cost) / price * 100).toStringAsFixed(1)}٪)',
                  style: ts(13, FontWeight.w800, price < cost ? const Color(0xFFB91C1C) : const Color(0xFF065F46))),
            ),
        ]));
      }
      if (on('expiry') && s.seesStock) {
        final dates = getProductExpiryDates(p);
        cards.add(_card('تواريخ الانتهاء', [
          if (dates.isEmpty)
            Text('لا توجد تواريخ مسجّلة.', style: ts(13, FontWeight.w700, textSub))
          else
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final d in dates)
                Builder(builder: (c) {
                  final st = getExpiryStatus(d, s.today);
                  final label = switch (st?['level']) { 'expired' => 'منتهي', '3m' => 'أقل من 3 أشهر', '6m' => 'أقل من 6 أشهر', _ => 'بعيد' };
                  final parts = d.split('-');
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: hex(st == null ? '#f1f5f9' : st['bg'] as String),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: hex(st == null ? '#cbd5e1' : st['border'] as String)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(parts.length > 1 ? '${parts[1]}/${parts[0]}' : d, textDirection: TextDirection.ltr, style: ts(14, FontWeight.w800, hex(st == null ? '#334155' : st['color'] as String))),
                      const SizedBox(width: 8),
                      Text(label, style: ts(12, FontWeight.w700, hex(st == null ? '#334155' : st['color'] as String))),
                    ]),
                  );
                }),
            ]),
        ]));
      }
      final dlim = p['dlim'] != null && p['dlim'] != '' ? numberOf(p['dlim']) : null;
      final ownLim = s.isOwner ? scLimitFor(p, s.scan) : null;
      if (on('calc') && s.can('scanDisc') && price > 0) {
        final eff = s.isOwner && ownLim != null ? ownLim : (dlim == null ? null : tidy(dlim));
        final exact = scExact(p);
        final r = _result;
        final (outBg, outFg) = switch (r?.cls) {
          'ok' => (const Color(0xFFECFDF5), const Color(0xFF065F46)),
          'bad' => (const Color(0xFFFEF2F2), const Color(0xFFB91C1C)),
          _ => (const Color(0xFFFFFBEB), const Color(0xFF92400E)),
        };
        Widget field(String label, TextEditingController c, bool fromPct, String key) => Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(label, maxLines: 1, style: ts(12.5, FontWeight.w700, textSub)),
                const SizedBox(height: 4),
                AppField(key: Key(key), controller: c, hint: '', ltr: true, keyboard: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => _calc(fromPct)),
              ]),
            );
        cards.add(_card('حاسبة الخصم', key: const Key('discount'), [
          if (on('limit'))
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: const Color(0xFFEEF2FF), borderRadius: BorderRadius.circular(10)),
              child: Text(
                eff == null
                    ? 'حد الخصم غير محسوب لهذه المادة'
                    : '${s.isOwner ? 'حد البائعين' : 'أعلى خصم${s.scan['mode'] == 'safe' ? ' آمن' : ' بدون خسارة'}'}: ${jsStr(eff)}٪'
                        '${s.isOwner && exact != null ? ' (بدون خسارة فعلياً ${exact.toStringAsFixed(1)}٪)' : ''}',
                style: ts(13, FontWeight.w800, navy),
              ),
            ),
          Row(children: [field('نسبة الخصم %', _pct, true, 'discPct'), const SizedBox(width: 8), field('السعر بعد الخصم', _fin, false, 'discPrice')]),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final n in [5, 10, 15, 20, if (eff != null && eff > 0) eff])
              ActionChip(
                label: Text(n == eff && ![5, 10, 15, 20].contains(n) ? 'أقصى خصم ${jsStr(n)}٪' : '${jsStr(n)}٪', style: ts(13, FontWeight.w800, navy)),
                onPressed: () {
                  _pct.text = jsStr(n);
                  _calc(true);
                },
              ),
          ]),
          if (r != null)
            Container(
              key: const Key('discOut'),
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: outBg, borderRadius: BorderRadius.circular(10)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: r.cls == 'ok' ? okGreen : (r.cls == 'bad' ? danger : amber))),
                  const SizedBox(width: 6),
                  // the coloured dot replaces the web's emoji
                  Text(r.msg.substring(r.msg.indexOf(' ') + 1), style: ts(15, FontWeight.w800, outFg)),
                ]),
                Text(r.line, style: ts(14, FontWeight.w700, outFg)),
                for (final d in r.details) Text(d, style: ts(13, FontWeight.w500, outFg)),
              ]),
            ),
        ]));
      } else if (on('limit') && (dlim != null || ownLim != null) && s.can('scanDisc')) {
        cards.add(_card(null, [Text('أعلى خصم: ${dlim == null ? '—' : jsStr(tidy(dlim))}٪', style: ts(14, FontWeight.w800, navy))]));
      }
    }

    return Scaffold(
      body: Column(children: [
        const AppHeader(title: 'فاحص المادة', icon: 'lu_search', close: HeaderClose.ret),
        Expanded(
          child: ListView(padding: EdgeInsets.fromLTRB(10, 12, 10, 30 + MediaQuery.paddingOf(context).bottom), children: [
            GestureDetector(
              onTap: () async {
                final id = await scanProduct(context, offerNew: true);
                if (id != null && mounted) _pick(id);
              },
              child: Container(
                height: 72,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: const LinearGradient(colors: [Color(0xFF4C1D95), Color(0xFF7C3AED)])),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Ic('barcode_btn', size: 30, color: Colors.white),
                  const SizedBox(width: 12),
                  Text('مسح باركود', style: ts(15, FontWeight.w800, Colors.white)),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            AppField(controller: _q, hint: 'أو ابحث باسم المادة...', onChanged: (_) => setState(() {})),
            for (final m in matches)
              InkWell(
                onTap: () => _pick(jsStr(m['id'])),
                child: Container(
                  height: 48,
                  decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: border))),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(children: [
                    Expanded(child: Text(s.forms.dispName(m), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: ts(14, FontWeight.w700, navy))),
                    const SizedBox(width: 10),
                    Text(fmtNum(truthy(m['price']) ? m['price'] : 0), style: ts(14, FontWeight.w800, priceColor)),
                  ]),
                ),
              ),
            ...cards,
          ]),
        ),
      ]),
    );
  }
}
