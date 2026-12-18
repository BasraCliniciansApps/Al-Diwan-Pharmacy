import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';
import 'followups_actions.dart';
import 'followups_forms.dart';
import 'ledger_forms.dart';
import 'needs_actions.dart';
import 'purch_data.dart';
import 'purch_log.dart' show dmy;
import 'purch_records.dart' show sumCard;

num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
int _i(Object? v) => _n(v).toInt();
String _s(Object? v) => v == null ? '' : '$v';

/// المتابعات: المطلوبة وغير المتوفرة، وعود المندوبين، المواد المأخوذة (أمانات)، المندوبون.
/// القواعد والحسابات من followups.js نفسه عبر الجسر `_m8.js`؛ البيانات في pharmacy_followups وpharmacy_missed كالويب.
class FollowupsPage extends ConsumerStatefulWidget {
  const FollowupsPage({super.key, this.tab = 0});
  final int tab;
  @override
  ConsumerState<FollowupsPage> createState() => _FollowupsPageState();
}

class _FollowupsPageState extends ConsumerState<FollowupsPage> {
  late int _tab = widget.tab.clamp(0, 3);
  String _seg = 'open', _q = '', _view = 'all';
  int _per = 30;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    () async {
      await FollowActions.loadLocal(ref);
      if (mounted) setState(() => _ready = true);
      try {
        await NeedsActions(ref, context).loadSales({'weeks': 4, 'deadOn': false});
      } catch (_) {}
      if (mounted) setState(() {});
    }();
  }

  void _re() {
    if (mounted) setState(() {});
  }

  ButtonStyle _gold() => FilledButton.styleFrom(backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy, minimumSize: const Size(0, 44));

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).value;
    final fd = ref.watch(fuProvider);
    final cat = ref.watch(catalogProvider).value;
    final pd = ref.watch(purchProvider).value;
    ref.watch(fuLsxProvider);
    ref.watch(needsLsProvider);
    ref.watch(needsBillsProvider);
    if (user != null && !user.can('followups')) return const Center(child: Text('لا تملك صلاحية المتابعات.'));
    if (user == null || fd.value == null || cat == null || pd == null || !_ready) return const Center(child: CircularProgressIndicator());
    final act = FollowActions(ref, context);
    final rp = act.rows({'tab': 'promise', 'seg': 'open'});
    final labels = ['المطلوبة', 'وعود المندوبين (${fmtNum(_n(rp?['nPromise']))})', 'مواد مأخوذة (${fmtNum(_n(rp?['nLoan']))})', 'المندوبون'];
    final bodies = [_missTab, _promTab, _loanTab, _repsTab];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DiwanTabs(
        labels: labels,
        index: _tab,
        onChanged: (i) => setState(() {
          _tab = i;
          _seg = 'open';
          _q = '';
        }),
      ),
      if (fd.value?.error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text('تعذّرت المزامنة، تُعرض النسخة المحلية.', style: TextStyle(color: context.cTextSub, fontSize: 12))),
      Expanded(child: bodies[_tab](act, user)),
    ]);
  }

  // ---------- المطلوبة وغير المتوفرة ----------
  Widget _missTab(FollowActions act, UserProfile user) {
    final r = act.miss(_view, _per);
    if (r == null) return const SizedBox.shrink();
    final chips = [('all', 'الكل'), ('call', 'بانتظار الاتصال${_n(r['nOpen']) > 0 ? ' (${fmtNum(_n(r['nOpen']))})' : ''}'), ('done', 'تم الاتصال'), ('stats', 'الإحصاءات')];
    return ListView(padding: const EdgeInsets.all(12), children: [
      Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        FilledButton.icon(style: _gold(), onPressed: () => _missNew(act), icon: const Icon(LucideIcons.plus, size: 18), label: const Text('تسجيل طلب غير متوفر', style: TextStyle(fontWeight: FontWeight.w800))),
        for (final c in chips) ChoiceChip(label: Text(c.$2), selected: _view == c.$1, onSelected: (_) => setState(() => _view = c.$1)),
        if (_view == 'stats')
          SizedBox(
            width: 150,
            child: DropdownButtonFormField<int>(
              initialValue: _per,
              decoration: const InputDecoration(labelText: 'الفترة', isDense: true),
              items: const [DropdownMenuItem(value: 30, child: Text('30 يوماً')), DropdownMenuItem(value: 90, child: Text('90 يوماً')), DropdownMenuItem(value: 0, child: Text('الكل'))],
              onChanged: (v) => setState(() => _per = v ?? 30),
            ),
          ),
      ]),
      const SizedBox(height: 10),
      if (_view == 'all') ..._missAll(act, r),
      if (_view == 'call' || _view == 'done') ..._missCalls(act, r),
      if (_view == 'stats') ..._missStats(act, r),
    ]);
  }

  Color _vc(String? v) => v == 'ok' ? DiwanColors.success : (v == 'wb' ? DiwanColors.goldDark : context.cTextSub);

  Widget _tag(String t, Color c) => Container(
        margin: const EdgeInsetsDirectional.only(end: 6, top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(10), border: Border.all(color: c.withValues(alpha: .4))),
        child: Text(t, style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w700)),
      );

  Widget _groupRow(FollowActions act, Map<String, dynamic> g, {bool stats = false}) {
    final st = g['st'] == 'none' ? ('غير مسجلة بالكتالوج', context.cTextSub) : (g['st'] == 'in' ? ('متوفرة الآن', DiwanColors.success) : ('غير متوفرة', DiwanColors.danger));
    final v = (g['verdict'] as List?) ?? const ['', ''];
    return InkWell(
      onTap: () => _missDetail(act, g),
      child: DCard(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${g['name']}', textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text('طُلبت ${fmtNum(_n(g['n']))} مرة${stats ? ' • في ${fmtNum(_n(g['d']))} يوم' : ''} • آخر طلب: ${dmy(_s(g['last']))}', style: TextStyle(color: context.cTextSub, fontSize: 12)),
              Row(children: [_tag(st.$1, st.$2), if (_i(g['wait']) > 0) _tag('${fmtNum(_n(g['wait']))} زبون ينتظر الاتصال', DiwanColors.goldDark)]),
            ]),
          ),
          if (_s(v[1]).isNotEmpty) Text('${v[0]}', style: TextStyle(color: _vc('${v[1]}'), fontWeight: FontWeight.w800, fontSize: 12)),
          if (stats && v[1] == 'ok')
            IconButton(
              tooltip: 'أضف للطلبية',
              icon: const Icon(LucideIcons.shoppingCart, size: 18),
              onPressed: () async {
                await act.toOrder('${g['key']}', _per);
                _re();
              },
            ),
        ]),
      ),
    );
  }

  List<Widget> _missAll(FollowActions act, Map<String, dynamic> r) {
    final gs = [for (final g in (r['groups'] as List? ?? const [])) Map<String, dynamic>.from(g as Map)];
    final q = _q.trim().toLowerCase();
    return [
      SizedBox(width: 300, child: TextField(decoration: const InputDecoration(hintText: 'بحث في المواد المطلوبة', isDense: true, prefixIcon: Icon(LucideIcons.search, size: 18)), onChanged: (v) => setState(() => _q = v))),
      const SizedBox(height: 8),
      if (gs.isEmpty) Padding(padding: const EdgeInsets.all(30), child: Center(child: Text('لا توجد طلبات مسجّلة بعد.', style: TextStyle(color: context.cTextSub)))),
      for (final g in gs)
        if (q.isEmpty || '${g['name']}'.toLowerCase().contains(q)) _groupRow(act, g),
    ];
  }

  List<Widget> _missCalls(FollowActions act, Map<String, dynamic> r) {
    final calls = [for (final c in (r['calls'] as List? ?? const [])) Map<String, dynamic>.from(c as Map)];
    if (calls.isEmpty) {
      return [Padding(padding: const EdgeInsets.all(30), child: Center(child: Text(_view == 'call' ? 'لا توجد طلبات بانتظار الاتصال. أدخل رقم الزبون عند التسجيل.' : 'لا توجد طلبات منتهية.', style: TextStyle(color: context.cTextSub))))];
    }
    return [
      for (final c in calls)
        InkWell(
          onTap: () => _callDetail(act, c),
          child: DCard(
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_s((c['rec'] as Map)['item']), textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text([_s((c['rec'] as Map)['customer']), _s((c['rec'] as Map)['phone'])].where((x) => x.isNotEmpty).join(' • '), style: TextStyle(color: context.cTextSub, fontSize: 12)),
                  Text('${dmy(_s((c['rec'] as Map)['date']))}${(c['rec'] as Map)['status'] == 'open' && _i(c['ago']) > 0 ? ' • منذ ${fmtNum(_n(c['ago']))} يوماً' : ''}', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                ]),
              ),
              if ((c['rec'] as Map)['status'] == 'open') Text(c['inStock'] == true ? 'متوفرة الآن' : 'بانتظار التوفر', style: TextStyle(color: c['inStock'] == true ? DiwanColors.success : DiwanColors.goldDark, fontWeight: FontWeight.w800, fontSize: 12)),
            ]),
          ),
        ),
    ];
  }

  List<Widget> _missStats(FollowActions act, Map<String, dynamic> r) {
    final gs = [for (final g in (r['groups'] as List? ?? const [])) Map<String, dynamic>.from(g as Map)];
    final nOk = gs.where((g) => (g['verdict'] as List)[1] == 'ok').length;
    final trials = [for (final t in (r['trials'] as List? ?? const [])) Map<String, dynamic>.from(t as Map)];
    final pairs = [for (final p in (r['pairs'] as List? ?? const [])) p as List];
    Widget sec(String title, List<Map<String, dynamic>> l) => l.isEmpty
        ? const SizedBox.shrink()
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.fromLTRB(2, 10, 2, 4), child: Text('$title (${fmtNum(l.length)})', style: const TextStyle(fontWeight: FontWeight.w900))),
            for (final g in l) _groupRow(act, g, stats: true),
          ]);
    return [
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: sumCard(context, 'طلبات', fmtNum(_n(r['tot'])))),
          const SizedBox(width: 8),
          Expanded(child: sumCard(context, 'مواد', fmtNum(gs.length))),
          const SizedBox(width: 8),
          Expanded(child: sumCard(context, 'للتوفير', fmtNum(nOk), color: DiwanColors.success)),
          const SizedBox(width: 8),
          Expanded(child: sumCard(context, 'مبيعات ضائعة (تقدير)', '${fmtNum(_n(r['lost']))} د.ع', color: DiwanColors.danger)),
        ]),
      ),
      if (trials.isNotEmpty) ...[
        const Padding(padding: EdgeInsets.fromLTRB(2, 12, 2, 4), child: Text('قيد التجربة', style: TextStyle(fontWeight: FontWeight.w900))),
        for (final t in trials)
          DCard(
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${t['name']}', textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text('بدأت ${dmy(_s(t['start']))} • ${fmtNum(_n(t['days']) > 30 ? 30 : _n(t['days']))} من 30 يوماً • المباع ${fmtNum(_n(t['sold']))} من ${fmtNum(_n(t['need']))} عبوة', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                ]),
              ),
              Text('${(t['v'] as List)[0]}', style: TextStyle(color: _vc('${(t['v'] as List)[1]}'), fontWeight: FontWeight.w800)),
              IconButton(
                tooltip: 'حذف التجربة',
                icon: const Icon(LucideIcons.trash2, size: 18),
                onPressed: () async {
                  final ok = await showDiwanConfirm(context, title: 'حذف هذه التجربة؟', message: 'لا يمكن التراجع عن الحذف.', confirmLabel: 'حذف', cancelLabel: 'إلغاء', danger: true);
                  if (ok) {
                    await act.trialDel('${t['id']}');
                    _re();
                  }
                },
              ),
            ]),
          ),
      ],
      if (pairs.isNotEmpty) ...[
        const Padding(padding: EdgeInsets.fromLTRB(2, 12, 2, 4), child: Text('أسماء قد تكون مكررة', style: TextStyle(fontWeight: FontWeight.w900))),
        for (final p in pairs)
          DCard(
            child: Row(children: [
              Expanded(child: Text('${p[1]}  ≈  ${p[3]}', textDirection: TextDirection.ltr)),
              OutlinedButton(
                onPressed: () async {
                  final ok = await showDiwanConfirm(context, title: 'دمج الاسمين؟', message: '${p[1]}  ≈  ${p[3]}', confirmLabel: 'دمج', cancelLabel: 'إلغاء');
                  if (ok) {
                    await act.mergePair('${p[0]}', '${p[2]}', _per, ask: true);
                    _re();
                  }
                },
                child: const Text('دمج'),
              ),
            ]),
          ),
      ],
      sec('يستحق التوفير', [for (final g in gs) if ((g['verdict'] as List)[1] == 'ok') g]),
      sec('راقب', [for (final g in gs) if ((g['verdict'] as List)[1] == 'wb') g]),
      sec('طلبات عابرة', [for (final g in gs) if (_s((g['verdict'] as List)[1]).isEmpty) g]),
      if (gs.isEmpty) Padding(padding: const EdgeInsets.all(30), child: Center(child: Text('لا توجد طلبات مسجّلة في هذه المدة.', style: TextStyle(color: context.cTextSub)))),
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text('«يستحق التوفير»: ${_per == 0 || _per >= 90 ? 4 : 3} طلبات فأكثر في أيام مختلفة، وأغلب الزبائن لم يقبلوا البديل، ومن أكثر من زبون مسمّى. «راقب»: طلبان فأكثر. المبيعات الضائعة تقدير بسعر البيع لمن لم يقبل البديل.', style: TextStyle(color: context.cTextSub, fontSize: 12)),
      ),
    ];
  }

  Future<void> _missNew(FollowActions act, {Object? pid, String name = ''}) async {
    final d = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => MissDialog(ref: ref, pid: pid, name: name));
    if (d == null) return;
    await act.saveMiss(d);
    _re();
  }

  Future<void> _missDetail(FollowActions act, Map<String, dynamic> g) async {
    final rows = [for (final r in (g['rows'] as List)) Map<String, dynamic>.from(r as Map)];
    final why = [for (final e in ((g['why'] as Map?) ?? const {}).entries) '${missWhy[e.key] ?? e.key} ${fmtNum(_n(e.value))}'].join(' • ');
    final key = '${g['key']}';
    final pid = g['pid'];
    final pick = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('تفاصيل الطلب'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              kvRow(dc, 'المادة', '${g['name']}', ltr: true),
              kvRow(dc, 'عدد الطلبات', fmtNum(_n(g['n']))),
              if (_i(g['allN']) > _i(g['n'])) kvRow(dc, 'إجمالي كل الفترات', fmtNum(_n(g['allN']))),
              kvRow(dc, 'أيام مختلفة', fmtNum(_n(g['d']))),
              kvRow(dc, 'زبائن مسمّون', fmtNum(_n(g['cust']))),
              kvRow(dc, 'قبلوا البديل', fmtNum(_n(g['acc']))),
              if (_i(g['rx']) > 0) kvRow(dc, 'بوصفة طبية', fmtNum(_n(g['rx']))),
              if (why.isNotEmpty) kvRow(dc, 'الأسباب', why),
              if (_n(g['lost']) > 0) kvRow(dc, 'مبيعات ضائعة (تقدير)', '${fmtNum(_n(g['lost']))} د.ع'),
              kvRow(dc, 'آخر 8 أسابيع', (g['wk'] as List).map((e) => fmtNum(_n(e))).join(' ‹ ')),
              const Divider(),
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text('${dmy(_s(r['date']))} • ${missAlt[_s(r['alt'])] ?? ''}${_s(r['customer']).isNotEmpty ? ' • ${r['customer']}' : ''}${_s(r['phone']).isNotEmpty ? ' • ${r['phone']}' : ''}', style: TextStyle(color: dc.cTextSub, fontSize: 12)),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, 'order'), child: const Text('أضف للطلبية')),
          if (pid != null) TextButton(onPressed: () => Navigator.pop(dc, 'trial'), child: const Text('تجربة توفير 30 يوماً')),
          TextButton(onPressed: () => Navigator.pop(dc, 'again'), child: const Text('تسجيل طلب آخر')),
          if (pid == null) TextButton(onPressed: () => Navigator.pop(dc, 'link'), child: const Text('ربط بمادة من الكتالوج')),
          TextButton(onPressed: () => Navigator.pop(dc, 'del'), child: const Text('حذف السجلات', style: TextStyle(color: DiwanColors.danger))),
          TextButton(onPressed: () => Navigator.pop(dc), child: const Text('إغلاق')),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    switch (pick) {
      case 'order':
        await act.toOrder(key, _per);
      case 'trial':
        final ok = await showDiwanConfirm(context, title: 'بدء تجربة توفير 30 يوماً؟', message: 'تُضاف المادة إلى قائمة الطلبية، وتُقاس مبيعاتها 30 يوماً.', confirmLabel: 'بدء', cancelLabel: 'إلغاء');
        if (ok) await act.trialStart(key, _per);
      case 'again':
        await _missNew(act, pid: pid, name: '${g['name']}');
      case 'link':
        final p = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => ProductPickDialog(ref: ref, title: 'ربط بمادة من الكتالوج'));
        if (p != null && mounted) {
          final ok = await showDiwanConfirm(context, title: 'ربط الطلبات بهذه المادة؟', message: '${p['name']}', confirmLabel: 'ربط', cancelLabel: 'إلغاء');
          if (ok) await act.merge(key, p['id'], '${p['name']}', _per);
        }
      case 'del':
        final ok = await showDiwanConfirm(context, title: 'حذف سجلات هذه المادة؟', message: 'سيُحذف ${fmtNum(_n(g['allN']))} سجلاً نهائياً ولا يمكن التراجع.', confirmLabel: 'حذف', cancelLabel: 'إلغاء', danger: true);
        if (ok) await act.delGroup(key, _per);
    }
    _re();
  }

  Future<void> _callDetail(FollowActions act, Map<String, dynamic> c) async {
    final r = Map<String, dynamic>.from(c['rec'] as Map);
    final open = r['status'] == 'open';
    final pick = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        title: const Text('طلب زبون'),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            kvRow(dc, 'المادة', _s(r['item']), ltr: true),
            if (open) kvRow(dc, 'الحالة', c['inStock'] == true ? 'متوفرة الآن' : 'بانتظار التوفر'),
            if (_s(r['customer']).isNotEmpty) kvRow(dc, 'الزبون', _s(r['customer'])),
            kvRow(dc, 'الهاتف', _s(r['phone']), ltr: true),
            kvRow(dc, 'التاريخ', dmy(_s(r['date']))),
            if (_s(r['by']).isNotEmpty) kvRow(dc, 'سجّله', _s(r['by'])),
            if (_s(r['alt']).isNotEmpty) kvRow(dc, 'ماذا فعل', missAlt[_s(r['alt'])] ?? ''),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, 'copy'), child: const Text('نسخ الرقم')),
          if (open) TextButton(onPressed: () => Navigator.pop(dc, 'called'), child: const Text('تم الاتصال')),
          if (open) TextButton(onPressed: () => Navigator.pop(dc, 'dropped'), child: const Text('إنهاء دون اتصال')),
          if (!open) TextButton(onPressed: () => Navigator.pop(dc, 'open'), child: const Text('إعادة للانتظار')),
          TextButton(onPressed: () => Navigator.pop(dc, 'del'), child: const Text('حذف', style: TextStyle(color: DiwanColors.danger))),
          TextButton(onPressed: () => Navigator.pop(dc), child: const Text('إغلاق')),
        ],
      ),
    );
    if (pick == null) return;
    if (pick == 'copy') {
      await Clipboard.setData(ClipboardData(text: _s(r['phone'])));
      return;
    }
    await act.callAct('${r['id']}', pick, pre: pick == 'dropped' ? const {'إنهاء هذا الطلب؟': true} : (pick == 'del' ? const {'حذف هذا الطلب؟': true} : const {}));
    _re();
  }

  // ---------- وعود المندوبين / المواد المأخوذة ----------
  Widget _promTab(FollowActions act, UserProfile u) => _fuTab(act, u, 'promise');
  Widget _loanTab(FollowActions act, UserProfile u) => _fuTab(act, u, 'loan');

  Widget _fuTab(FollowActions act, UserProfile u, String type) {
    final r = act.rows({'tab': type, 'seg': _seg, 'q': _q});
    if (r == null) return const SizedBox.shrink();
    final rows = [for (final x in (r['rows'] as List)) Map<String, dynamic>.from(x as Map)];
    final late = _i(r['late']);
    final segs = [('open', 'المفتوحة'), ('late', 'المتأخرة${late > 0 ? ' (${fmtNum(late)})' : ''}'), ('done', 'المنتهية'), ('all', 'الكل')];
    final pst = Map<String, dynamic>.from(r['pst'] as Map), lst = Map<String, dynamic>.from(r['lst'] as Map);
    return ListView(padding: const EdgeInsets.all(12), children: [
      Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        FilledButton.icon(style: _gold(), onPressed: () => _form(act, type), icon: const Icon(LucideIcons.plus, size: 18), label: Text(type == 'loan' ? 'مادة مأخوذة جديدة' : 'وعد جديد من مندوب', style: const TextStyle(fontWeight: FontWeight.w800))),
        for (final s in segs) ChoiceChip(label: Text(s.$2), selected: _seg == s.$1, onSelected: (_) => setState(() => _seg = s.$1)),
        SizedBox(
          width: 340,
          child: TextFormField(
            key: ValueKey('fq$type'),
            initialValue: _q,
            decoration: const InputDecoration(hintText: 'بحث بالمندوب أو الشركة أو المادة', isDense: true, prefixIcon: Icon(LucideIcons.search, size: 18)),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        if (u.isOwner)
          SizedBox(
            width: 150,
            child: TextFormField(
              key: ValueKey('days${r['days']}'),
              initialValue: '${r['days']}',
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'مدة التذكير (أيام)', isDense: true),
              onFieldSubmitted: (v) async {
                final n = int.tryParse(v) ?? 0;
                if (n > 0 && n <= 365) {
                  await act.setDays(n);
                  _re();
                }
              },
            ),
          ),
      ]),
      const SizedBox(height: 8),
      if (rows.isEmpty) Padding(padding: const EdgeInsets.all(30), child: Center(child: Text('لا توجد عناصر.', style: TextStyle(color: context.cTextSub)))),
      for (final x in rows) _fuCard(act, x, x['type'] == 'promise' ? pst : lst),
    ]);
  }

  Widget _fuCard(FollowActions act, Map<String, dynamic> x, Map<String, dynamic> stMap) {
    final r = Map<String, dynamic>.from(x['rec'] as Map);
    final st = stMap[_s(r['status'])] as List?;
    final late = x['late'] == true;
    final isP = r['type'] == 'promise';
    final who = isP ? [_s(r['rep']), _s(r['company'])].where((e) => e.isNotEmpty).join(' • ') : [_s(r['person']), _s(r['rep']).isNotEmpty ? 'المندوب: ${r['rep']}' : '', _s(r['company'])].where((e) => e.isNotEmpty).join(' • ');
    final qty = isP ? (_s(r['bonus']).isNotEmpty ? 'بونص: ${r['bonus']}' : '') : (r['mode'] == 'amount' ? 'مبلغ: ${fmtNum(_n(r['amount']))} د.ع' : [if (_i(r['qty']) > 0) '${_i(r['qty'])} علبة', if (_i(r['loose']) > 0) '${_i(r['loose'])} جزء'].join(' + '));
    final cls = _s(st?[1]);
    final col = cls == 'ok' ? DiwanColors.success : (cls == 'bad' ? DiwanColors.danger : DiwanColors.goldDark);
    return InkWell(
      onTap: () => _fuDetail(act, x),
      child: DCard(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_s(r['item']).isNotEmpty ? _s(r['item']) : 'تعويض بمبلغ', textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('$who${qty.isNotEmpty ? ' • $qty' : ''}', style: TextStyle(color: context.cTextSub, fontSize: 12)),
              Text('${dmy(_s(r['date']))}${x['open'] == true && _i(x['ago']) > 0 ? ' • منذ ${fmtNum(_n(x['ago']))} يوماً' : ''}', style: TextStyle(color: context.cTextSub, fontSize: 12)),
            ]),
          ),
          Text(late ? 'متأخرة' : _s(st?[0]), style: TextStyle(color: late ? DiwanColors.danger : col, fontWeight: FontWeight.w800, fontSize: 12)),
        ]),
      ),
    );
  }

  Future<void> _fuDetail(FollowActions act, Map<String, dynamic> x) async {
    final r = Map<String, dynamic>.from(x['rec'] as Map);
    final isP = r['type'] == 'promise';
    final status = _s(r['status']);
    final acts = <(String, String)>[];
    if (isP) {
      if (status == 'wait_pull') acts.add(('pulled', 'تم سحب المادة'));
      if (status == 'wait_pull' || status == 'wait_bonus') {
        if (status == 'wait_bonus') acts.add(('received', 'تم استلام البونص'));
        acts.add(('failed', 'لم يُوفِ بالوعد'));
      } else {
        acts.add(('reopen', 'إعادة فتح'));
      }
    } else {
      if (status == 'open') {
        acts.add(('returned', 'أُعيدت المادة'));
        acts.add(('settled', 'سُوّيت بمبلغ أو مواد مكافئة'));
      } else {
        acts.add(('reopen', 'إعادة فتح'));
      }
    }
    acts
      ..add(('edit', 'تعديل'))
      ..add(('del', 'حذف'));
    final late = x['late'] == true;
    String d0(Object? v) => _s(v).isEmpty ? '' : dmy(_s(v));
    final rows = isP
        ? [('المندوب', _s(r['rep'])), ('الشركة', _s(r['company'])), ('الهاتف', _s(r['phone'])), ('المادة', _s(r['item'])), ('الكمية المطلوب سحبها', _i(r['qty']) > 0 ? '${_i(r['qty'])}' : ''), ('المذخر', _s(r['supplier'])), ('البونص الموعود', _s(r['bonus'])), ('التاريخ', d0(r['date'])), ('تاريخ السحب', d0(r['pulledAt'])), ('تاريخ الإنهاء', d0(r['doneAt'])), ('ملاحظة', _s(r['note'])), ('سجّله', _s(r['by']))]
        : [('الشخص', _s(r['person'])), ('المندوب', _s(r['rep'])), ('الشركة', _s(r['company'])), ('الهاتف', _s(r['phone'])), ('المادة', _s(r['item'])), ('العلب', _i(r['qty']) > 0 ? '${_i(r['qty'])}' : ''), ('الأجزاء', _i(r['loose']) > 0 ? '${_i(r['loose'])}' : ''), ('المبلغ', _n(r['amount']) > 0 ? '${fmtNum(_n(r['amount']))} د.ع' : ''), ('التاريخ', d0(r['date'])), ('خُصمت من المخزن', r['stockOut'] == true ? 'نعم' : ''), ('التسوية', _s(r['settle'])), ('تاريخ الإنهاء', d0(r['doneAt'])), ('ملاحظة', _s(r['note'])), ('سجّله', _s(r['by']))];
    final pick = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(isP ? 'وعد بونص' : 'مادة مأخوذة'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (late) const Padding(padding: EdgeInsets.only(bottom: 6), child: Text('متأخرة عن مدة التذكير', style: TextStyle(color: DiwanColors.danger, fontWeight: FontWeight.w800))),
              for (final e in rows)
                if (e.$2.isNotEmpty) kvRow(dc, e.$1, e.$2),
            ]),
          ),
        ),
        actions: [
          for (final a in acts) TextButton(onPressed: () => Navigator.pop(dc, a.$1), child: Text(a.$2, style: TextStyle(color: a.$1 == 'del' || a.$1 == 'failed' ? DiwanColors.danger : null))),
          TextButton(onPressed: () => Navigator.pop(dc), child: const Text('إغلاق')),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    final id = '${r['id']}';
    switch (pick) {
      case 'edit':
        await _form(act, '${r['type']}', edit: r);
      case 'settled':
        final v = await showFields(context, title: 'كيف تمت التسوية؟', fields: [FSpec('t', 'مبلغ أو مواد مكافئة', initial: _n(r['amount']) > 0 ? '${fmtNum(_n(r['amount']))} د.ع' : '')], validate: (v) => (v['t'] ?? '').trim().isEmpty ? 'اكتب كيف تمت التسوية' : null);
        if (v != null) await act.action(id, 'settled', pre: const {'كيف تمت التسوية؟': true}, input: v['t']!.trim());
      case 'del':
        final back = r['type'] == 'loan' && r['stockOut'] == true && status == 'open';
        var restore = false;
        if (back) {
          restore = await showDiwanConfirm(context, title: 'إرجاع الكمية إلى المخزن؟', message: 'المادة ما زالت مخصومة من المخزن. اختر «إرجاع» لإعادة الكمية ثم الحذف، أو «بلا إرجاع» للحذف فقط.', confirmLabel: 'إرجاع', cancelLabel: 'بلا إرجاع');
          if (!mounted) return;
        }
        final ok = await showDiwanConfirm(context, title: 'حذف هذا السجل؟', message: 'لا يمكن التراجع عن الحذف.', confirmLabel: 'حذف', cancelLabel: 'إلغاء', danger: true);
        if (ok) await act.action(id, 'del', pre: restore ? const {'حذف هذا السجل؟': true} : const {}, deny: back && !restore ? const {'حذف هذا السجل؟': true} : const {});
      case 'failed':
        await act.action(id, 'failed', pre: const {'تسجيل أنه لم يُوفِ؟': true});
      case 'returned':
        await act.action(id, 'returned', pre: const {'تأكيد إعادة المادة؟': true});
      case 'reopen':
        await act.action(id, 'reopen', pre: const {'إعادة فتح المادة؟': true});
      default:
        await act.action(id, pick);
    }
    _re();
  }

  Future<void> _form(FollowActions act, String type, {Map<String, dynamic>? edit}) async {
    final d = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => FuFormDialog(ref: ref, act: act, type: type, edit: edit));
    if (d == null) return;
    await act.save(d, editId: edit == null ? null : '${edit['id']}');
    _re();
  }

  // ---------- المندوبون ----------
  Widget _repsTab(FollowActions act, UserProfile u) {
    final r = act.reps();
    final reps = [for (final g in (r?['reps'] as List? ?? const [])) Map<String, dynamic>.from(g as Map)];
    if (reps.isEmpty) return Center(child: Text('يظهر المندوبون هنا بعد تسجيل وعودهم.', style: TextStyle(color: context.cTextSub)));
    return ListView(padding: const EdgeInsets.all(12), children: [
      for (final g in reps)
        InkWell(
          onTap: () => setState(() {
            _tab = 1;
            _seg = 'all';
            _q = '${g['name']}';
          }),
          child: DCard(
            child: Row(children: [
              CircleAvatar(backgroundColor: DiwanColors.navy, child: Text(_s(g['name']).isEmpty ? '؟' : String.fromCharCodes([_s(g['name']).runes.first]), style: const TextStyle(color: DiwanColors.gold))),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${g['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text('${_s(g['company']).isEmpty ? 'شركة غير مسجّلة' : g['company']}${_s(g['phone']).isNotEmpty ? ' • ${g['phone']}' : ''}', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                  Text('وعود: ${fmtNum(_n(g['n']))} • وفّى: ${fmtNum(_n(g['ok']))} • لم يُوفِ: ${fmtNum(_n(g['bad']))} • مفتوحة: ${fmtNum(_n(g['open']))}', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                ]),
              ),
              Text(_i(g['bad']) > 0 ? 'خلف ${fmtNum(_n(g['bad']))}' : (_i(g['late']) > 0 ? 'متأخر' : 'جيد'), style: TextStyle(color: _i(g['bad']) > 0 ? DiwanColors.danger : (_i(g['late']) > 0 ? DiwanColors.goldDark : DiwanColors.success), fontWeight: FontWeight.w800)),
            ]),
          ),
        ),
    ]);
  }
}
