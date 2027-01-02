// «التنبيهات»: admin.html #alertsView with admin.js renderAlerts. Its two tabs
// sit at the bottom, like the app's other screens.
import 'dart:async';

import 'package:flutter/material.dart';

import '../theme.dart';
import '../../core/alerts.dart';
import '../../core/js.dart';
import '../../core/search.dart';
import '../../core/stock.dart';
import '../app_state.dart';
import '../web/bottom_bar.dart';
import '../web/css.dart';
import '../web/header.dart';
import '../web/tools.dart';
import 'purchase_xfer.dart';
import 'stock.dart';
import '../web/card_count.dart';
import 'needs.dart';

void openAlerts(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AlertsScreen()));

enum _Tab { pharmacy, doctors }

const _mute = Color(0xFF64748B), _bg = Color(0xFFF2F4F8);
const _keys = ['expired', 'm1', 'm3', 'm6', 'low', 'dead'];
const _deadPref = 'alertsDeadAt';

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});
  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  final _q = TextEditingController();
  _Tab _tab = _Tab.pharmacy;
  String _filter = 'all';
  bool _selecting = false;
  final _sel = <int>{};

  /// The period's sales are on the phone (deadReady); false while they load.
  bool _deadReady = false, _deadBusy = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  /// deadEnsure: the period's invoices, asked of the server once in 7 days.
  Future<void> _ensureDead(AppState s) async {
    if (_deadReady || _deadBusy) return;
    _deadBusy = true;
    final at = DateTime.tryParse(await s.pref(_deadPref) ?? '');
    var ok = at != null && s.today.difference(at).inDays < 7;
    if (!ok) {
      final from = s.today.subtract(const Duration(days: deadDaysDefault));
      ok = await s.invoices.loadSince('${from.year}-${'${from.month}'.padLeft(2, '0')}-${'${from.day}'.padLeft(2, '0')}');
      if (ok) await s.setPref(_deadPref, s.today.toIso8601String());
    }
    if (!mounted) return;
    setState(() => _deadReady = ok);
    // a failure is tried again only when «راكدة» is chosen again
    if (ok) _deadBusy = false;
  }

  String _label(String key, List<int> months) => switch (key) {
        'all' => 'كل التنبيهات',
        'expired' => 'منتهية الصلاحية',
        'm1' => 'تنتهي خلال ${monthsTxt(months[0])}',
        'm3' => 'تنتهي خلال ${monthsTxt(months[1])}',
        'm6' => 'تنتهي خلال ${monthsTxt(months[2])}',
        'low' => 'مخزون منخفض',
        _ => 'راكدة: بلا مبيعات منذ $deadDaysDefault يوماً',
      };

  String _short(String key, List<int> months) => switch (key) {
        'expired' => 'منتهية',
        'low' => 'مخزون منخفض',
        'dead' => 'راكدة',
        _ => 'خلال ${monthsTxt(months[key == 'm1' ? 0 : (key == 'm3' ? 1 : 2)])}',
      };

  void _pick(String key) => setState(() {
        _filter = _filter == key ? 'all' : key;
        if (_filter == 'dead' && !_deadReady) _deadBusy = false;
      });

  void _endSelect() => setState(() {
        _selecting = false;
        _sel.clear();
      });

  Future<void> _dispose(List<int> ids) async {
    _endSelect();
    await showLgxSheet(context, kind: 'exp', pids: ids);
  }

  Widget _card(String key, int n, num value, List<int> months) {
    final on = _filter == key;
    final ink = switch (key) { 'expired' => danger, 'm1' => const Color(0xFFB45309), _ => navy };
    return GestureDetector(
      key: Key('al-$key'),
      onTap: () => _pick(key),
      child: Container(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: on ? const Color(0xFFF1F5F9) : Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: on ? navy : const Color(0xFFCBD5E1), width: on ? 2.5 : 1.5)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(key == 'dead' && !_deadReady ? '…' : fmtNum(n), key: Key('al-n-$key'), style: css(20, FontWeight.w900, ink, 22)),
            const SizedBox(width: 8),
            Expanded(child: Text(_short(key, months), maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13, FontWeight.w800, navy, 20))),
          ]),
          if (value > 0) Text('${fmtNum(value.round())} د.ع', maxLines: 1, style: css(12, FontWeight.w400, _mute, 18)),
        ]),
      ),
    );
  }

  Widget _tag(Json p, Json k, int? dead) {
    final (String text, Color bg, Color fg) = () {
      const low = (Color(0xFFDBEAFE), Color(0xFF1E3A8A));
      if (_filter == 'dead') {
        return ((dead ?? 99999) >= 99999 ? 'لا مبيعات خلال $deadDaysDefault يوماً' : 'بلا مبيعات منذ $dead يوماً', low.$1, low.$2);
      }
      if (_filter == 'low' || k['days'] == null || k['m6'] != true) return ('كمية قليلة', low.$1, low.$2);
      if (k['expired'] == true) return ('منتهية · ${k['date']}', const Color(0xFF991B1B), Colors.white);
      final (Color b, Color f) = k['m1'] == true
          ? (const Color(0xFFEA580C), Colors.white)
          : (k['m3'] == true ? (const Color(0xFFF59E0B), const Color(0xFF1F1300)) : (const Color(0xFFFDE68A), const Color(0xFF713F12)));
      return ('${k['date']} · ${k['days']} يوم', b, f);
    }();
    return Container(
      key: Key('al-tag-${p['id']}'),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w900, fg, 16)),
    );
  }

  /// The dated batch's own count where the card is about its date, else the stock.
  Widget _count(AppState s, Json p, Json k) {
    final b = _filter != 'low' && _filter != 'dead' && k['m6'] == true && k['bq'] is Map ? k['bq'] as Map : null;
    return CardCount(p, packs: intOf((b ?? p)[b == null ? 'qty' : 'q']), parts: intOf((b ?? p)[b == null ? 'loose' : 'l']), big: true);
  }

  Widget _button(String key, String label, VoidCallback onTap, {bool on = false, Color color = navy}) => GestureDetector(
        key: Key(key),
        onTap: onTap,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: on ? color : Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: color, width: 1.5)),
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13, FontWeight.w800, on ? Colors.white : color, 20)),
        ),
      );

  Widget _pharmacy(AppState s) {
    final months = s.alertMonths, today = s.today;
    final sold = _deadReady ? lastSold(s.invoices.list) : const <int, String>{};
    final all = [
      for (final p in s.products)
        (p: p, k: alertKinds(p, months, s.lowThreshold, today), dead: _deadReady ? deadOf(p, sold, today) : null),
    ];
    bool has(({Json p, Json k, int? dead}) x, String key) => key == 'dead' ? x.dead != null : x.k[key == 'all' ? 'any' : key] == true;

    final counts = {for (final k in _keys) k: 0}, values = {for (final k in _keys) k: 0.0};
    final own = s.isOwner, purchases = s.purchases.data?.purchases ?? const <Json>[];
    for (final x in all) {
      for (final key in _keys) {
        if (!has(x, key)) continue;
        counts[key] = counts[key]! + 1;
        if (!own) continue;
        final cost = floatOf(x.p['costPrice']).toDouble();
        if (key == 'expired') {
          // the expired batches only, each at what it was bought at
          for (final b in getBatches(x.p)) {
            final e = str(b['e']);
            final days = e.isEmpty ? null : expiryDaysOf(e, today);
            if (days != null && days <= 0) values[key] = values[key]! + intOf(b['q']) * (batchCostOf(purchases, intOf(x.p['id']), e) ?? cost);
          }
        } else {
          final q = intOf(x.p['qty']);
          values[key] = values[key]! + (q > 0 ? q : 0) * cost;
        }
      }
    }

    final query = normSearch(_q.text);
    final tokens = query.isEmpty ? const <String>[] : query.split(' ');
    final list = [for (final x in all) if (has(x, _filter) && (query.isEmpty || searchScore(s.indexOf(x.p), query, tokens) > 0)) x];
    if (_filter == 'dead') {
      list.sort((a, b) => b.dead != a.dead ? b.dead!.compareTo(a.dead!) : intOf(b.p['qty']).compareTo(intOf(a.p['qty'])));
    } else {
      list.sort((a, b) {
        final d = ((a.k['days'] as int?) ?? 1000000000).compareTo((b.k['days'] as int?) ?? 1000000000);
        return d != 0 ? d : intOf(a.p['qty']).compareTo(intOf(b.p['qty']));
      });
    }
    final ids = [for (final x in list) intOf(x.p['id'])];
    _sel.removeWhere((id) => !ids.contains(id));
    final mayDispose = own || s.can('purchases');
    final waiting = _filter == 'dead' && !_deadReady;

    return Column(children: [
      Expanded(
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var i = 0; i < _keys.length; i += 2)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(children: [
                        Expanded(child: _card(_keys[i], counts[_keys[i]]!, values[_keys[i]]!, months)),
                        const SizedBox(width: 8),
                        Expanded(child: _card(_keys[i + 1], counts[_keys[i + 1]]!, values[_keys[i + 1]]!, months)),
                      ]),
                    ),
                  const SizedBox(height: 2),
                  TextField(
                    key: const Key('al-search'),
                    controller: _q,
                    onChanged: (_) => setState(() {}),
                    style: css(15, FontWeight.w700, navy),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      hintText: 'ابحث داخل التنبيهات...',
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: border, width: 1.5)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: navy, width: 1.5)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: Text(_label(_filter, months), key: const Key('al-title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: css(14, FontWeight.w800, navy, 22))),
                    Container(
                      height: 22,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: navy, borderRadius: BorderRadius.circular(999)),
                      child: Text('${fmtNum(list.length)} صنف', key: const Key('al-count'), style: css(12, FontWeight.w700, Colors.white, 18)),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    _button('al-select', _selecting ? 'إلغاء التحديد' : 'تحديد', () => _selecting ? _endSelect() : setState(() => _selecting = true), on: _selecting),
                    if (list.isNotEmpty && _filter != 'dead') ...[
                      const SizedBox(width: 8),
                      Expanded(child: _button('al-po', 'أضف أصناف القائمة إلى النواقص', () => unawaited(addToNeeds(context, ids)), color: const Color(0xFF9A3412))),
                    ],
                  ]),
                ]),
              ),
            ),
            if (list.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
                  child: Column(children: [
                    WebIc(waiting ? 'lu_refresh_cw' : 'lu_circle_check', size: 40, color: _mute),
                    const SizedBox(height: 10),
                    Text(waiting ? 'جارٍ تحميل مبيعات الفترة لتحديد المواد الراكدة...' : 'لا توجد أصناف ضمن هذا التنبيه', textAlign: TextAlign.center, style: css(14, FontWeight.w700, _mute, 22)),
                  ]),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisExtent: 347.3, mainAxisSpacing: 12, crossAxisSpacing: 12),
                  itemCount: list.length,
                  itemBuilder: (c, i) {
                    final x = list[i], id = ids[i];
                    final card = ProductCard(x.p, tag: _tag(x.p, x.k, x.dead), count: _count(s, x.p, x.k), key: ValueKey(x.p['id']));
                    if (!_selecting) return card;
                    final on = _sel.contains(id);
                    return GestureDetector(
                      key: Key('al-pick-$id'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => on ? _sel.remove(id) : _sel.add(id)),
                      child: Stack(children: [
                        Positioned.fill(child: AbsorbPointer(child: card)),
                        if (on) Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: navy, width: 2.5))))),
                        PositionedDirectional(
                          top: 8,
                          start: 8,
                          child: Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: on ? navy : Colors.white, shape: BoxShape.circle, border: Border.all(color: navy, width: 2)),
                            child: on ? const WebIc('lu_check', size: 14, color: Colors.white) : null,
                          ),
                        ),
                      ]),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      if (_selecting && _sel.isNotEmpty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFCBD5E1)))),
          child: Row(children: [
            Expanded(child: Text('${_sel.length} محددة', maxLines: 1, style: css(13, FontWeight.w800, navy, 20))),
            _button('al-all', 'تحديد الكل', () => setState(() => _sel.addAll(ids))),
            const SizedBox(width: 8),
            _button('al-sel-po', 'للنواقص', () {
              final chosen = _sel.toList();
              _endSelect();
              unawaited(addToNeeds(context, chosen));
            }),
            if (mayDispose) ...[
              const SizedBox(width: 8),
              _button('al-del', 'إتلاف', () => unawaited(_dispose(_sel.toList())), on: true, color: danger),
            ],
          ]),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (s.ready) unawaited(_ensureDead(s));
    return Scaffold(
      backgroundColor: _bg,
      bottomNavigationBar: BottomTabBar<_Tab>(
        tabs: const [(_Tab.pharmacy, 'al-t-ph', 'lu_pill', 'تنبيهات الصيدلية'), (_Tab.doctors, 'al-t-dr', 'lu_stethoscope', 'تنبيهات الأطباء')],
        on: _tab,
        onTap: (t) => setState(() => _tab = t),
      ),
      body: Column(children: [
        WebHeader(
          title: 'التنبيهات',
          icon: const WebIc('hd_bell', size: 20, color: titleGrey),
          actions: [...headerTools(context).where((w) => w is! WebHeaderButton || w.icon != 'hd_bell')],
        ),
        Expanded(
          child: _tab == _Tab.doctors
              ? Center(child: Text('تنبيهات الأطباء لم تُبنَ بعد في التطبيق.', style: css(14, FontWeight.w700, _mute, 22)))
              : !s.ready
                  ? const Center(child: CircularProgressIndicator(color: navy))
                  : _pharmacy(s),
        ),
      ]),
    );
  }
}
