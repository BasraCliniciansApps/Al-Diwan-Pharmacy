// «الملخص المالي» of the incoming «السجلات» tab: a copy of the web's
// #puPane-sum (ledger4.js lgInitSum, lgSumLoad, lgRenderSum, lgFinSaveField,
// lgSumViewSet; ledger4.js lgOptWrap).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/js.dart';
import '../../core/ledger.dart';
import '../../core/ledger_sum.dart';
import '../../core/print/summary.dart';
import '../../core/purchases.dart' show PurData;
import '../app_state.dart';
import '../list_edits.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../web/table.dart';
import 'print.dart' show summaryFor;
import 'purchase_month.dart';

const _mute = Color(0xFF5B6B82), _navy = Color(0xFF0F1C38), _ink = Color(0xFF111111), _field = Color(0xFF718096), _slate = Color(0xFF334155);
const _green = Color(0xFF047857), _red = Color(0xFFB91C1C), _gray = Color(0xFF64748B);

Color _col(num n) => n > 0 ? _green : n < 0 ? _red : _gray;
String _arrow(num n) => n > 0 ? 'lu_chevron_up' : n < 0 ? 'lu_chevron_down' : 'lu_square';

/// The year chosen, while the app runs (the web's select keeps its value until the page loads again).
final _lastYear = Expando<int>('sum year');

/// What lgSumLoad already brought (window.__exInvFrom, __exInvAt).
String? _invFrom;
int _invAt = 0;

class PurchaseSum extends StatefulWidget {
  const PurchaseSum({super.key});

  /// The parity audit turns the app's own rows and tables off, to compare the
  /// rest of the screen with the web's.
  static bool webOnly = false;

  @override
  State<PurchaseSum> createState() => _PurchaseSumState();
}

class _PurchaseSumState extends State<PurchaseSum> {
  bool _open = false, _ready = false;
  int _year = 0;
  final _margin = TextEditingController(), _opening = TextEditingController(), _closing = TextEditingController();
  final _fMargin = FocusNode(), _fOpening = FocusNode(), _fClosing = FocusNode();

  /// The settings card as last drawn (lgsSet): its year and its placeholders.
  int _setYear = 0;
  String _hintOpen = '0', _hintClose = '';

  /// The notes under its fields (v1279, v1280): the margin's year, where the
  /// opening comes from, the warnings, and whether «اعتماد الجرد الأخير الحالي» shows.
  String _mgNote = '', _openSrc = '';
  List<String> _warns = const [];
  bool _commitBtn = false;
  final _was = <FocusNode, String>{};

  /// The settings as saved here, until the server's copy has them.
  Json? _local;

  /// lgSumLoad's year that could not be loaded: not tried again while here.
  String _failed = '';

  /// LG_SUMV, kept on this phone (diwanSumView).
  Json _view = {};
  String _loading = '';

  @override
  void initState() {
    super.initState();
    for (final (f, c, k) in [(_fMargin, _margin, 'margin'), (_fOpening, _opening, 'opening'), (_fClosing, _closing, 'closing')]) {
      f.addListener(() {
        if (f.hasFocus) {
          _was[f] = c.text;
        } else if (_was[f] != c.text) {
          _save(k, c.text);
        }
      });
    }
    Future(() async {
      final s = AppScope.read(context);
      Json o = {}, v = {};
      try {
        o = (jsonDecode(await s.db.getDevice('lg_opts') ?? '{}') as Map).cast<String, dynamic>();
      } catch (_) {}
      try {
        v = (jsonDecode(await s.db.getDevice('diwanSumView') ?? '{}') as Map).cast<String, dynamic>();
      } catch (_) {}
      if (!mounted) return;
      // lgFillYears, then lgOptRestore: the year chosen before (kept on this
      // phone), while it is in the list; else this year
      final kept = _lastYear[s] ?? parseIntJs(o['lgsYear']);
      final pd = s.purchases.data;
      _year = kept != null && pd != null && _years(s.today.year, finOf(pd), pd).contains(kept) ? kept : s.today.year;
      setState(() {
        _view = v;
        _ready = true;
      });
    });
  }

  /// A value's JSON with its keys in order: the server may keep them in another.
  static String _canon(Object? v) => v is Map
      ? '{${([...v.keys.map((k) => '$k')]..sort()).map((k) => '${jsonEncode(k)}:${_canon(v[k])}').join(',')}}'
      : v is List
          ? '[${v.map(_canon).join(',')}]'
          : jsonEncode(v);

  /// Leaving with a field still being written in: its change is kept (the web's onchange on blur).
  @override
  void deactivate() {
    final s = AppScope.read(context);
    for (final (f, c, k) in [(_fMargin, _margin, 'margin'), (_fOpening, _opening, 'opening'), (_fClosing, _closing, 'closing')]) {
      if (f.hasFocus && _was[f] != c.text && _setYear != 0) {
        _was[f] = c.text;
        final year = _setYear, value = _value(k, c.text);
        s.busy(() => s.finSave(year, k, value));
      }
    }
    super.deactivate();
  }

  @override
  void dispose() {
    for (final c in [_margin, _opening, _closing]) {
      c.dispose();
    }
    for (final f in [_fMargin, _fOpening, _fClosing]) {
      f.dispose();
    }
    super.dispose();
  }

  /// lgFillYears: next year down to the oldest year with data, at least three back.
  static List<int> _years(int nowY, Json fin, PurData d) {
    var min = nowY - 3;
    void seen(Object? v) {
      final t = str(v);
      final y = parseIntJs(t.length > 4 ? t.substring(0, 4) : t) ?? 0;
      if (y >= 2000 && y <= nowY + 1 && y < min) min = y;
    }

    if (fin['byYear'] is Map) (fin['byYear'] as Map).keys.forEach(seen);
    for (final e in d.ledger) {
      seen(e['date']);
    }
    for (final r in d.purchases) {
      seen(r['date']);
    }
    return [for (var y = nowY + 1; y >= min; y--) y];
  }

  bool _on(String k) => _view[k] != false;

  /// lgRenderSum(): the settings card drawn again for [year].
  void _fill(AppState s, int year, Json fin, SumCalc c) {
    _setYear = year;
    final y = c.y;
    String v(Object? x) => x == null || x == '' ? '' : jsStr(x);
    final mg = marginOf(fin, year);
    _margin.text = _jsNum(mg.v);
    _opening.text = v(y['opening']);
    _closing.text = v(y['closing']);
    _hintOpen = c.opening != 0 ? '${jsRound(c.opening)}' : '0';
    _hintClose = 'تلقائي: ${fmtNum(jsRound(c.autoClosing))}';
    final by = fin['byYear'] is Map ? fin['byYear'] as Map : const {};
    final pv = by['${year - 1}'] is Map ? by['${year - 1}'] as Map : const {};
    bool has(Object? x) => x != null && x != '';
    final nowY = s.today.year, busy = c.r > 0 || c.p > 0;
    _openSrc = has(y['opening']) ? 'الرصيد السابق: مدخل يدوياً.' : has(pv['closing']) ? 'الرصيد السابق: مأخوذ من الجرد الأخير المحفوظ لسنة ${year - 1}.' : '';
    _warns = [
      if (!has(y['opening']) && !has(pv['closing']) && busy) 'الرصيد السابق غير محفوظ: يُحسب صفراً، فيظهر الربح أعلى من حقيقته. أدخل الرصيد السابق أو احفظ الجرد الأخير لسنة ${year - 1}.',
      if (!has(y['closing']) && busy && year < nowY) 'انتهت هذه السنة والجرد الأخير غير محفوظ: القيمة التلقائية تتغير مع حركة المخزن فتتغير نتيجة السنة. احفظ الجرد الأخير.',
      if (!has(y['closing']) && busy && year == nowY && s.today.month == 12 && s.today.day >= 25) 'اقتربت نهاية السنة: احفظ الجرد الأخير في آخر يوم منها حتى يبقى رصيداً سابقاً للسنة القادمة.',
    ];
    _mgNote = mg.from == year ? '' : '${mg.from != 0 ? 'هامش الربح مأخوذ من سنة ${mg.from}.' : 'هامش الربح هو القيمة الافتراضية أو الهامش المحفوظ سابقاً.'} عدّله ليُحفظ لهذه السنة وحدها.';
    _commitBtn = !has(y['closing']);
  }

  /// A number as JavaScript writes it: 30, 12.5.
  static String _jsNum(double v) => v == v.truncateToDouble() && v.abs() < 1e15 ? '${v.toInt()}' : '$v';

  /// lgSumLoad: the year's invoices, once in half an hour.
  void _load(AppState s, int year) {
    if (year < 2000 || year > 2100) return;
    final fr = '$year-01-01';
    if (_invFrom != null && _invFrom!.compareTo(fr) <= 0 && DateTime.now().millisecondsSinceEpoch - _invAt < 30 * 60000) return;
    if (_loading == fr || _failed == fr) return;
    _loading = fr;
    Future(() async {
      final ok = await s.busy(() => s.invoices.loadSince(fr));
      if (ok) {
        _invFrom = fr;
        _invAt = DateTime.now().millisecondsSinceEpoch;
      } else if (mounted) {
        _failed = fr;
        webToast(context, 'تعذر تحميل فواتير السنة — الربح الفعلي المعروض قد يكون ناقصاً', kind: SheetKind.danger);
      }
      _loading = '';
      if (mounted) setState(() {});
    });
  }

  String get _summary => ['$_year', _margin.text, _opening.text, _closing.text].where((t) => t.isNotEmpty).join(' • ');

  /// lgFinCommitClose: the stock's value now kept as the year's stocktake.
  Future<void> _commit(int year) async {
    final s = AppScope.read(context);
    final v = jsRound(stockSaleValue(s.products));
    if (!(v > 0)) {
      await webAlert(context, 'لا توجد قيمة للحفظ', text: 'قيمة المخزن الحالية صفر.', info: true);
      return;
    }
    // askSure: the warning sheet, its red button
    final ok = await webSheet(context, kind: SheetKind.danger, title: 'اعتماد الجرد الأخير لسنة $year', text: 'سيُحفظ المبلغ ${fmtNum(v)} د.ع كجرد أخير لهذه السنة، ولن يتغير مع حركة المخزن. يمكنك تعديله لاحقاً.', confirm: 'اعتماد', cancel: 'رجوع');
    if (ok != 'ok' || !mounted) return;
    setState(() => _local = finWith(_local ?? finOf(s.purchases.data!), year, 'closing', v));
    final why = await s.busy(() => s.finSave(year, 'closing', v));
    if (!mounted) return;
    if (why != null) {
      setState(() => _local = null);
      await webAlert(context, why);
      return;
    }
    // lgRenderSum(false): the settings drawn again
    setState(() => _setYear = 0);
    webToast(context, 'تم الحفظ', kind: SheetKind.info, ms: 1800);
  }

  // ---- the writes ----

  /// An input type=number's value: Arabic digits and a decimal comma read as
  /// the web's keyboard gives them; anything else is no number (the web's '').
  static double? _num(String t) {
    final n = String.fromCharCodes(t.trim().runes.map((c) => c >= 0x0660 && c <= 0x0669 ? c - 0x0660 + 0x30 : (c >= 0x06F0 && c <= 0x06F9 ? c - 0x06F0 + 0x30 : c))).replaceAll(RegExp('[,٫]'), '.');
    if (!RegExp(r'^[-+]?(\d+\.?\d*|\.\d+)$').hasMatch(n)) return null;
    final v = double.parse(n);
    return v.isFinite ? v : null;
  }

  static Object _plain(double v) => v == v.truncateToDouble() && v.abs() < 1e15 ? v.toInt() : v;

  /// What lgFinSaveField gets: parseFloat(v)||0 for the margin, '' or the number for the stocktakes.
  static Object _value(String k, Object v) => switch (k) {
        'margin' => _plain(_num('$v') ?? 0),
        'opening' || 'closing' => _num('$v') == null ? '' : _plain(_num('$v')!),
        _ => v,
      };

  Future<void> _save(String k, Object v) async {
    final s = AppScope.read(context);
    final year = _setYear;
    final value = _value(k, v);
    // the box shows what is kept (an input type=number has no other text)
    final box = switch (k) { 'margin' => _margin, 'opening' => _opening, 'closing' => _closing, _ => null };
    if (box != null && box.text != '$value') box.text = '$value';
    // shown at once, as the web's local copy; the server's own when it comes
    setState(() => _local = finWith(_local ?? finOf(s.purchases.data!), year, k, value));
    final why = await s.busy(() => s.finSave(year, k, value));
    if (!mounted) return;
    if (why != null) {
      setState(() => _local = null);
      await webAlert(context, why);
    }
  }

  Future<void> _setView(String k, bool on) async {
    setState(() => _view = {..._view, k: on});
    await AppScope.read(context).db.setDevice('diwanSumView', jsonEncode(_view));
  }

  /// One of the five tables: a grey head with its title, its value under it.
  /// Each stays on one line.
  Widget _box(SumBox b) {
    const line = BorderSide(color: Color(0xFF94A3B8));
    Widget one(String t, TextStyle st) => Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1, softWrap: false, style: st)));
    return Container(
      key: Key('sm-box-${b.key}'),
      margin: const EdgeInsets.only(top: 10),
      decoration: const BoxDecoration(border: Border.fromBorderSide(line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: 34,
          decoration: const BoxDecoration(color: Color(0xFFE2E8F0), border: Border(bottom: line)),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: one(b.title, css(13.12, FontWeight.w800, _navy, 19.68)),
        ),
        for (final (name, amount) in b.rows) _pair(name, amount, css(14, FontWeight.w700, _ink, 21), line),
        if (b.rows.isEmpty)
          SizedBox(height: 36, child: one(b.value, css(16, FontWeight.w900, _ink, 24)))
        else
          _pair('المجموع', b.value, css(15, FontWeight.w900, _ink, 22), null),
      ]),
    );
  }

  /// A name and the amount facing it, each on one line.
  Widget _pair(String name, String amount, TextStyle st, BorderSide? under) {
    Widget cell(String t, Alignment at) => FittedBox(fit: BoxFit.scaleDown, alignment: at, child: Text(t, maxLines: 1, softWrap: false, style: st));
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(border: under == null ? null : Border(bottom: under)),
      child: Row(children: [
        Expanded(child: cell(name, Alignment.centerRight)),
        const SizedBox(width: 10),
        cell(amount, Alignment.centerLeft),
      ]),
    );
  }

  /// The tables switched on.
  List<SumBox> _boxes(int year, SumData d, SumCalc c, Json fin) => PurchaseSum.webOnly ? const [] : [for (final b in sumBoxes(year, d, c, fin)) if (_on(b.key)) b];

  /// «طباعة»: the sheet as shown, with the tables whose switch is on.
  Future<void> _print(int year, SumData d, SumCalc c, Json fin) => summaryFor(
        context,
        summaryDoc(
          year,
          d,
          c,
          AppScope.read(context).invMeta,
          columns: [for (final (k, _) in sumViews.take(4)) if (_on(k)) k],
          boxes: _boxes(year, d, c, fin),
          results: _on('res'),
          actual: _on('act'),
        ),
        year,
      );

  // ---- the settings (lgsSet) ----

  Widget _input(TextEditingController c, FocusNode f, String key, String hint) => SizedBox(
        height: 48,
        child: TextField(
          key: Key(key),
          controller: c,
          focusNode: f,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[-+0-9\u0660-\u0669\u06F0-\u06F9.,٫]'))],
          style: css(16, FontWeight.w400, _navy, 24),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint.isEmpty ? null : hint,
            hintStyle: css(16, FontWeight.w400, const Color(0xFF757575), 24),
            hintMaxLines: 1,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            filled: true,
            fillColor: Colors.white,
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _field)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
          ),
          onSubmitted: (_) => f.unfocus(),
          onTapOutside: (_) => f.unfocus(),
          onChanged: (_) => setState(() {}),
        ),
      );

  /// A label of .lg-grid over its input.
  Widget _grid(String label, Widget input) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 18.23, child: Text(label, style: css(12.16, FontWeight.w800, const Color(0xFF475569), 18.23))),
        const SizedBox(height: 4),
        input,
      ]);

  /// .pu-chk: the switch, then its words.
  Widget _chk(String key, String label, bool on, VoidCallback onTap) => GestureDetector(
        key: Key(key),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(children: [
            WebSwitch(on: on, onTap: onTap),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: css(13.12, FontWeight.w700, _slate, 19.69))),
          ]),
        ),
      );

  Widget _note(String t, {double size = 40 / 3, String? key, bool warn = false}) => Padding(
        key: key == null ? null : Key(key),
        padding: const EdgeInsets.only(top: 8),
        child: _Lines(t, css(size, warn ? FontWeight.w800 : FontWeight.w400, _mute, size * 1.7)),
      );

  Widget _head(String t) => Padding(padding: const EdgeInsets.only(bottom: 8), child: SizedBox(height: 24, child: Text(t, style: css(16, FontWeight.w800, _ink, 24))));

  Widget _settings(int year, Json fin, Json y) {
    Widget pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);
    Widget chk(String k, String label) => _chk('sm-$k', label, truthy(y[k]), () => _save(k, !truthy(y[k])));
    return Padding(
      key: const Key('sm-set'),
      padding: const EdgeInsets.only(top: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _head('إعدادات حساب الربح لسنة $year'),
        pair(_grid('هامش الربح %', _input(_margin, _fMargin, 'sm-margin', '30')), _grid('الرصيد السابق (بيع)', _input(_opening, _fOpening, 'sm-open', _hintOpen))),
        const SizedBox(height: 8),
        pair(_grid('الجرد الأخير (بيع)', _input(_closing, _fClosing, 'sm-close', _hintClose)), const SizedBox()),
        if (_mgNote.isNotEmpty) _note(_mgNote, key: 'sm-mgnote'),
        if (_openSrc.isNotEmpty) _note(_openSrc, key: 'sm-opensrc'),
        for (final (i, w) in _warns.indexed) _note(w, key: 'sm-warn-$i', warn: true),
        if (_commitBtn)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: IntrinsicWidth(
                  child: Box(
                key: const Key('sm-commit'),
                height: 48,
                radius: 12,
                color: Colors.white,
                border: const Color(0xFFCBD5E1),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                onTap: () => _commit(year),
                // .lg-warn's red gives way to .lg-note's grey on the web; the button is .bill-tb-btn's 13.6 px
                child: Text('اعتماد الجرد الأخير الحالي', style: css(13.6, FontWeight.w800, _navy, 20.4)),
              ),)
            ),
          ),
        chk('incDisc', 'احتساب خصومات التسديد كربح'),
        chk('incUnrec', 'طرح المردود غير المقطوع من كلفة المباع'),
        chk('incXfer', 'طرح المواد المرسلة للصيدليات الأخرى (الصافي) من كلفة المباع'),
        _note('اترك «مبلغ الجرد الأخير» فارغاً ليُحسب تلقائياً من المخزن الحالي (الكمية × سعر البيع). الرصيد السابق يؤخذ تلقائياً من جرد السنة السابقة إن كان محفوظاً.'),
        _head('ما يظهر في الجدول والطباعة'),
        // the note's margin and the heading's fall together
        Text('أعمدة الشهر والطلبيات الصافية والمقبوض تظهر دائماً.', style: css(40 / 3, FontWeight.w400, _mute, 40 / 3 * 1.7)),
        // the app's order (Saad 1/1/2027): its tables, the year's results, the actual profit
        for (final (k, l) in PurchaseSum.webOnly ? sumViews : [...sumViews.where((v) => v.$1 != 'res' && v.$1 != 'act'), ...sumBoxViews, ...sumViews.where((v) => v.$1 == 'res'), ...sumViews.where((v) => v.$1 == 'act')]) _chk('sm-v-$k', l, _on(k), () => _setView(k, !_on(k))),
      ]),
    );
  }

  Widget _filters(AppState s, int year, Json fin, Json y) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: regField(
              'السنة',
              regSelect('$year', key: const Key('sm-year'), onTap: () async {
                final list = _years(s.today.year, fin, s.purchases.data!);
                final v = await regChoose(context, [for (final y in list) (y, '$y')], year, 'sm-year');
                // onchange: lgRenderSum(), the settings drawn again
                if (v != null && v != _year) {
                  setState(() {
                    _year = v;
                    _lastYear[s] = v;
                    lgOptPut(s.db, {'lgsYear': '$v'});
                    _setYear = 0;
                  });
                }
              }),
            ),
          ),
          const SizedBox(width: 8),
          const Expanded(child: SizedBox()),
        ]),
        const SizedBox(height: 12),
        _settings(year, fin, y),
      ]);

  // ---- the sheet (lgsBody) ----

  WCell _td(String t, int nth, {bool foot = false}) => WCell(t,
      bg: foot ? const Color(0xFFEEF2F8) : null,
      weight: foot ? FontWeight.w900 : FontWeight.w400,
      nowrap: nth >= 4,
      minWidth: nth == 3 ? 64 : 0,
      pad: foot ? const EdgeInsets.all(6) : const EdgeInsets.symmetric(horizontal: 3, vertical: 5));

  Widget _months(SumData d) {
    final opt = [for (final (k, _) in sumViews.take(4)) if (_on(k)) k];
    return WebTable(key: const Key('sm-months'), [
      WRow([regTh('الشهر'), regTh('الطلبيات الصافية'), regTh('المقبوض'), for (final k in opt) regTh(sumHeads[k]!)]),
      for (final x in d.months)
        WRow([
          _td(lgMonthLabel(x.m), 1),
          _td(fmtNum(x.ord), 2),
          _td(fmtNum(x.recv), 3),
          for (final (i, k) in opt.indexed) _td(x.of(k) != 0 ? fmtNum(x.of(k)) : '', 4 + i),
        ]),
      WRow([
        _td('المجموع', 1, foot: true),
        _td(fmtNum(sumTotal(d, 'ord')), 2, foot: true),
        _td(fmtNum(sumTotal(d, 'recv')), 3, foot: true),
        for (final (i, k) in opt.indexed) _td(fmtNum(sumTotal(d, k)), 4 + i, foot: true),
      ], key: const Key('sm-foot')),
    ]);
  }

  WCell _c(String t, {int bold = 0, Color color = _ink, bool all = false}) =>
      WCell(t, boldTo: all ? t.length : bold, color: color, minWidth: 0);

  /// An arrow (1em, as .ic-chevron-up) before the number.
  WCell _arrowCell(num n, String t) {
    final st = css(12, FontWeight.w400, _col(n), 18);
    final tp = TextPainter(text: TextSpan(text: ' $t', style: st), textDirection: TextDirection.rtl, maxLines: 1)..layout();
    final w = 12 + 1.92 + tp.width;
    tp.dispose();
    return WCell('',
        childWidth: w,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: .96), child: WebIc(_arrow(n), size: 12, color: _col(n))),
          Text(' $t', style: st),
        ]));
  }

  WRow _r(WCell a, WCell b) => WRow([a, b]);

  Widget _results(SumCalc c) {
    const cogs = 'كلفة البضاعة المباعة';
    final l = sumResultLines(c);
    WRow row(int i, {int bold = 0, bool all = false, Color color = _ink}) => _r(_c(l[i].$1, bold: bold, all: all && i != 3), _c(l[i].$2, all: all, color: color));
    return WebTable(key: const Key('sm-res'), [
      WRow([WCell('نتائج السنة', span: 2, weight: FontWeight.w700, color: Colors.white, bg: _navy, line: _navy, nowrap: true)]),
      row(0),
      row(1),
      row(2),
      row(3, bold: cogs.length, all: true),
      row(4),
      row(5, all: true, color: _col(c.profit)),
      row(6),
      _r(_c(l[7].$1), _arrowCell(c.growth, l[7].$2)),
      row(8, color: _col(c.growth)),
    ]);
  }

  Widget _actual(SumData d) {
    final sb = d.sales, prof = sumTotal(d, 'profitB'), rev = sb.by.values.fold(0.0, (a, e) => a + e.rev);
    final head = 'الربح (سعر البيع − سعر الشراء وقت الإصدار)';
    return WebTable(key: const Key('sm-act'), [
      WRow([WCell('الربح الفعلي من فواتير البيع المسجّلة في التطبيق', span: 2, weight: FontWeight.w700, color: Colors.white, bg: _navy, line: _navy, nowrap: true)]),
      if (sb.cnt > 0) ...[
        _r(_c('عدد الفواتير'), _c('${sb.cnt}')),
        _r(_c('صافي المبيعات'), _c(fmtNum(rev))),
        _r(_c(head, all: true), _c(fmtNum(jsRound(prof)), all: true, color: _col(prof))),
        if (sb.miss > 0) WRow([WCell('${sb.miss} سطر بلا سعر شراء لم يدخل في الربح.', span: 2, weight: FontWeight.w600, color: _mute)]),
      ] else
        WRow([WCell('لا توجد فواتير بيع صادرة في هذه السنة.', span: 2)]),
    ]);
  }

  /// .lg-verdict: the year's word, its arrow and its amount.
  Widget _verdict(SumCalc c) {
    final col = _col(c.profit);
    final st = css(14.72, FontWeight.w900, col, 18.04);
    InlineSpan ic(String name, double size, double drop) => WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14.72 * .08),
            child: Transform.translate(offset: Offset(0, drop), child: WebIc(name, size: size, color: col)),
          ),
        );
    final word = c.profit > 0 ? 'الصيدلية رابحة' : c.profit < 0 ? 'الصيدلية خاسرة' : 'متعادلة';
    return Container(
      key: const Key('sm-verdict'),
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: col, width: 2), borderRadius: BorderRadius.circular(14)),
      child: Text.rich(
        TextSpan(style: st, children: [
          if (c.profit > 0) ...[ic('lu_circle_check', 14.72 * 1.2, 14.72 * .24), const TextSpan(text: ' ')],
          if (c.profit < 0) ...[ic('lu_triangle_alert', 14.72 * 1.2, 14.72 * .24), const TextSpan(text: ' ')],
          TextSpan(text: '$word — '),
          ic(_arrow(c.profit), 14.72, 14.72 * .16),
          TextSpan(text: ' ${fmtNum(jsRound(c.profit).abs())} د.ع (${(c.pct * 100).toStringAsFixed(1)}% من المقبوض)'),
        ]),
        textAlign: TextAlign.center,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final pd = s.purchases.data;
    if (pd == null || !_ready) return const SizedBox.shrink();
    // a year no longer in the list goes back to this one (lgFillYears)
    if (!_years(s.today.year, finOf(pd), pd).contains(_year)) _year = s.today.year;
    final year = _year;
    final d = sumData(pd, year, s.invoices.list, now: s.today);
    final server = finOf(pd);
    // the server's copy has caught up with what was saved here
    if (_local != null && _canon(_local!['margin']) == _canon(server['margin']) && _canon(_local!['byYear']) == _canon(server['byYear'])) _local = null;
    final fin = _local ?? server;
    final c = sumCalc(year, d, fin, stockSaleValue(s.products));
    if (_setYear != year) _fill(s, year, fin, c);
    if ('$year'.length == 4) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _load(s, year) : null);
    final hasOpt = sumViews.take(4).any((v) => _on(v.$1));
    return LayoutBuilder(
      builder: (cx, box) => SingleChildScrollView(
        key: const Key('sm-list'),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight + 27),
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, 14, 10, 63.8 + MediaQuery.paddingOf(context).bottom),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              regHead('جداول الملخص المالي', 'الربح والنمو والحساب الختامي'),
              const SizedBox(height: 10),
              RegOpts(open: _open, summary: _summary, onToggle: () => setState(() => _open = !_open), child: _filters(s, year, fin, c.y)),
              const SizedBox(height: 10),
              regActions(context, onPrint: () => _print(year, d, c, fin)),
              const SizedBox(height: 10),
              regSheet(key: const Key('sm-sheet'), [
                RegLetterhead(title: 'جداول الملخص المالي', sub: '$year'),
                _months(d),
                if (hasOpt) _note('المقبوض = وصولات الحسابات • غير مقطوع = مردود لم يُخصم من كشف • مرسل = صافي المواد المرسلة لصيدليات أخرى • تالف = منتهي وتالف بسعر الشراء • بونص = بسعر البيع.', size: 14.72 * 5 / 6),
                // the web: results, actual profit, verdict. The app: its tables, results, verdict, actual profit.
                if (PurchaseSum.webOnly) ...[
                  if (_on('res')) _results(c),
                  if (_on('act')) _actual(d),
                ] else ...[
                  for (final b in _boxes(year, d, c, fin)) _box(b),
                  if (_on('res')) ...[const SizedBox(height: 10), _results(c)],
                ],
                if (_on('res') && !(c.r <= 0 && c.p == 0)) _verdict(c),
                if (!PurchaseSum.webOnly && _on('act')) ...[const SizedBox(height: 10), _actual(d)],
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Text as tall as its lines (line-height 1.7 is 22.67 px): Flutter rounds a
/// paragraph's height up to the whole pixel, and the notes under one another
/// would drift a pixel each.
class _Lines extends StatelessWidget {
  const _Lines(this.text, this.style);
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (c, box) {
        final tp = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.rtl, textScaler: MediaQuery.textScalerOf(c))..layout(maxWidth: box.maxWidth);
        final n = tp.computeLineMetrics().length;
        tp.dispose();
        return SizedBox(height: n * style.fontSize! * style.height!, child: OverflowBox(alignment: Alignment.topCenter, maxHeight: double.infinity, child: Text(text, style: style)));
      });
}
