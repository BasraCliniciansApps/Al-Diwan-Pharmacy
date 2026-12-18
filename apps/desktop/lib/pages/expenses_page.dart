import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../print/paper.dart';
import '../providers.dart';
import '../ui_bits.dart';
import 'money_actions.dart';
import 'purch_data.dart';
import 'purch_log.dart' show dmy;

num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
String _s(Object? v) => v == null ? '' : '$v';
List<List<Object?>> _rows(Object? v) => [for (final x in (v as List? ?? const [])) (x as List).cast<Object?>()];
String _money(Object? v) => fmtNum(_n(v).round());

const _groups = [
  ('المبيعات', ['dash']),
  ('الأرباح', ['rep', 'health', 'mk']),
  ('الحسابات', ['yr', 'adj']),
  ('المصروفات', ['list']),
];
const _subLabels = {'rep': 'صافي الربح', 'health': 'الصحة المالية', 'mk': 'هامش الربح', 'yr': 'الحساب السنوي', 'adj': 'الختامية المعدلة'};

/// المصروفات والأرباح (للمالك). كل الأرقام من دوال expenses.js عبر الجسر `_m11.js`.
class ExpensesPage extends ConsumerStatefulWidget {
  const ExpensesPage({super.key, this.open});
  final String? open;
  @override
  ConsumerState<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends ConsumerState<ExpensesPage> {
  late String _tab = widget.open ?? 'rep';
  String _mode = 'month';
  DateTime _day = DateTime.now();
  int _n30 = 30, _year = DateTime.now().year;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    () async {
      await MoneyActions.loadLocal(ref);
      if (mounted) setState(() => _ready = true);
    }();
  }

  String get _val {
    final iso = _day.toIso8601String();
    return _mode == 'day' ? iso.substring(0, 10) : (_mode == 'month' ? iso.substring(0, 7) : iso.substring(0, 4));
  }

  Map<String, dynamic> get _period => {'mode': _mode, 'val': _val};

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).value;
    final md = ref.watch(moneyProvider);
    final cat = ref.watch(catalogProvider).value;
    final pd = ref.watch(purchProvider).value;
    ref.watch(moneyLsProvider);
    if (user != null && !user.isOwner) return const Center(child: Text('هذا القسم للمالك فقط.'));
    if (user == null || md.value == null || cat == null || pd == null || !_ready) return const Center(child: CircularProgressIndicator());
    final act = MoneyActions(ref, context);
    final g = _groups.indexWhere((x) => x.$2.contains(_tab));
    final body = switch (_tab) { 'dash' => _dash(act), 'rep' => _rep(act), 'health' => _health(act), 'mk' => _mk(act), 'yr' => _yr(act), 'adj' => _adj(act), _ => _list(act) };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DiwanTabs(labels: [for (final x in _groups) x.$1], index: g < 0 ? 1 : g, onChanged: (i) => setState(() => _tab = _groups[i].$2.first)),
      if (md.value?.error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text('تعذّرت المزامنة، تُعرض النسخة المحلية.', style: TextStyle(color: context.cTextSub, fontSize: 12))),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(14), children: [
          Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (g >= 0 && _groups[g].$2.length > 1)
              for (final t in _groups[g].$2) ChoiceChip(label: Text(_subLabels[t]!), selected: _tab == t, onSelected: (_) => setState(() => _tab = t)),
            if (const ['rep', 'health', 'list'].contains(_tab)) _periodBar(),
            IconButton(tooltip: 'تحديث', onPressed: () => ref.read(moneyProvider.notifier).sync(manual: true, force: true), icon: const Icon(LucideIcons.refreshCw, size: 18)),
          ]),
          const SizedBox(height: 12),
          ...body,
        ]),
      ),
    ]);
  }

  Widget _periodBar() {
    const months = 12;
    final now = DateTime.now();
    final years = [for (var y = now.year; y >= now.year - 5; y--) y];
    Widget drop(int value, List<int> items, double width, ValueChanged<int> on) => SizedBox(
          width: width,
          child: DropdownButtonFormField<int>(
            key: ValueKey('$value-${items.length}'),
            initialValue: value,
            decoration: const InputDecoration(isDense: true),
            items: [for (final i in items) DropdownMenuItem(value: i, child: Text('$i'))],
            onChanged: (v) => on(v ?? value),
          ),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SegmentedButton<String>(
        segments: const [ButtonSegment(value: 'day', label: Text('يومي')), ButtonSegment(value: 'month', label: Text('شهري')), ButtonSegment(value: 'year', label: Text('سنوي'))],
        selected: {_mode},
        showSelectedIcon: false,
        onSelectionChanged: (s) => setState(() {
          _mode = s.first;
          _day = DateTime.now();
        }),
      ),
      const SizedBox(width: 10),
      if (_mode == 'day')
        OutlinedButton.icon(
          icon: const Icon(LucideIcons.calendar, size: 16),
          label: Text(dmy(_day.toIso8601String().substring(0, 10))),
          onPressed: () async {
            final d = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime(now.year - 5), lastDate: now);
            if (d != null && mounted) setState(() => _day = d);
          },
        ),
      if (_mode == 'month') ...[
        drop(_day.month, [for (var m = 1; m <= months; m++) m], 90, (m) => setState(() => _day = DateTime(_day.year, m, 1))),
        const SizedBox(width: 6),
      ],
      if (_mode != 'day') drop(_day.year, years, 110, (y) => setState(() => _day = DateTime(y, _day.month, 1))),
    ]);
  }

  Widget _cards(List<(String, String, Color?)> items) => Wrap(spacing: 10, runSpacing: 10, children: [
        for (final c in items)
          SizedBox(
            width: 220,
            child: DCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.$1, style: TextStyle(color: context.cTextSub, fontSize: 12)),
                const SizedBox(height: 4),
                Text(c.$2, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: c.$3 ?? context.cText)),
              ]),
            ),
          ),
      ]);

  Widget _head(String t) => Padding(padding: const EdgeInsets.only(top: 18, bottom: 8), child: Text(t, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: context.cTitle)));
  Widget _hint(String t) => Padding(padding: const EdgeInsets.only(top: 8), child: Text(t, style: TextStyle(color: context.cTextSub, fontSize: 12.5)));

  /// جدول عام: العمود الأول أعرض.
  Widget _table(List<String> head, List<({List<String> c, bool b})> rows) {
    final n = head.isNotEmpty ? head.length : (rows.isEmpty ? 0 : rows.first.c.length);
    if (n == 0) return const SizedBox.shrink();
    Widget line(List<String> c, {bool bold = false, bool header = false}) => Container(
          color: header ? context.cBorder.withValues(alpha: .45) : null,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(children: [
            for (var i = 0; i < n; i++)
              Expanded(flex: i == 0 ? 3 : 2, child: Text(i < c.length ? c[i] : '', textAlign: i == 0 ? TextAlign.start : TextAlign.end, style: TextStyle(fontSize: header ? 12 : 13, fontWeight: bold || header ? FontWeight.w800 : FontWeight.w500))),
          ]),
        );
    return DCard(
      padding: EdgeInsets.zero,
      child: Column(children: [
        if (head.isNotEmpty) line(head, header: true),
        for (var i = 0; i < rows.length; i++) ...[if (i > 0 || head.isNotEmpty) Divider(height: 1, color: context.cBorder), line(rows[i].c, bold: rows[i].b)],
      ]),
    );
  }

  Color _light(Object? c) => switch (_s(c)) { 'g' => DiwanColors.success, 'y' => DiwanColors.goldDark, 'r' => DiwanColors.danger, _ => context.cTextSub };

  /// كتل تقارير الويب (الحكم، المؤشرات، الجداول، التشخيص) بنصوصها نفسها.
  List<Widget> _blocks(Object? list) {
    final out = <Widget>[], cards = <Widget>[];
    void flush() {
      if (cards.isEmpty) return;
      out.add(Wrap(spacing: 10, runSpacing: 10, children: [...cards]));
      cards.clear();
    }

    for (final raw in (list as List? ?? const [])) {
      final b = raw as Map;
      if (b['t'] != 'card') flush();
      switch (b['t']) {
        case 'verdict':
          out.add(Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: _light(b['c']).withValues(alpha: .1), borderRadius: BorderRadius.circular(14), border: Border.all(color: _light(b['c']))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_s(b['title']), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _light(b['c']))),
              Text(_s(b['sub']), style: TextStyle(color: context.cTextSub)),
            ]),
          ));
        case 'card':
          cards.add(SizedBox(
            width: 260,
            child: DCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Expanded(child: Text(_s(b['k']), style: TextStyle(color: context.cTextSub, fontSize: 12))), Text(_s(b['l']), style: TextStyle(color: _light(b['c']), fontWeight: FontWeight.w800, fontSize: 12))]),
                Text(_s(b['v']), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _light(b['c']))),
                Text(_s(b['s']), style: TextStyle(color: context.cTextSub, fontSize: 11.5)),
              ]),
            ),
          ));
        case 'h':
          out.add(_head(_s(b['text'])));
        case 'table':
          out.add(_table([for (final x in b['head'] as List) '$x'], [for (final r in b['rows'] as List) (c: [for (final x in (r as Map)['c'] as List) '$x'], b: r['b'] == true)]));
        case 'diag':
          out.add(Padding(
            padding: const EdgeInsets.only(top: 8),
            child: DCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(_s(b['title']), style: const TextStyle(fontWeight: FontWeight.w800)), const SizedBox(height: 2), Text(_s(b['text']), style: TextStyle(color: context.cTextSub))])),
          ));
        default:
          out.add(_hint(_s(b['text'])));
      }
    }
    flush();
    return out;
  }

  // ---------- صافي الربح ----------
  List<Widget> _rep(MoneyActions act) {
    final r = act.read('__m11Rep', _period);
    if (r == null) return const [];
    final cats = _rows(r['cats']), days = _rows(r['days']);
    final maxCat = cats.fold<num>(1, (m, c) => _n(c[1]) > m ? _n(c[1]) : m);
    return [
      _cards([
        ('المبيعات (${fmtNum(_n(r['n']))} فاتورة)', _money(r['sales']), null),
        ('كلفة البضاعة', _money(r['cost']), null),
        ('الربح الإجمالي', _money(r['gross']), null),
        ('المصروفات', _money(r['expTot']), null),
        if (_n(r['loss']) != 0) ('خسارة المنتهي والتالف', _money(r['loss']), DiwanColors.danger),
        ('صافي الربح', _money(r['net']), _n(r['net']) >= 0 ? DiwanColors.success : DiwanColors.danger),
        if (_n(r['own']) != 0) ('سحوبات المالك (خارج الربح)', _money(r['own']), null),
      ]),
      if (_n(r['cover']) < 0.95) _hint('كلفة ${fmtNum((_n(r['cover']) * 100).round())}% فقط من المبيعات معروفة، فالربح الظاهر أقل من الفعلي على الأرجح.'),
      if (_n(r['noCost']) != 0) _hint('الربح الإجمالي محسوب من المواد التي لها سعر شراء فقط (${r['noCost']} سطر بلا سعر شراء).'),
      if (cats.isNotEmpty) ...[
        _head('المصروفات حسب التصنيف'),
        DCard(
          child: Column(children: [
            for (final c in cats)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  SizedBox(width: 170, child: Text(_s(c[0]))),
                  Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: _n(c[1]) / maxCat, minHeight: 9, color: DiwanColors.gold, backgroundColor: context.cBorder))),
                  SizedBox(width: 120, child: Text(_money(c[1]), textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w700))),
                ]),
              ),
          ]),
        ),
      ],
      if (days.isNotEmpty) ...[
        _head('تفصيل الأيام'),
        _table(const ['اليوم', 'المبيعات', 'الربح', 'المصروف'], [for (final d in days) (c: [_s(d[0]), _money(d[1]), _money(d[2]), _n(d[3]) != 0 ? _money(d[3]) : ''], b: false)]),
      ],
      const SizedBox(height: 14),
      Wrap(spacing: 10, runSpacing: 8, children: [
        FilledButton.icon(style: _gold(), onPressed: () => _edit(act, null), icon: const Icon(LucideIcons.plus, size: 18), label: const Text('مصروف جديد')),
        OutlinedButton.icon(onPressed: () => _categories(act), icon: const Icon(LucideIcons.tags, size: 18), label: const Text('إدارة التصنيفات')),
        OutlinedButton.icon(onPressed: () => _print(r, false), icon: const Icon(LucideIcons.printer, size: 18), label: const Text('طباعة التقرير')),
        OutlinedButton.icon(onPressed: () => _print(r, true), icon: const Icon(LucideIcons.fileDown, size: 18), label: const Text('حفظ PDF')),
      ]),
    ];
  }

  ButtonStyle _gold() => FilledButton.styleFrom(backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy, minimumSize: const Size(0, 44));

  Future<void> _print(Map<String, dynamic> r, bool pdf) async {
    final title = 'تقرير الأرباح • ${r['label']}';
    final pages = await paintA4Tables(title, [
      (
        name: '',
        head: const ['البيان', 'المبلغ (د.ع)'],
        rows: [
          ['المبيعات (${r['n']} فاتورة)', _money(r['sales'])],
          ['كلفة البضاعة', _money(r['cost'])],
          ['الربح الإجمالي', _money(r['gross'])],
          ['المصروفات', _money(r['expTot'])],
          if (_n(r['loss']) != 0) ['خسارة المنتهي والتالف', _money(r['loss'])],
          ['صافي الربح', _money(r['net'])],
        ]
      ),
      if ((r['cats'] as List).isNotEmpty) (name: 'المصروفات حسب التصنيف', head: const ['التصنيف', 'المبلغ (د.ع)'], rows: [for (final c in _rows(r['cats'])) [_s(c[0]), _money(c[1])]]),
    ], const [120, 70]);
    await DiwanBusy.instance.run(() async {
      if (pdf) {
        await saveA4Pdf(title, pages);
      } else {
        await printA4Pages(title, pages);
      }
    });
  }

  // ---------- المصروفات ----------
  List<Widget> _list(MoneyActions act) {
    final r = act.read('__m11Rep', _period);
    if (r == null) return const [];
    final exps = (r['exps'] as List).cast<Map>();
    return [
      Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        FilledButton.icon(style: _gold(), onPressed: () => _edit(act, null), icon: const Icon(LucideIcons.plus, size: 18), label: const Text('مصروف جديد')),
        OutlinedButton.icon(onPressed: () => _categories(act), icon: const Icon(LucideIcons.tags, size: 18), label: const Text('إدارة التصنيفات')),
        Text('مجموع المصروفات (${r['label']}): ${_money(r['expTot'])} د.ع • ${fmtNum(exps.length)} مصروف', style: const TextStyle(fontWeight: FontWeight.w800)),
      ]),
      const SizedBox(height: 10),
      if (exps.isEmpty)
        const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('لا توجد مصروفات في هذه الفترة.')))
      else
        DCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (var i = 0; i < exps.length; i++) ...[
              if (i > 0) Divider(height: 1, color: context.cBorder),
              InkWell(
                onTap: () => _edit(act, Map<String, dynamic>.from(exps[i])),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Row(children: [
                    SizedBox(width: 110, child: Text(_s(exps[i]['dmy']), style: TextStyle(color: context.cTextSub))),
                    SizedBox(width: 190, child: Text(_s(exps[i]['cat']), style: const TextStyle(fontWeight: FontWeight.w700))),
                    Expanded(child: Text(_s(exps[i]['note']), maxLines: 1, overflow: TextOverflow.ellipsis)),
                    Text(_money(exps[i]['amount']), style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(width: 12),
                    IconButton(tooltip: 'حذف', onPressed: () => _delete(act, _s(exps[i]['id'])), icon: const Icon(LucideIcons.trash2, size: 17, color: DiwanColors.danger)),
                  ]),
                ),
              ),
            ],
          ]),
        ),
    ];
  }

  Future<void> _delete(MoneyActions act, String id) async {
    final ok = await showDiwanConfirm(context, title: 'حذف المصروف', message: 'هل تريد حذف هذا المصروف؟', confirmLabel: 'حذف', cancelLabel: 'رجوع', danger: true);
    if (ok) await act.expense({'kind': 'del', 'id': id});
  }

  Future<void> _edit(MoneyActions act, Map<String, dynamic>? cur) async {
    final cats = [...(act.read('__m11Rep', _period)?['allCats'] as List? ?? const []).cast<String>()];
    var date = _s(cur?['date']);
    if (date.isEmpty) date = _mode == 'day' ? _val : DateTime.now().toIso8601String().substring(0, 10);
    var cat = _s(cur?['cat']);
    if (cat.isNotEmpty && !cats.contains(cat)) cats.add(cat);
    if (cat.isEmpty) cat = cats.first;
    var type = _s(cur?['type']);
    final amount = TextEditingController(text: cur == null ? '' : '${cur['amount']}'), note = TextEditingController(text: _s(cur?['note'])), newCat = TextEditingController();
    String? err;
    final res = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(cur == null ? 'مصروف جديد' : 'تعديل المصروف'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              OutlinedButton.icon(
                icon: const Icon(LucideIcons.calendar, size: 16),
                label: Text('التاريخ: ${dmy(date)}'),
                onPressed: () async {
                  final d = await showDatePicker(context: ctx, initialDate: DateTime.tryParse(date) ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 366)));
                  if (d != null) set(() => date = d.toIso8601String().substring(0, 10));
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(initialValue: cat, decoration: const InputDecoration(labelText: 'التصنيف'), items: [for (final c in cats) DropdownMenuItem(value: c, child: Text(c)), const DropdownMenuItem(value: '__new', child: Text('+ تصنيف جديد…'))], onChanged: (v) => set(() => cat = v ?? cat)),
              if (cat == '__new') ...[const SizedBox(height: 10), TextField(controller: newCat, decoration: const InputDecoration(labelText: 'اسم التصنيف الجديد'))],
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(initialValue: type, decoration: const InputDecoration(labelText: 'النوع'), items: const [DropdownMenuItem(value: '', child: Text('حسب التصنيف')), DropdownMenuItem(value: 'fixed', child: Text('ثابت')), DropdownMenuItem(value: 'var', child: Text('متغير'))], onChanged: (v) => set(() => type = v ?? '')),
              const SizedBox(height: 10),
              TextField(controller: amount, autofocus: true, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المبلغ (د.ع)')),
              const SizedBox(height: 10),
              TextField(controller: note, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
              if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: const TextStyle(color: DiwanColors.danger))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('رجوع')),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(140, 44)),
              onPressed: () {
                final a = num.tryParse(amount.text.replaceAll(',', '').trim()) ?? 0;
                final name = cat == '__new' ? newCat.text.trim() : cat;
                if (a <= 0) return set(() => err = 'أدخل مبلغاً صحيحاً');
                if (name.isEmpty) return set(() => err = 'اكتب اسم التصنيف');
                Navigator.pop(ctx, {'id': cur?['id'] ?? '', 'date': date, 'cat': name, 'type': type, 'amount': a, 'note': note.text.trim()});
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (res != null && mounted) await act.expense({'kind': 'save', 'e': res});
  }

  Future<void> _categories(MoneyActions act) async {
    var cats = ((await act.category())['cats'] as List).cast<String>();
    if (!mounted) return;
    final input = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          Future<void> add() async {
            final r = await act.category(add: input.text);
            input.clear();
            set(() => cats = (r['cats'] as List).cast<String>());
          }

          return AlertDialog(
            title: const Text('تصنيفات المصروفات'),
            content: SizedBox(
              width: 400,
              height: 420,
              child: Column(children: [
                Row(children: [Expanded(child: TextField(controller: input, decoration: const InputDecoration(labelText: 'تصنيف جديد'), onSubmitted: (_) => add())), IconButton(tooltip: 'إضافة', onPressed: add, icon: const Icon(LucideIcons.plus))]),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(children: [
                    for (final c in cats)
                      ListTile(
                        dense: true,
                        title: Text(c),
                        trailing: IconButton(
                          tooltip: 'حذف',
                          icon: const Icon(LucideIcons.trash2, size: 17, color: DiwanColors.danger),
                          onPressed: () async {
                            final used = _n((await act.category(check: c))['used']);
                            if (!ctx.mounted) return;
                            final ok = await showDiwanConfirm(ctx, title: 'حذف التصنيف', message: used > 0 ? 'التصنيف «$c» مستعمل في ${fmtNum(used)} مصروف. تبقى المصروفات كما هي.' : 'هل تريد حذف التصنيف «$c»؟', confirmLabel: 'حذف', cancelLabel: 'رجوع', danger: true);
                            if (!ok) return;
                            final r = await act.category(del: c);
                            set(() => cats = (r['cats'] as List).cast<String>());
                          },
                        ),
                      ),
                  ]),
                ),
              ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))],
          );
        },
      ),
    );
    if (mounted) setState(() {});
  }

  // ---------- الصحة المالية / هامش الربح / الحسابات ----------
  List<Widget> _health(MoneyActions act) => _blocks(act.read('__m11Health', _period)?['blocks']);

  Widget _numField(String label, num value, String hint, ValueChanged<num> save, {double width = 240}) => SizedBox(
        width: width,
        child: Focus(
          child: TextFormField(
            key: ValueKey('$label-$value'),
            initialValue: value > 0 ? '$value' : '',
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: label, hintText: hint, isDense: true, floatingLabelBehavior: FloatingLabelBehavior.always, helperText: 'اضغط Enter للحفظ'),
            onFieldSubmitted: (v) => save(num.tryParse(v.trim()) ?? 0),
          ),
        ),
      );

  Widget _closeField(String value, List<(String, String)> opts, ValueChanged<String> save) => SizedBox(
        width: 380,
        child: DropdownButtonFormField<String>(
          key: ValueKey(value),
          initialValue: value,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'المخزون الختامي حسب', isDense: true),
          items: [for (final o in opts) DropdownMenuItem(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => save(v ?? value),
        ),
      );

  Widget _yearField() {
    final now = DateTime.now().year;
    return SizedBox(
      width: 130,
      child: DropdownButtonFormField<int>(initialValue: _year, decoration: const InputDecoration(labelText: 'السنة', isDense: true), items: [for (var y = now; y >= now - 3; y--) DropdownMenuItem(value: y, child: Text('$y'))], onChanged: (v) => setState(() => _year = v ?? _year)),
    );
  }

  Future<void> _set(MoneyActions act, String which, String k, Object v) async {
    await act.setReport(which, k, v);
  }

  List<Widget> _mk(MoneyActions act) {
    final r = act.read('__m11Mk');
    if (r == null) return const [];
    final cfg = r['cfg'] as Map;
    return [
      Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _numField('حدّ الهامش المرتفع %', _n(cfg['th']), '30', (v) => _set(act, 'mk', 'th', v > 0 ? v : 30)),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Switch(value: cfg['ex'] == true, onChanged: (v) => _set(act, 'mk', 'ex', v)),
          const SizedBox(width: 6),
          Text('استبعاد المواد التي هامشها أكثر من ${cfg['th']}% من الحساب'),
        ]),
      ]),
      const SizedBox(height: 12),
      ..._blocks(r['blocks']),
    ];
  }

  List<Widget> _yr(MoneyActions act) {
    final r = act.read('__m11Yr', {'year': _year});
    if (r == null) return const [];
    final cfg = r['cfg'] as Map;
    return [
      Wrap(spacing: 12, runSpacing: 10, children: [
        _yearField(),
        _numField('مصروفات شهرية (د.ع)', _n(cfg['monthly']), '0', (v) => _set(act, 'yr', 'monthly', v < 0 ? 0 : v)),
        _numField('هامش الربح % (فارغ: تلقائي من مبيعاتنا)', _n(cfg['margin']), '${r['autoM']}', (v) => _set(act, 'yr', 'margin', v), width: 320),
        _closeField(_s(cfg['close']), const [('entered', 'المدخل في ملخص السنة'), ('sale', 'كميات النظام بسعر البيع ÷ (1 + الهامش)'), ('cost', 'كميات النظام بسعر الشراء الفعلي')], (v) => _set(act, 'yr', 'close', v)),
      ]),
      const SizedBox(height: 12),
      ..._blocks(r['blocks']),
    ];
  }

  List<Widget> _adj(MoneyActions act) {
    final r = act.read('__m11Adj', {'year': _year});
    if (r == null) return const [];
    final cfg = r['cfg'] as Map;
    return [
      Wrap(spacing: 12, runSpacing: 10, children: [
        _yearField(),
        _numField('مصروفات شهرية (د.ع)', _n(cfg['monthly']), '0', (v) => _set(act, 'adj', 'monthly', v < 0 ? 0 : v)),
        _numField('هامش الوزارة %', _n(cfg['mMin']), '${r['autoMin']}', (v) => _set(act, 'adj', 'mMin', v), width: 170),
        _numField('هامش الحرة %', _n(cfg['mFree']), '${r['autoFree']}', (v) => _set(act, 'adj', 'mFree', v), width: 170),
        _closeField(_s(cfg['close']), const [('entered', 'المدخل في ملخص السنة'), ('sale', 'كميات النظام بسعر البيع ÷ (1 + هامش الفئة)'), ('cost', 'كميات النظام بسعر الشراء الفعلي'), ('est', 'تقدير: المجرود ÷ نسبة مبيعاته')], (v) => _set(act, 'adj', 'close', v)),
      ]),
      const SizedBox(height: 12),
      ..._blocks(r['blocks']),
    ];
  }

  // ---------- لوحة المبيعات ----------
  List<Widget> _dash(MoneyActions act) {
    final r = act.read('__m11Dash', {'n': _n30});
    if (r == null) return const [];
    final days = _rows(r['days']), hours = (r['hours'] as List).cast<num>(), wd = (r['wd'] as List).cast<num>(), names = (r['wdNames'] as List).cast<String>();
    final disc = r['disc'] as List?;
    Widget kpi(String k, String v, String d) => SizedBox(
          width: 220,
          child: DCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(k, style: TextStyle(color: context.cTextSub, fontSize: 12)),
              Text(v, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
              Text(d, style: TextStyle(color: context.cTextSub, fontSize: 11.5)),
            ]),
          ),
        );
    Widget bars(List<num> v, List<String> tips, {List<String>? labels}) {
      final max = v.fold<num>(1, (m, x) => x > m ? x : m);
      return DCard(
        child: SizedBox(
          height: 130,
          child: Row(textDirection: TextDirection.ltr, crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = 0; i < v.length; i++)
              Expanded(
                child: Tooltip(
                  message: tips[i],
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Container(height: 100 * (v[i] < 0 ? 0 : v[i]) / max, margin: const EdgeInsets.symmetric(horizontal: 1), decoration: BoxDecoration(color: DiwanColors.gold, borderRadius: BorderRadius.circular(3))),
                    if (labels != null) Text(labels[i], style: TextStyle(fontSize: 9, color: context.cTextSub), maxLines: 1),
                  ]),
                ),
              ),
          ]),
        ),
      );
    }

    List<Widget> three(String title, Object? list, {bool money = true}) {
      final l = _rows(list);
      if (l.isEmpty) return const [];
      return [_head(title), _table(const [], [for (final x in l) (c: [_s(x[0]), _s(x[1]), money ? _money(x[2]) : _s(x[2])], b: false)])];
    }

    return [
      Wrap(spacing: 8, children: [for (final n in const [7, 30, 90]) ChoiceChip(label: Text('$n يوماً'), selected: _n30 == n, onSelected: (_) => setState(() => _n30 = n))]),
      const SizedBox(height: 10),
      Wrap(spacing: 10, runSpacing: 10, children: [
        kpi('المبيعات', _money(r['sales']), _s(r['dSales'])),
        kpi('الربح الإجمالي', r['profit'] == null ? '—' : _money(r['profit']), r['profit'] == null ? '' : '${r['margin']}% على الكلفة ${r['dProfit']}'),
        kpi('عدد الفواتير', fmtNum(_n(r['count'])), _s(r['dCount'])),
        kpi('متوسط الفاتورة', _money(r['avg']), _s(r['dAvg'])),
        kpi('نقدي', _money(r['cash']), ''),
        kpi('آجل', _money(r['owed']), ''),
      ]),
      if (_n(r['noCost']) != 0) _hint('${fmtNum(_n(r['noCost']))} سطر بلا سعر شراء غير محسوب في الربح.'),
      _head('المبيعات اليومية'),
      bars([for (final d in days) _n(d[1])], [for (final d in days) '${d[0]}\nالمبيعات ${_money(d[1])}\nالربح ${_money(d[2])}\nالفترة السابقة ${_money(d[3])}']),
      _head('ساعات الزحام'),
      bars(hours, [for (var i = 0; i < hours.length; i++) 'الساعة $i: ${_money(hours[i])}'], labels: [for (var i = 0; i < hours.length; i++) '$i']),
      _head('متوسط مبيعات أيام الأسبوع'),
      bars(wd, [for (var i = 0; i < wd.length; i++) '${names[i]}: ${_money(wd[i])}'], labels: names),
      ...three('أداء الموظفين', [for (final e in _rows(r['emps'])) [e[0], e[2], e[1]]]),
      ...three('الأقسام', [for (final e in _rows(r['depts'])) [e[0], e[2], e[1]]]),
      if (disc != null) _hint('الخصومات: ${_money(disc[0])} د.ع (${disc[2]}% من الإجمالي) على ${fmtNum(_n(disc[3]))} فاتورة ${disc[1]}'),
      ...three('الأكثر ربحاً', r['top']),
      ...three('هامش ضعيف (أقل من 10%)', r['low']),
      ...three('مواد راكدة (لم تُبع خلال الفترة)', r['dead']),
    ];
  }
}
