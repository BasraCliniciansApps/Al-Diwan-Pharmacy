// «النواقص والطلبية»: needs.js. A list of what is short, what to ask for, and
// the orders made. Nothing here writes to the stock or the server: its state
// stays on this phone, as the web's stays on its device.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/js.dart';
import '../../core/needs.dart';
import '../../core/print/document.dart';
import '../../core/search.dart';
import '../../core/stock.dart';
import '../../core/suppliers.dart';
import '../app_state.dart';
import '../wanted_data.dart';
import '../theme.dart';
import '../web/bottom_bar.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/drop_list.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../web/tools.dart';
import 'item_sheet.dart';
import 'print.dart';

const _mute = Color(0xFF64748B), _bg = Color(0xFFF2F4F8), _line = Color(0xFFCBD5E1), _brown = Color(0xFF9A3412);
const _open = MethodChannel('diwan/print');

void openNeeds(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NeedsScreen()));

/// What the phone keeps of the list (the web's localStorage keys).
class NeedStore {
  NeedStore(this.s);
  final AppState s;
  NeedState state = NeedState();
  NeedCfg cfg = NeedCfg();
  List<Json> orders = [];
  int no = 0;

  /// The customers' requests counted as demand.
  Map<int, int> asked = {};

  static Object? _json(String? v) {
    try {
      return v == null || v.isEmpty ? null : jsonDecode(v);
    } catch (_) {
      return null;
    }
  }

  Future<void> load() async {
    final st = _json(await s.pref('needState')), c = _json(await s.pref('needCfg')), o = _json(await s.pref('needOrders'));
    state = NeedState(json: st is Map ? st.cast<String, dynamic>() : null);
    cfg = NeedCfg(json: c is Map ? c.cast<String, dynamic>() : null);
    orders = o is List ? [for (final x in o) if (x is Map && str(x['id']).isNotEmpty) x.cast<String, dynamic>()] : [];
    no = int.tryParse(await s.pref('needNo') ?? '') ?? 0;
    asked = await askedCounts(s);
  }

  Future<void> saveState() => s.setPref('needState', jsonEncode(state.toJson()));
  Future<void> saveCfg() => s.setPref('needCfg', jsonEncode(cfg.toJson()));
  Future<void> saveOrders() => s.setPref('needOrders', jsonEncode(orders));
}

/// The alerts' «للنواقص» and «أضف أصناف هذه القائمة».
Future<void> addToNeeds(BuildContext context, Iterable<int> ids) async {
  final s = AppScope.read(context);
  if (!s.isOwner) return webToast(context, 'قائمة النواقص للمدير فقط', kind: SheetKind.warning);
  final st = NeedStore(s);
  await st.load();
  for (final id in ids) {
    st.state.add(id);
  }
  await st.saveState();
  if (!context.mounted) return;
  openNeeds(context);
  webToast(context, 'أضيف ${ids.length} صنف إلى قائمة النواقص');
}

/// ndBadge: how many items the automatic list holds, shown on the home tile.
final needBadge = ValueNotifier<int>(0);
Object? _badgeOf;
bool _badgeAsked = false;

/// Counts again when the stock or the invoices changed, or [force].
Future<void> refreshNeedBadge(AppState s, {bool force = false}) async {
  if (!s.ready || !s.isOwner) {
    needBadge.value = 0;
    _badgeOf = null;
    return;
  }
  final key = (s.products, s.invoices.list);
  if (!force && key == _badgeOf) return;
  _badgeOf = key;
  final store = NeedStore(s);
  await store.load();
  var ready = false;
  if (!_badgeAsked) {
    // the period's invoices, asked once so «راكدة» is not counted as short
    _badgeAsked = true;
    ready = await s.invoices.loadSince(isoDay(s.today.subtract(Duration(days: store.cfg.historyDays))));
    _badgeReady = ready;
  }
  final items = {for (final p in s.products) intOf(p['id']): p};
  needBadge.value = needList(
    products: s.products,
    st: store.state,
    sales: NeedSales(s.invoices.list, items, store.cfg, s.today, ready: _badgeReady, asked: store.asked),
    orders: receiveOrders(store.orders, s.purchases.data?.purchases ?? const <Json>[]),
    lowThreshold: s.lowThreshold,
  ).rows.where((x) => x.auto).length;
}

bool _badgeReady = false;

enum _Tab { list, mine, dead, orders }

class NeedsScreen extends StatefulWidget {
  const NeedsScreen({super.key});
  @override
  State<NeedsScreen> createState() => _NeedsScreenState();
}

class _NeedsScreenState extends State<NeedsScreen> {
  late final AppState _s = AppScope.read(context);
  late final _store = NeedStore(_s);
  final _q = TextEditingController();
  final _qty = <int, TextEditingController>{};
  final _sel = <int>{};
  _Tab _tab = _Tab.list;
  String _sup = '';
  bool _loaded = false, _noAlt = false, _settings = false, _ready = false, _asking = false;

  @override
  void initState() {
    super.initState();
    unawaited(_store.load().then((_) async {
      if (mounted) setState(() => _loaded = true);
      // requests made on other devices since
      if (await _s.wanted.refresh()) {
        _store.asked = await askedCounts(_s);
        if (mounted) setState(() {});
      }
    }));
  }

  @override
  void dispose() {
    _q.dispose();
    for (final c in _qty.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// spoEnsure: the period's invoices, asked of the server once.
  Future<void> _ensure() async {
    if (_asking || _ready) return;
    _asking = true;
    final ok = await _s.invoices.loadSince(isoDay(_s.today.subtract(Duration(days: _store.cfg.historyDays))));
    if (mounted) setState(() => _ready = ok);
  }

  Future<void> _cfg(VoidCallback change) async {
    setState(() {
      change();
      _ready = false;
      _asking = false;
    });
    await _store.saveCfg();
  }

  Future<void> _state(VoidCallback change) async {
    setState(change);
    await _store.saveState();
  }

  Future<bool> _sure(String title, String text, String confirm) async =>
      await webSheet(context, kind: SheetKind.danger, title: title, text: text, confirm: confirm, cancel: 'إلغاء') == 'ok' && mounted;

  Map<int, Json> get _items => {for (final p in _s.products) intOf(p['id']): p};

  String _name(Map p) => p['custom'] == true ? str(p['name']) : _s.forms.dispName(p);

  NeedList _build() => needList(
        products: _s.products,
        st: _store.state,
        sales: NeedSales(_s.invoices.list, _items, _store.cfg, _s.today, ready: _ready, asked: _store.asked),
        orders: _orders,
        lowThreshold: _s.lowThreshold,
      );

  /// The orders with what has arrived since.
  List<Json> get _orders => receiveOrders(_store.orders, _s.purchases.data?.purchases ?? const <Json>[]);

  // ---------- the list ----------
  Widget _chip(String text) => Padding(padding: const EdgeInsets.only(top: 2), child: Text(text, style: css(12, FontWeight.w400, _mute, 18)));

  Widget _check(bool on, VoidCallback onTap, Key key) => GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? navy : Colors.white, borderRadius: BorderRadius.circular(7), border: Border.all(color: navy, width: 2)),
            child: on ? const WebIc('lu_check', size: 14, color: Colors.white) : null,
          ),
        ),
      );

  BoxDecoration _card([bool on = false]) => BoxDecoration(color: on ? const Color(0xFFF1F5F9) : Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: on ? navy : _line, width: on ? 2 : 1));

  Widget _row(NeedRow x, Map<int, Map<String, double>> prices, List<Json> products) {
    final p = x.p, id = intOf(p['id']), custom = p['custom'] == true, i = x.i;
    final sup = needSupplier(p);
    final info = i.rate > 0 ? 'يُباع ${(i.rate * 10).round() / 10} عبوة/يوم • يكفي ${i.left! < 1 ? 'أقل من يوم' : '${i.left!.floor()} يوماً'}' : (x.out ? 'نافدة' : 'كمية قليلة');
    final extra = <String>[
      if (i.onOrder > 0) 'قيد الطلب ${fmtNum(i.onOrder)}',
      if (i.near > .5) 'قريب الانتهاء ${fmtNum(i.near.round())}',
    ];
    if (!custom) {
      final cost = p['lastPurchase'] is Map ? floatOf((p['lastPurchase'] as Map)['cost']) : 0.0;
      if (cost > 0) extra.add('آخر كلفة ${fmtNum(cost)}');
      final sp = prices[id];
      if (sp != null && sp.length > 1) {
        final best = sp.entries.reduce((a, b) => b.value < a.value ? b : a);
        if (best.key != sup && (sup.isEmpty || sp[sup] == null || best.value < sp[sup]! * .97)) extra.add('الأرخص: ${best.key}');
      }
    }
    final alts = needAlternatives(p, products).take(2);
    final c = _qty.putIfAbsent(id, () => TextEditingController(text: '${x.qty}'));
    if (_store.state.qty[id] == null && c.text != '${x.qty}') c.text = '${x.qty}';
    return Container(
      key: Key('nd-row-$id'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
      decoration: _card(_sel.contains(id)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _check(_sel.contains(id), () => setState(() => _sel.contains(id) ? _sel.remove(id) : _sel.add(id)), Key('nd-pick-$id')),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: custom ? null : () => showItemSheet(context, '$id'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(_name(p), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14, FontWeight.w800, navy, 20)),
              if (custom)
                _chip('مادة خارج المخزن • مضافة يدوياً')
              else
                _chip(['المتوفر: ${stockLabel(p)}', info, if (sup.isNotEmpty) sup, if (x.manual && _tab != _Tab.mine) 'مضافة يدوياً'].join(' • ')),
              if (extra.isNotEmpty) _chip(extra.join(' • ')),
              for (final a in alts)
                GestureDetector(
                  onTap: () => showItemSheet(context, jsStr(a['id'])),
                  child: Text('بديل متوفر: ${_name(a)} (${stockLabel(a)})', style: css(12, FontWeight.w700, const Color(0xFF0F766E), 18)),
                ),
            ]),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 58,
          height: 44,
          child: TextField(
            key: Key('nd-qty-$id'),
            controller: c,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textAlign: TextAlign.center,
            style: css(16, FontWeight.w800, navy),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line, width: 1.5)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: navy, width: 1.5)),
            ),
            onTap: () => c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length),
            onChanged: (v) {
              final n = int.tryParse(v) ?? 0;
              if (n > 0) {
                _store.state.qty[id] = n;
              } else {
                _store.state.qty.remove(id);
              }
              unawaited(_store.saveState());
            },
          ),
        ),
        GestureDetector(
          key: Key('nd-x-$id'),
          behavior: HitTestBehavior.opaque,
          onTap: () => _remove(p),
          child: const Padding(padding: EdgeInsets.fromLTRB(6, 12, 4, 12), child: WebIc('lu_x', size: 18, color: Color(0xFFB91C1C))),
        ),
      ]),
    );
  }

  Future<void> _remove(Map p) async {
    final id = intOf(p['id']), mine = _tab == _Tab.mine;
    if (!await _sure(mine ? 'إزالة من قائمتك؟' : 'إزالة من القائمة؟', mine ? _name(p) : '${_name(p)}\nلن تُقترح مرة أخرى حتى تعيدها بالإضافة اليدوية.', 'نعم، إزالة')) return;
    await _state(() {
      if (!mine) _store.state.off.add(id);
      _store.state.drop(id);
      _sel.remove(id);
    });
  }

  Widget _button(String key, String label, VoidCallback? onTap, {bool on = false, Color color = navy}) => GestureDetector(
        key: Key(key),
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .45 : 1,
          child: Container(
            height: 44,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: on ? color : Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: color, width: 1.5)),
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13, FontWeight.w800, on ? Colors.white : color, 20)),
          ),
        ),
      );

  Widget _select(String key, String label, List<(String, String)> options, String now, ValueChanged<String> to) => Builder(
        builder: (at) => GestureDetector(
          key: Key(key),
          onTap: () async {
            dropFrom(at);
            final v = await dropList<String>(at, options, now, '$key-o');
            if (v != null && mounted) to(v.$1);
          },
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _line, width: 1.5)),
            child: Row(children: [
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13, FontWeight.w700, navy, 20))),
              const WebIc('lu_chevron_down', size: 16, color: _mute),
            ]),
          ),
        ),
      );

  Widget _switch(String key, String label, bool on, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(child: Text(label, style: css(13, FontWeight.w800, navy, 20))),
          WebSwitch(key: Key(key), on: on, onTap: onTap),
        ]),
      );

  /// A labelled choice of days or weeks.
  Widget _days(String key, String label, List<int> of, int now, String unit, ValueChanged<int> to, {String lead = ''}) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(label, style: css(12, FontWeight.w700, _mute, 18)),
        const SizedBox(height: 4),
        _select(key, '$lead$now $unit', [for (final v in of) ('$v', '$lead$v $unit')], '$now', (v) => to(int.parse(v))),
      ]);

  Widget _pair(Widget a, Widget b) => Padding(padding: const EdgeInsets.only(top: 8), child: Row(children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]));

  Widget _cfgBox(int hidden) {
    final c = _store.cfg;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: _card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          key: const Key('nd-cfg'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _settings = !_settings),
          child: Row(children: [
            const WebIc('lu_settings', size: 18, color: navy),
            const SizedBox(width: 8),
            Expanded(child: Text('متى تُعدّ المادة ناقصة؟', style: css(13, FontWeight.w800, navy, 20))),
            WebIc(_settings ? 'lu_chevron_up' : 'lu_chevron_down', size: 16, color: _mute),
          ]),
        ),
        if (_settings) ...[
          const SizedBox(height: 6),
          _switch('nd-counted', 'إظهار المواد المجرودة فقط', c.countedOnly, () => _cfg(() => c.countedOnly = !c.countedOnly)),
          if (hidden > 0 && c.countedOnly) _chip('مخفية الآن: ${fmtNum(hidden)} مادة غير مجرودة، لأن كمياتها غير موثوقة.'),
          _chip('المادة ناقصة إذا بقي منها ${_s.lowThreshold} عبوة أو أقل (الحد العام من الإعدادات، ولمادة بعينها حدّ خاص من «تعديل الصنف»).'),
          _chip('وتُعدّ ناقصة أيضاً إذا كان المتوفر الصالح مع قيد الطلب أقل من: معدل البيع اليومي × (مدة التوريد + أيام الأمان + مدة المراجعة).'),
          _pair(_days('nd-lead', 'مدة التوريد', const [1, 2, 3, 5, 7, 10, 14], c.lead, 'يوماً', (v) => _cfg(() => c.lead = v)),
              _days('nd-safe', 'أيام الأمان', const [0, 2, 3, 5, 7], c.safe, 'يوماً', (v) => _cfg(() => c.safe = v))),
          _pair(_days('nd-review', 'مدة المراجعة', const [3, 7], c.review, 'أيام', (v) => _cfg(() => c.review = v)),
              _days('nd-cover', 'مدة التغطية للطلب', const [7, 14, 21, 30], c.cover, 'يوماً', (v) => _cfg(() => c.cover = v))),
          _pair(_days('nd-weeks', 'قياس المبيعات', const [2, 4, 8, 12], c.weeks, 'أسبوعاً', (v) => _cfg(() => c.weeks = v), lead: 'آخر '),
              _days('nd-deadd', 'الراكدة بعد', const [60, 90, 120, 180], c.dead, 'يوماً', (v) => _cfg(() => c.dead = v))),
          const SizedBox(height: 6),
          _switch('nd-deadon', 'إخفاء المواد الراكدة من النواقص', c.deadOn, () => _cfg(() => c.deadOn = !c.deadOn)),
          _chip('المادة الراكدة: لا مبيعات لها خلال المدة المحددة. تظهر في تبويب «راكدة».'),
        ],
      ]),
    );
  }

  Widget _empty(String text) => Padding(padding: const EdgeInsets.symmetric(vertical: 36), child: Text(text, textAlign: TextAlign.center, style: css(14, FontWeight.w700, _mute, 22)));

  Widget _hint(String text) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(text, textAlign: TextAlign.center, style: css(12, FontWeight.w400, _mute, 18)));

  Widget _rowsPage(NeedList all) {
    final mine = _tab == _Tab.mine;
    final query = normSearch(_q.text), tokens = query.isEmpty ? const <String>[] : query.split(' ');
    final sups = {for (final x in all.rows) needSupplier(x.p)}.where((v) => v.isNotEmpty).toList()..sort();
    final none = all.rows.any((x) => needSupplier(x.p).isEmpty);
    final products = _s.products;
    final list = [
      for (final x in all.rows)
        if ((mine ? x.mine : x.auto) &&
            (!_noAlt || needAlternatives(x.p, products).isEmpty) &&
            (_sup.isEmpty || (_sup == '__none' ? needSupplier(x.p).isEmpty : needSupplier(x.p) == _sup)) &&
            (query.isEmpty || (x.p['custom'] == true ? tokens.every((t) => normSearch(x.p['name']).contains(t)) : searchScore(_s.indexOf(x.p), query, tokens) > 0)))
          x,
    ];
    final ids = {for (final x in all.rows) intOf(x.p['id'])};
    _sel.removeWhere((id) => !ids.contains(id));
    final allOn = list.isNotEmpty && list.every((x) => _sel.contains(intOf(x.p['id'])));
    final prices = supplierPrices(_s.purchases.data?.purchases ?? const <Json>[], _s.today);
    return Column(children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            if (mine) _hint('قائمة تختار موادها بنفسك: لا تتغير تلقائياً. يمكنك أيضاً إضافة مادة غير موجودة في المخزن.') else _cfgBox(all.hidden),
            Row(children: [
              Expanded(
                child: _select('nd-sup', _sup.isEmpty ? 'كل المذاخر' : (_sup == '__none' ? 'بلا مذخر معروف' : _sup),
                    [('', 'كل المذاخر'), for (final v in sups) (v, v), if (none) ('__none', 'بلا مذخر معروف')], _sup, (v) => setState(() => _sup = v)),
              ),
              const SizedBox(width: 8),
              _button('nd-add', '+ إضافة مادة', _add, on: true),
            ]),
            const SizedBox(height: 8),
            _switch('nd-noalt', 'إخفاء المواد التي لها بديل', _noAlt, () => setState(() => _noAlt = !_noAlt)),
            const SizedBox(height: 4),
            TextField(
              key: const Key('nd-search'),
              controller: _q,
              onChanged: (_) => setState(() {}),
              style: css(15, FontWeight.w700, navy),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                hintText: 'بحث في القائمة',
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line, width: 1.5)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: navy, width: 1.5)),
              ),
            ),
            const SizedBox(height: 6),
            Row(children: [
              _check(allOn, () => setState(() {
                    for (final x in list) {
                      allOn ? _sel.remove(intOf(x.p['id'])) : _sel.add(intOf(x.p['id']));
                    }
                  }), const Key('nd-all')),
              Text('تحديد الكل (${fmtNum(list.length)})', style: css(13, FontWeight.w800, navy, 20)),
            ]),
            const SizedBox(height: 4),
            for (final x in list) _row(x, prices, products),
            if (list.isEmpty) _empty(query.isNotEmpty ? 'لا توجد نتائج.' : (mine ? 'قائمتك فارغة. أضف موادك بالزر أعلاه.' : 'لا توجد مواد ناقصة')),
          ],
        ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        color: Colors.white,
        child: _button('nd-issue', _sel.isEmpty ? 'حدّد المواد لإصدار الطلب' : 'إصدار طلب بـ ${fmtNum(_sel.length)} مادة',
            _sel.isEmpty ? null : () => _issue([for (final x in all.rows) if (_sel.contains(intOf(x.p['id']))) x]), on: true),
      ),
    ]);
  }

  Widget _deadPage(NeedList all) => ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 12), children: [
        _hint('مواد نافدة أو قليلة لكن لم تُبَع منذ ${_store.cfg.dead} يوماً، فلا تُطلب تلقائياً. اضغط «أبقِ في النواقص» لمادة تريد طلبها رغم ذلك.'),
        for (final x in all.dead)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: _card(),
            child: Row(children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showItemSheet(context, jsStr(x.p['id'])),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(_name(x.p), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14, FontWeight.w800, navy, 20)),
                    _chip('المتوفر: ${stockLabel(x.p)} • بلا مبيعات منذ ${_store.cfg.dead} يوماً'),
                  ]),
                ),
              ),
              const SizedBox(width: 8),
              _button('nd-keep-${x.p['id']}', 'أبقِ في النواقص', () {
                unawaited(_state(() => _store.state.keep.add(intOf(x.p['id']))));
                webToast(context, 'تُطلب هذه المادة عند نقصها');
              }),
            ]),
          ),
        if (all.dead.isEmpty) _empty('لا توجد مواد راكدة.'),
      ]);

  Widget _ordersPage() {
    final orders = _orders;
    return ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 12), children: [
      for (final o in orders)
        GestureDetector(
          key: Key('nd-o-${o['no']}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => _view(str(o['id'])),
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: _card(),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('${o['no']} • ${str(o['supplier']).isEmpty ? 'بلا مذخر' : o['supplier']}', style: css(14, FontWeight.w800, navy, 20)),
                  _chip('${_dmy(str(o['date']))} • ${fmtNum((o['items'] as List).length)} مادة'),
                ]),
              ),
              Text(orderState(o, _store.cfg.lead, _s.today), style: css(12, FontWeight.w800, o['status'] == 'received' ? const Color(0xFF047857) : _brown, 18)),
            ]),
          ),
        ),
      if (orders.isEmpty) _empty('لم تُصدر أي طلبات بعد.'),
    ]);
  }

  static String _dmy(String iso) => iso.length < 10 ? iso : '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';

  // ---------- add, issue, view ----------
  Future<void> _add() async {
    final got = await Navigator.push<({int id, String name})>(context, MaterialPageRoute(builder: (_) => const _AddPage()));
    if (got == null || !mounted) return;
    final st = _store.state;
    await _state(() {
      var id = got.id;
      if (id == 0) {
        final key = normSearch(got.name);
        final old = st.custom.where((c) => normSearch(c.name) == key).firstOrNull;
        if (old == null) {
          st.cseq++;
          id = -st.cseq;
          st.custom.add((id: id, name: got.name));
        } else {
          id = old.id;
        }
        st.off.remove(id);
        st.qty.putIfAbsent(id, () => 1);
      } else {
        st.add(id);
      }
      _sel.add(id);
      _tab = _Tab.mine;
      _sup = '';
      _q.clear();
    });
    if (mounted) webToast(context, 'أُضيفت إلى القائمة');
  }

  Future<void> _issue(List<NeedRow> rows) async {
    if (rows.isEmpty) return;
    final groups = <String, List<NeedRow>>{};
    for (final x in rows) {
      (groups[needSupplier(x.p)] ??= []).add(x);
    }
    final multi = groups.length > 1;
    final got = await showDialog<({String supplier, String note})>(
      context: context,
      builder: (_) => _IssueDialog(
        count: rows.length,
        groups: multi ? {for (final e in groups.entries) e.key: e.value.length} : null,
        ask: !multi || groups.containsKey(''),
        guess: multi ? '' : (groups.keys.first.isNotEmpty ? groups.keys.first : (_sup == '__none' ? '' : _sup)),
      ),
    );
    if (got == null || !mounted) return;
    final made = <Json>[];
    var i = 0;
    for (final e in groups.entries) {
      _store.no++;
      made.add({
        'id': 'nd${_s.today.millisecondsSinceEpoch.toRadixString(36)}${_store.no}-${i++}',
        'no': 'ط-${'${_store.no}'.padLeft(4, '0')}',
        'date': isoDay(_s.today),
        'ts': _s.today.millisecondsSinceEpoch,
        'supplier': e.key.isNotEmpty ? e.key : got.supplier,
        'note': got.note,
        'status': 'sent',
        'items': [
          for (final x in e.value)
            {'pid': x.p['id'], 'name': _name(x.p), 'brand': str(x.p['brand']), 'qty': int.tryParse(_qty[intOf(x.p['id'])]?.text ?? '') ?? x.qty},
        ],
      });
    }
    setState(() {
      _store.orders = [...made, ..._store.orders];
      for (final x in rows) {
        final id = intOf(x.p['id']);
        _store.state.drop(id);
        _sel.remove(id);
        _qty.remove(id)?.dispose();
      }
      if (made.length > 1) _tab = _Tab.orders;
    });
    await _s.setPref('needNo', '${_store.no}');
    await _store.saveOrders();
    await _store.saveState();
    if (made.length == 1 && mounted) await _view(str(made.first['id']));
  }

  Future<void> _view(String id) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _OrderPage(store: _store, id: id)));
    if (mounted) setState(() {});
  }

  @override
  void deactivate() {
    unawaited(refreshNeedBadge(_s, force: true));
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final ready = s.ready && _loaded && s.isOwner;
    if (ready) unawaited(_ensure());
    final all = ready ? _build() : null;
    if (_tab == _Tab.dead && all != null && all.dead.isEmpty) _tab = _Tab.list;
    String n(String name, int? v) => v == null || v == 0 ? name : '$name (${fmtNum(v)})';
    final openOrders = ready ? _orders.where((o) => o['status'] != 'received').length : 0;
    return Scaffold(
      backgroundColor: _bg,
      bottomNavigationBar: BottomTabBar<_Tab>(
        tabs: [
          (_Tab.list, 'nd-t-list', 'lu_shopping_cart', n('النواقص', all?.rows.where((x) => x.auto).length)),
          (_Tab.mine, 'nd-t-mine', 'lu_clipboard_list', n('قائمتي', all?.rows.where((x) => x.mine).length)),
          if (all != null && all.dead.isNotEmpty) (_Tab.dead, 'nd-t-dead', 'lu_archive', n('راكدة', all.dead.length)),
          (_Tab.orders, 'nd-t-orders', 'lu_truck', n('الطلبات', openOrders)),
        ],
        on: _tab,
        onTap: (t) => setState(() => _tab = t),
      ),
      body: Column(children: [
        WebHeader(title: 'النواقص والطلبية', icon: const WebIc('lu_shopping_cart', size: 20, color: titleGrey), actions: headerTools(context)),
        Expanded(
          child: !s.isOwner
              ? _empty('قائمة النواقص للمدير فقط.')
              : all == null
                  ? const Center(child: CircularProgressIndicator(color: navy))
                  : switch (_tab) { _Tab.dead => _deadPage(all), _Tab.orders => _ordersPage(), _ => _rowsPage(all) },
        ),
      ]),
    );
  }
}

InputDecoration _field(String hint) => InputDecoration(
      isDense: true,
      hintText: hint,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line, width: 1.5)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: navy, width: 1.5)),
    );

/// A stock item, or a name that is not in the stock (id 0).
class _AddPage extends StatefulWidget {
  const _AddPage();
  @override
  State<_AddPage> createState() => _AddPageState();
}

class _AddPageState extends State<_AddPage> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final query = normSearch(_q.text), name = _q.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    var found = const <({Json p, int score})>[];
    if (query.isNotEmpty) {
      final tokens = query.split(' ');
      found = [for (final p in s.products) if (!truthy(p['arch'])) (p: p, score: searchScore(s.indexOf(p), query, tokens))].where((x) => x.score > 0).toList()..sort((a, b) => b.score - a.score);
    }
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        const WebHeader(title: 'إضافة مادة للقائمة', icon: WebIc('lu_plus', size: 20, color: titleGrey)),
        Padding(padding: const EdgeInsets.fromLTRB(14, 14, 14, 8), child: TextField(key: const Key('nd-add-q'), controller: _q, autofocus: true, onChanged: (_) => setState(() {}), style: css(15, FontWeight.w700, navy), decoration: _field('ابحث بالاسم أو الباركود').copyWith(filled: true, fillColor: Colors.white))),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14), children: [
            for (final x in found.take(15))
              GestureDetector(
                key: Key('nd-res-${x.p['id']}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.pop(context, (id: intOf(x.p['id']), name: '')),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _line)),
                  child: Row(children: [
                    Expanded(child: Text(s.forms.dispName(x.p), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14, FontWeight.w800, navy, 20))),
                    const SizedBox(width: 8),
                    Text(stockLabel(x.p), style: css(12, FontWeight.w400, _mute, 18)),
                  ]),
                ),
              ),
            if (name.isNotEmpty && found.isEmpty) ...[
              Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text('المادة غير موجودة في المخزن', textAlign: TextAlign.center, style: css(14, FontWeight.w700, _mute, 22))),
              webDialogButton('+ إضافة «$name» إلى القائمة', navy, Colors.white, () => Navigator.pop(context, (id: 0, name: name)), key: const Key('nd-add-custom')),
            ],
          ]),
        ),
      ]),
    );
  }
}

class _IssueDialog extends StatefulWidget {
  const _IssueDialog({required this.count, required this.groups, required this.ask, required this.guess});
  final int count;

  /// Items per warehouse, when there is more than one.
  final Map<String, int>? groups;
  final bool ask;
  final String guess;
  @override
  State<_IssueDialog> createState() => _IssueDialogState();
}

class _IssueDialogState extends State<_IssueDialog> {
  late final _sup = TextEditingController(text: widget.guess);
  final _note = TextEditingController();

  @override
  void dispose() {
    _sup.dispose();
    _note.dispose();
    super.dispose();
  }

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: Text(t, style: css(12, FontWeight.w800, _mute, 18)));

  @override
  Widget build(BuildContext context) {
    final g = widget.groups;
    return webDialogFrame(
      context,
      Padding(
        padding: const EdgeInsets.all(14),
        child: Column(key: const Key('nd-issue-dialog'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(g == null ? 'إصدار طلب شراء' : 'إصدار ${g.length} طلبات حسب المذخر', textAlign: TextAlign.center, style: css(18, FontWeight.w800, navy, 28)),
          Text('عدد المواد: ${widget.count}', textAlign: TextAlign.center, style: css(13, FontWeight.w400, _mute, 20)),
          if (g != null)
            for (final e in g.entries)
              Row(children: [
                Expanded(child: Text(e.key.isEmpty ? 'بلا مذخر معروف' : e.key, style: css(13, FontWeight.w800, navy, 22))),
                Text('${e.value} مادة', style: css(12, FontWeight.w400, _mute, 22)),
              ]),
          if (widget.ask) ...[
            _label(g == null ? 'المذخر' : 'مذخر المواد غير المعروف مذخرها'),
            TextField(key: const Key('nd-issue-sup'), controller: _sup, style: css(14, FontWeight.w700, navy), decoration: _field('اسم المذخر')),
          ],
          _label('ملاحظة (اختياري)'),
          TextField(key: const Key('nd-issue-note'), controller: _note, style: css(14, FontWeight.w400, navy), decoration: _field('مثال: التوصيل صباحاً')),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: webDialogButton('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context))),
            const SizedBox(width: 8),
            Expanded(child: webDialogButton(g == null ? 'إصدار الطلب' : 'إصدار الطلبات', wPop, Colors.white, () => Navigator.pop(context, (supplier: _sup.text.trim(), note: _note.text.trim())), key: const Key('nd-issue-ok'))),
          ]),
        ]),
      ),
    );
  }
}

/// One order: send, print, copy, received, delete.
class _OrderPage extends StatefulWidget {
  const _OrderPage({required this.store, required this.id});
  final NeedStore store;
  final String id;
  @override
  State<_OrderPage> createState() => _OrderPageState();
}

class _OrderPageState extends State<_OrderPage> {
  NeedStore get _store => widget.store;

  Future<void> _set(void Function(Json o) change) async {
    setState(() {
      for (final o in _store.orders) {
        if (o['id'] == widget.id) change(o);
      }
    });
    await _store.saveOrders();
  }

  Future<bool> _sure(String title, String text, String confirm, {SheetKind kind = SheetKind.question}) async =>
      await webSheet(context, kind: kind, title: title, text: text, confirm: confirm, cancel: 'إلغاء') == 'ok' && mounted;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final data = s.purchases.data;
    final o = receiveOrders(_store.orders, data?.purchases ?? const <Json>[]).where((x) => x['id'] == widget.id).firstOrNull;
    if (o == null) return const Scaffold(backgroundColor: _bg);
    final items = [for (final x in o['items'] as List) x as Map];
    final supplier = str(o['supplier']), date = _NeedsScreenState._dmy(str(o['date']));
    final meta = s.invMeta;
    final text = orderText(o, date, meta.phone);
    final done = o['status'] == 'received';

    Future<void> wa() async {
      final phone = supplier.isEmpty || data == null ? '' : waPhone(supplierRecord(data, supplier).phone);
      try {
        await _open.invokeMethod('open', {'url': 'https://wa.me/$phone?text=${Uri.encodeComponent(text)}'});
      } catch (_) {
        if (context.mounted) webToast(context, 'تعذر فتح واتساب. انسخ النص وأرسله', kind: SheetKind.warning);
      }
    }

    Widget act(String key, String label, VoidCallback onTap, {Color color = navy, bool on = false}) => GestureDetector(
          key: Key(key),
          onTap: onTap,
          child: Container(
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? color : Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: color, width: 1.5)),
            child: Text(label, style: css(13, FontWeight.w800, on ? Colors.white : color, 20)),
          ),
        );
    Widget pair(Widget a, Widget b) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Row(children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]));
    Widget head(String k, String v) => Expanded(child: Column(children: [Text(k, style: css(12, FontWeight.w400, _mute, 18)), Text(v, textAlign: TextAlign.center, style: css(14, FontWeight.w800, navy, 20))]));

    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        WebHeader(title: str(o['no']), icon: const WebIc('lu_truck', size: 20, color: titleGrey)),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(14), children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
              child: Row(children: [head('المذخر', supplier.isEmpty ? '—' : supplier), head('التاريخ', date), head('الحالة', orderState(o, _store.cfg.lead, s.today))]),
            ),
            if (str(o['note']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('ملاحظة: ${o['note']}', textAlign: TextAlign.center, style: css(12, FontWeight.w400, _mute, 18))),
            const SizedBox(height: 10),
            for (var i = 0; i < items.length; i++)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: _line.withValues(alpha: .6)))),
                child: Row(children: [
                  Text('${i + 1}', style: css(12, FontWeight.w400, _mute, 18)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(str(items[i]['name']), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(13, FontWeight.w800, navy, 20))),
                  const SizedBox(width: 8),
                  Text(intOf(items[i]['rcv']) > 0 ? 'استُلم ${fmtNum(intOf(items[i]['rcv']))} من ${fmtNum(intOf(items[i]['qty']))}' : 'الكمية ${fmtNum(intOf(items[i]['qty']))}', style: css(13, FontWeight.w800, navy, 20)),
                ]),
              ),
            const SizedBox(height: 14),
            pair(
              act('nd-wa', 'إرسال واتساب', wa, color: const Color(0xFF0F766E), on: true),
              act('nd-print', 'طباعة', () {
                unawaited(reportFor(context, [
                  const Block('shop', ['صيدلية الديوان']),
                  if (meta.addr.isNotEmpty) Block('line', [meta.addr]),
                  if (meta.phone.isNotEmpty) Block('line', ['هاتف: \u2066${meta.phone}\u2069']),
                  if (supplier.isNotEmpty) Block('line', ['إلى: $supplier']),
                  const Block('title', ['طلب شراء']),
                  Block('date', ['${o['no']} — $date']),
                  const Block('thead', ['#', 'المادة', 'الشركة', 'الكمية']),
                  for (var i = 0; i < items.length; i++) Block('tr', ['${i + 1}', '\u2066${str(items[i]['name'])}\u2069', str(items[i]['brand']), fmtNum(intOf(items[i]['qty']))]),
                  if (str(o['note']).isNotEmpty) Block('tfoot', ['ملاحظة: ${o['note']}', '\u0000', '\u0000', '\u0000']),
                ], title: str(o['no']), name: 'order-${_store.orders.indexWhere((x) => x['id'] == widget.id) + 1}'));
              }),
            ),
            pair(
              act('nd-copy', 'نسخ النص', () async {
                await Clipboard.setData(ClipboardData(text: text));
                if (context.mounted) webToast(context, 'تم النسخ');
              }),
              done
                  ? act('nd-reopen', 'إعادة فتح', () => _set((x) {
                        x['status'] = 'sent';
                        x['ts'] = s.today.millisecondsSinceEpoch;
                        for (final it in x['items'] as List) {
                          (it as Map)['rcv'] = 0;
                        }
                      }))
                  : act('nd-received', 'تم الاستلام', () async {
                      if (!await _sure('تأكيد الاستلام؟', 'تُعتبر كل مواد الطلب مستلمة، وتعود للقائمة إن بقيت ناقصة.', 'تم الاستلام')) return;
                      await _set((x) {
                        x['status'] = 'received';
                        for (final it in x['items'] as List) {
                          (it as Map)['rcv'] = it['qty'];
                        }
                      });
                    }, color: const Color(0xFF0F766E)),
            ),
            act('nd-del', 'حذف الطلب', () async {
              if (!await _sure('حذف هذا الطلب؟', '${o['no']} — $supplier\nتعود مواده للقائمة إن بقيت ناقصة. لا يمكن التراجع.', 'نعم، احذف', kind: SheetKind.danger)) return;
              _store.orders = [for (final x in _store.orders) if (x['id'] != widget.id) x];
              await _store.saveOrders();
              if (context.mounted) Navigator.pop(context);
            }, color: const Color(0xFFB91C1C)),
          ]),
        ),
      ]),
    );
  }
}
