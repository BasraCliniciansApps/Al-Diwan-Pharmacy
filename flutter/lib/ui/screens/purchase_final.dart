// «الحسابات الختامية السنوية» (app only, Saad 1/1/2027), under «جداول
// الملخص المالي»: the year's income statement (core/final_accounts.dart). An estimated
// figure carries a badge. Read only.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/count_cost.dart';
import '../../core/final_accounts.dart';
import '../../core/js.dart';
import '../../core/ledger_sum.dart' show finOf, stockSaleValue, sumCalc, sumData;
import '../../core/print/final.dart';
import '../../data/count_lists.dart';
import '../app_state.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/switch.dart';
import 'print.dart' show finalFor;
import '../widgets/common.dart';
import 'purchase_month.dart' show RegLetterhead, regChoose, regSelect, regSheet;

const _navy = Color(0xFF0F1C38), _mute = Color(0xFF5B6B82), _ink = Color(0xFF111111);
const _green = Color(0xFF047857), _red = Color(0xFFB91C1C);
const _line = BorderSide(color: Color(0xFF94A3B8));

const consignLabel = 'احتساب مبالغ الأدوية والمستلزمات المناقلة إلى الصيدليات الأخرى';

class PurchaseFinal extends StatefulWidget {
  const PurchaseFinal({super.key});
  @override
  State<PurchaseFinal> createState() => _PurchaseFinalState();
}

class _PurchaseFinalState extends State<PurchaseFinal> {
  int _year = 0;
  bool _consignNow = false;
  int _from = 1, _to = 12;
  SavedCounts _counts = (lists: const [], snaps: const [], fresh: false);

  /// «fa_count_<year>»: '' estimate, 'stock', 'list:<id>', 'snap:<id>';
  /// not chosen: the saved count nearest the year's end.
  final _chosen = <int, String>{};

  /// «fa_margin_<year>»: the estimate's profit share in percent, for this
  /// statement only; not chosen: the one of «جداول الملخص المالي».
  final _percent = <int, int>{};
  bool _open = false;

  bool get _whole => _from == 1 && _to == 12;
  String get _title => _whole ? 'الحسابات الختامية السنوية' : 'حسابات الفترة';
  String get _period => _whole ? '$_year' : 'من شهر $_from إلى شهر $_to سنة $_year';

  Future<void> _month(bool first) async {
    final v = await regChoose<int>(context, [for (var m = 1; m <= 12; m++) (m, 'شهر $m')], first ? _from : _to, first ? 'fa-from' : 'fa-to');
    if (v == null || !mounted) return;
    // the other end follows, so the period never runs backwards
    setState(() {
      if (first) {
        _from = v;
        if (_to < v) _to = v;
      } else {
        _to = v;
        if (_from > v) _from = v;
      }
    });
  }

  Future<void> _excel(List<FinalSection> sections, List<String> missing) async {
    final s = AppScope.read(context);
    final name = 'final-accounts-$_year${_whole ? '' : '-$_from-$_to'}';
    try {
      final path = await s.printer.write(name, utf8.encode(finalCsv(sections, title: '$_title $_period', missing: missing)), ext: 'csv');
      final saved = await s.printer.save(path, name, ext: 'csv', mime: 'text/csv');
      if (saved && mounted) await webAlert(context, 'حُفظ الملف', info: true);
    } catch (_) {
      if (mounted) await webAlert(context, 'تعذّر حفظ الملف', info: true);
    }
  }

  Widget _action(String key, String label, String icon, VoidCallback onTap) => Expanded(
        child: Box(
          key: Key(key),
          height: 44,
          radius: 12,
          color: Colors.white,
          border: const Color(0xFFCBD5E1),
          onTap: onTap,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            WebIc(icon, size: 15, color: _navy),
            const SizedBox(width: 7),
            Text(label, style: css(12.48, FontWeight.w800, _navy, 18.7)),
          ]),
        ),
      );

  @override
  void initState() {
    super.initState();
    Future(() async {
      final s = AppScope.read(context);
      final on = await s.db.getDevice('fa_consign') == '1';
      if (!mounted) return;
      setState(() {
        _consignNow = on;
        _year = s.today.year;
      });
      unawaited(s.expenses.refresh());
      for (var y = s.today.year - 6; y <= s.today.year; y++) {
        final v = await s.db.getDevice('fa_count_$y');
        if (v != null) _chosen[y] = v;
        final m = int.tryParse(await s.db.getDevice('fa_margin_$y') ?? '');
        if (m != null) _percent[y] = m;
      }
      _counts = await cachedCounts(s.db);
      if (mounted) setState(() {});
      final got = await readCounts(s.db, s.remote);
      if (mounted) setState(() => _counts = got);
    });
  }

  String _pick(int year) => _chosen[year] ?? yearEndCount(year, _counts.snaps, _counts.lists) ?? '';

  String _name(Json x) {
    final d = str(x['date']);
    final n = str(x['label']).isNotEmpty ? str(x['label']) : str(x['name']);
    return d.isEmpty || n.contains(d) ? n : '$n • $d';
  }

  /// Saved lists or snapshots, the newest first.
  List<Json> _saved(String kind) => [...kind == 'list' ? _counts.lists : _counts.snaps]..sort((a, b) => str(b['date']).compareTo(str(a['date'])));

  CountBasis? _basis(AppState s, int year, double margin) {
    final pick = _pick(year);
    Json? find(List<Json> all) => all.where((x) => 'list:${jsStr(x['id'])}' == pick || 'snap:${jsStr(x['id'])}' == pick).firstOrNull;
    final CountCost c;
    final String from;
    if (pick == 'stock') {
      c = stockCost(s.products, margin);
      from = 'المخزن الحالي';
    } else if (pick.startsWith('snap:')) {
      final x = find(_counts.snaps);
      if (x == null) return null;
      c = snapCost(x, margin);
      from = 'لقطة ${_name(x)}';
    } else if (pick.startsWith('list:')) {
      final x = find(_counts.lists);
      if (x == null) return null;
      c = listCost(x['rows'] is List ? x['rows'] as List : const [], (pid) => s.product('$pid'), margin);
      from = 'قائمة ${_name(x)}';
    } else {
      return null;
    }
    final rest = c.noCost == 0 ? '' : ' • ${c.noCost} مادة بلا سعر شراء (${fmtNum(jsRound(c.guessed))} تقديري)';
    return (value: c.value, label: 'فعلية: $from$rest');
  }

  void _choose(int year, String pick) {
    setState(() => _chosen[year] = pick);
    unawaited(AppScope.read(context).db.setDevice('fa_count_$year', pick));
  }

  /// A compact field of the settings: its name, then the chosen words.
  Widget _field(String label, String value, String key, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          SizedBox(width: 92, child: Text(label, style: css(12.48, FontWeight.w700, _mute, 19))),
          Expanded(child: _pill(value, key, onTap)),
        ]),
      );

  Widget _pill(String value, String key, VoidCallback onTap) => Box(
        key: Key(key),
        height: 38,
        radius: 10,
        color: Colors.white,
        border: const Color(0xFFCBD5E1),
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(children: [
          Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13.12, FontWeight.w700, _navy, 20))),
          const WebIc('lu_chevron_down', size: 14, color: _mute),
        ]),
      );

  Widget _caption(String t) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Container(
          padding: const EdgeInsets.only(top: 8),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
          child: Text(t, style: css(12.8, FontWeight.w900, _navy, 19)),
        ),
      );

  /// How the count that ends [year] is priced, and what that way still asks.
  List<Widget> _countFields(int year, int saved) {
    final pick = _pick(year);
    final kind = pick.split(':').first;
    final methods = [
      ('list', 'قائمة جرد'),
      if (_counts.snaps.isNotEmpty) ('snap', 'لقطة مخزن'),
      ('stock', 'المخزن الحالي'),
      ('', 'تقديرية'),
    ];
    final percent = _percent[year] ?? saved;
    return [
      _field('الاحتساب', methods.where((m) => m.$1 == kind).firstOrNull?.$2 ?? 'تقديرية', 'fa-method-$year', () async {
        final v = await regChoose<String>(context, methods, kind, 'fa-method-$year');
        if (v == null || !mounted || v == kind) return;
        if (v != 'list' && v != 'snap') return _choose(year, v);
        // the one of that year's end, else the newest
        final near = yearEndCount(year, v == 'snap' ? _counts.snaps : const [], v == 'list' ? _counts.lists : const []);
        final first = _saved(v).firstOrNull;
        _choose(year, near ?? (first == null ? '$v:' : '$v:${jsStr(first['id'])}'));
      }),
      if (kind == 'list' || kind == 'snap')
        () {
          final all = [for (final x in _saved(kind)) ('$kind:${jsStr(x['id'])}', _name(x))];
          final word = kind == 'list' ? 'القائمة' : 'اللقطة';
          return _field(word, all.where((x) => x.$1 == pick).firstOrNull?.$2 ?? (all.isEmpty ? 'لا توجد محفوظة' : 'اختر'), 'fa-pick-$year', () async {
            if (all.isEmpty) return;
            final v = await regChoose<String>(context, all, pick, 'fa-pick-$year');
            if (v != null && mounted) _choose(year, v);
          });
        }(),
      if (kind == '')
        _field('نسبة الربح', '$percent%', 'fa-pct-$year', () async {
          final all = {for (var n = 10; n <= 60; n += 5) n, saved, percent}.toList()..sort();
          final v = await regChoose<int>(context, [for (final n in all) (n, '$n%')], percent, 'fa-pct-$year');
          if (v == null || !mounted) return;
          setState(() => _percent[year] = v);
          unawaited(AppScope.read(context).db.setDevice('fa_margin_$year', '$v'));
        }),
    ];
  }

  /// «إعدادات الحسابات الختامية»: every choice of the statement, folded away.
  Widget _settings(AppState s, int saved) => Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFCBD5E1))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Box(
            key: const Key('fa-settings'),
            alignment: null,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            onTap: () => setState(() => _open = !_open),
            child: Row(children: [
              const WebIc('lu_settings', size: 17, color: _navy),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('إعدادات الحسابات الختامية', style: css(13.6, FontWeight.w800, _navy, 21)),
                  if (!_open) Text(_whole ? 'سنة $_year' : _period, style: css(11.5, FontWeight.w700, _mute, 17)),
                ]),
              ),
              WebIc(_open ? 'lu_chevron_up' : 'lu_chevron_down', size: 16, color: _navy),
            ]),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _field('السنة', '$_year', 'fa-year', () async {
                  final v = await regChoose<int>(context, [for (var y = s.today.year; y >= s.today.year - 5; y--) (y, '$y')], _year, 'fa-year');
                  if (v != null && mounted) setState(() => _year = v);
                }),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(children: [
                    SizedBox(width: 92, child: Text('الفترة', style: css(12.48, FontWeight.w700, _mute, 19))),
                    Expanded(child: _pill('من شهر $_from', 'fa-from', () => _month(true))),
                    const SizedBox(width: 6),
                    Expanded(child: _pill('إلى شهر $_to', 'fa-to', () => _month(false))),
                  ]),
                ),
                _caption('جرد ${_year - 1} (أول المدة)'),
                ..._countFields(_year - 1, saved),
                _caption('جرد $_year (آخر المدة)'),
                ..._countFields(_year, saved),
                _caption('المناقلة'),
                const SizedBox(height: 4),
                Row(children: [
                  Expanded(child: Text(consignLabel, style: css(12.48, FontWeight.w700, _mute, 19))),
                  const SizedBox(width: 10),
                  WebSwitch(
                    key: const Key('fa-consign'),
                    on: _consignNow,
                    onTap: () {
                      setState(() => _consignNow = !_consignNow);
                      unawaited(s.db.setDevice('fa_consign', _consignNow ? '1' : '0'));
                    },
                  ),
                ]),
              ]),
            ),
        ]),
      );

  Widget _badge(String t) => Container(
        margin: const EdgeInsets.only(top: 2),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(color: const Color(0xFFFFEDD5), borderRadius: BorderRadius.circular(8)),
        child: Text(t, style: css(11, FontWeight.w800, const Color(0xFFC2410C), 16)),
      );

  Widget _row(String name, String value, {bool total = false, Color? color, String? badge, String? note, Key? key}) => Container(
        key: key,
        decoration: BoxDecoration(color: total ? const Color(0xFFEEF2F8) : Colors.white, border: const Border(bottom: _line)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: css(12.8, total ? FontWeight.w900 : FontWeight.w400, _ink, 19)),
              if (note != null) Text(note, style: css(11.2, FontWeight.w700, const Color(0xFFC2410C), 17)),
              if (badge != null) _badge(badge),
            ]),
          ),
          const SizedBox(width: 8),
          Text(value, style: css(13.6, total ? FontWeight.w900 : FontWeight.w700, color ?? _ink, 21)),
        ]),
      );

  /// A table of the statement: a navy head, its lines.
  Widget _table(String title, List<Widget> rows, {required Key key}) => Container(
        key: key,
        margin: const EdgeInsets.only(top: 10),
        decoration: const BoxDecoration(border: Border(top: _line, left: _line, right: _line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: _navy,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(title, textAlign: TextAlign.center, style: css(13.12, FontWeight.w800, Colors.white, 19.68)),
          ),
          ...rows,
        ]),
      );

  /// What the figures still lack; empty: nothing to say.
  List<String> _missing(AppState s, FinalAccounts f) {
    final spent = s.expenses.records;
    return [
      if (f.noReceipts) 'لا يوجد مبلغ مقبوض مسجّل لسنة $_year',
      if (_whole && !f.openingKnown) 'جرد ${_year - 1} غير محفوظ',
      if (_whole && !f.closingSaved) 'جرد $_year غير محفوظ',
      if (spent == null) 'المصروفات لم تُقرأ بعد' else if (f.expensesTotal == 0) 'لا توجد مصاريف مسجّلة لسنة $_year',
      if (!s.invoices.complete) 'فواتير البيع لم يكتمل تحميلها',
    ];
  }

  Widget _statement(List<FinalSection> sections) => regSheet(key: const Key('fa-sheet'), [
        RegLetterhead(title: _title, sub: _period),
        for (final part in sections)
          _table(part.title, key: Key(part.key), [
            for (final r in part.rows)
              _row(r.name, r.value, total: r.total, color: r.tone > 0 ? _green : (r.tone < 0 ? _red : null), badge: r.badge, note: r.note),
          ]),
      ]);

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data;
    if (s.role?.owner != true || d == null || _year == 0) return const SizedBox();
    final margin = sumCalc(_year, sumData(d, _year, s.invoices.list, now: s.today), finOf(d), 0).m;
    double share(int year) => _percent[year] == null ? margin : _percent[year]! / 100;
    final f = finalAccounts(_year, d, s.invoices.list, s.expenses.records ?? const <Json>[], stockSaleValue(s.products),
        consignNow: _consignNow, from: _from, to: _to, now: s.today, openCount: _basis(s, _year - 1, share(_year - 1)),
        closeCount: _basis(s, _year, share(_year)),
        openMargin: share(_year - 1),
        closeMargin: share(_year));
    final sections = finalSections(_year, f, invoicesComplete: s.invoices.complete);
    final missing = _missing(s, f);
    return ListView(
      key: const Key('fa-list'),
      padding: EdgeInsets.fromLTRB(10, 12, 10, 40 + MediaQuery.paddingOf(context).bottom),
      children: [
        _settings(s, (margin * 100).round()),
        if (!_whole)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('صافي الربح يُحسب للسنة الكاملة فقط، لأن الجرد سنوي.', key: const Key('fa-part-note'), textAlign: TextAlign.center, style: css(12.48, FontWeight.w700, _mute, 19)),
          ),
        const SizedBox(height: 10),
        if (missing.isNotEmpty)
          Container(
            key: const Key('fa-missing'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: const Color(0xFFFFEDD5), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('بيانات ناقصة تؤثر على صافي الربح:', style: css(13.12, FontWeight.w900, const Color(0xFFC2410C), 20)),
              for (final m in missing) Text('• $m', style: css(12.48, FontWeight.w700, const Color(0xFFC2410C), 19)),
            ]),
          ),
        Row(children: [
          _action('fa-print', 'طباعة وملف PDF', 'lu_printer', () => finalFor(context, finalDoc(_year, sections, s.invMeta, missing: missing, title: _title, period: _period), _year)),
          const SizedBox(width: 8),
          _action('fa-excel', 'ملف Excel', 'lu_download', () => _excel(sections, missing)),
        ]),
        const SizedBox(height: 10),
        _statement(sections),
      ],
    );
  }
}
