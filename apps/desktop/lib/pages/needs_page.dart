import 'dart:io';

import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';
import 'ledger_forms.dart';
import 'needs_actions.dart';
import 'purch_data.dart';
import 'purch_log.dart' show dmy;

num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;

/// النواقص وطلب الشراء. الاقتراحات والحسابات من needs.js وsmartpo.js نفسهما؛ الحالة والطلبات محفوظة على هذا الجهاز فقط كالويب.
class NeedsPage extends ConsumerStatefulWidget {
  const NeedsPage({super.key, this.tab = 0});
  final int tab;
  @override
  ConsumerState<NeedsPage> createState() => _NeedsPageState();
}

class _NeedsPageState extends ConsumerState<NeedsPage> {
  static const _tabs = ['list', 'mine', 'dead', 'orders'];
  late int _tab = widget.tab.clamp(0, 3);
  String _q = '', _supF = '', _orderId = '';
  bool _noAlt = false, _ready = false;
  final Set<Object> _sel = {};

  @override
  void initState() {
    super.initState();
    () async {
      await NeedsActions.loadLocal(ref);
      if (mounted) setState(() => _ready = true);
      // فواتير الفترة لمعدل البيع (مرة باليوم)
      final act = NeedsActions(ref, context);
      final r = act.list({'tab': 'list'});
      if (r != null && (r['cfg']?['on'] != false)) {
        try {
          await act.loadSales(Map<String, dynamic>.from(r['cfg'] as Map));
        } catch (_) {}
        if (mounted) setState(() {});
      }
    }();
  }

  void _re() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(purchProvider).value;
    final cat = ref.watch(catalogProvider).value;
    ref.watch(needsLsProvider);
    ref.watch(needsBillsProvider);
    if (d == null || cat == null || !_ready) return const Center(child: CircularProgressIndicator());
    final act = NeedsActions(ref, context);
    final tabName = _tabs[_tab];
    final r = act.list({'tab': tabName, 'q': _q, 'supF': _supF, 'noAlt': _noAlt});
    if (r == null) return const SizedBox.shrink();
    final labels = [
      'النواقص (${fmtNum(_n(r['nAuto']))})',
      'قائمتي (${fmtNum(_n(r['nMine']))})',
      if (_n(r['nDead']) > 0 || _tab == 2) 'راكدة (${fmtNum(_n(r['nDead']))})' else 'راكدة',
      'الطلبات${_n(r['openOrd']) > 0 ? ' (${fmtNum(_n(r['openOrd']))})' : ''}',
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DiwanTabs(labels: labels, index: _tab, onChanged: (i) => setState(() {
            _tab = i;
            _sel.clear();
            _orderId = '';
            _q = '';
          })),
      Expanded(child: tabName == 'orders' ? _orders(act, r) : (tabName == 'dead' ? _dead(act, r) : _list(act, r, tabName))),
    ]);
  }

  // ---------- النواقص / قائمتي ----------
  Widget _list(NeedsActions act, Map<String, dynamic> r, String tab) {
    final rows = [for (final e in (r['rows'] as List? ?? const [])) Map<String, dynamic>.from(e as Map)];
    final sups = [for (final s in (r['sups'] as List? ?? const [])) '$s'];
    final allOn = rows.isNotEmpty && rows.every((x) => _sel.contains(x['id']));
    final nSel = _sel.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 260,
            child: TextField(
              decoration: const InputDecoration(hintText: 'بحث في القائمة', isDense: true, prefixIcon: Icon(LucideIcons.search, size: 18)),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          SizedBox(
            width: 190,
            child: DropdownButtonFormField<String>(
              initialValue: sups.contains(_supF) || _supF == '__none' ? _supF : '',
              decoration: const InputDecoration(labelText: 'المذخر', isDense: true),
              items: [
                const DropdownMenuItem(value: '', child: Text('كل المذاخر')),
                for (final s in sups) DropdownMenuItem(value: s, child: Text(s)),
                if (r['noSup'] == true) const DropdownMenuItem(value: '__none', child: Text('بلا مذخر')),
              ],
              onChanged: (v) => setState(() => _supF = v ?? ''),
            ),
          ),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Switch(value: _noAlt, onChanged: (v) => setState(() => _noAlt = v)),
            const Text('بلا بديل متوفر'),
          ]),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: DiwanColors.navy, minimumSize: const Size(0, 40)),
            onPressed: () => _addDialog(act),
            icon: const Icon(LucideIcons.plus, size: 18),
            label: const Text('إضافة مادة'),
          ),
          if (tab == 'list') _settings(act, r),
        ]),
      ),
      if (tab == 'list' && _n(r['hid']) > 0 && r['counted'] == true)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text('مخفية الآن: ${fmtNum(_n(r['hid']))} مادة غير مجرودة، لأن كمياتها غير موثوقة.', style: TextStyle(color: context.cTextSub, fontSize: 12)),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 12, 0),
        child: Row(children: [
          Checkbox(value: allOn, onChanged: (v) => setState(() => v == true ? _sel.addAll(rows.map((x) => x['id'] as Object)) : _sel.removeAll(rows.map((x) => x['id'] as Object)))),
          Text('تحديد الكل (${fmtNum(rows.length)})'),
        ]),
      ),
      Expanded(
        child: rows.isEmpty
            ? Center(child: Text(tab == 'mine' ? 'قائمتك فارغة. أضف موادك بالزر أعلاه.' : 'لا توجد مواد ناقصة.', style: TextStyle(color: context.cTextSub)))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                itemCount: rows.length,
                itemBuilder: (_, i) => _row(act, rows[i], tab),
              ),
      ),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: context.cSurface, border: Border(top: BorderSide(color: context.cBorder))),
        child: Row(children: [
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy, minimumSize: const Size(0, 44)),
              onPressed: nSel == 0 ? null : () => _issue(act, r),
              icon: const Icon(LucideIcons.shoppingCart, size: 18),
              label: Text(nSel == 0 ? 'حدّد المواد لإصدار الطلب' : 'إصدار طلب بـ ${fmtNum(nSel)} مادة', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ]),
      ),
    ]);
  }

  Widget _row(NeedsActions act, Map<String, dynamic> x, String tab) {
    final id = x['id'] as Object;
    final extras = [for (final e in (x['extras'] as List? ?? const [])) '$e'];
    final alts = [for (final a in (x['alts'] as List? ?? const [])) Map<String, dynamic>.from(a as Map)];
    final custom = x['custom'] == true;
    final qty = _n(x['qty']).toInt();
    return DCard(
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Checkbox(value: _sel.contains(id), onChanged: (v) => setState(() => v == true ? _sel.add(id) : _sel.remove(id))),
        const SizedBox(width: 4),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${x['name']}', textDirection: custom ? null : TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(
              custom ? 'مادة خارج المخزن • مضافة يدوياً' : 'المتوفر: ${x['stock']} • ${x['info']}${'${x['sup']}'.isNotEmpty ? ' • ${x['sup']}' : ''}${x['manual'] == true && tab != 'mine' ? ' • مضافة يدوياً' : ''}',
              style: TextStyle(color: context.cTextSub, fontSize: 12),
            ),
            if (extras.isNotEmpty) Text(extras.join(' • '), style: const TextStyle(color: DiwanColors.goldDark, fontSize: 12)),
            for (final a in alts) Text('بديل: ${a['name']} — المتوفر ${a['stock']}', textDirection: TextDirection.ltr, style: TextStyle(color: context.cTextSub, fontSize: 11)),
          ]),
        ),
        const SizedBox(width: 8),
        IconButton(icon: const Icon(LucideIcons.minus, size: 16), onPressed: qty <= 1 ? null : () async { await act.setQty(id, qty - 1); _re(); }),
        SizedBox(
          width: 52,
          child: TextFormField(
            key: ValueKey('q$id-$qty'),
            initialValue: '$qty',
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(isDense: true),
            onFieldSubmitted: (v) async { await act.setQty(id, int.tryParse(v) ?? 1); _re(); },
          ),
        ),
        IconButton(icon: const Icon(LucideIcons.plus, size: 16), onPressed: () async { await act.setQty(id, qty + 1); _re(); }),
        if (_hasSupChoice(act))
          IconButton(tooltip: 'تعيين المذخر', icon: const Icon(LucideIcons.truck, size: 18), onPressed: custom ? null : () => _supPick(act, id, '${x['sup']}')),
        IconButton(
          tooltip: tab == 'mine' ? 'إزالة من قائمتي' : 'إزالة من النواقص',
          icon: const Icon(LucideIcons.x, size: 18),
          onPressed: () async {
            final ok = tab == 'mine' ? await act.unmine(id) : await act.remove(id);
            if (ok) _sel.remove(id);
            _re();
          },
        ),
      ]),
    );
  }

  bool _hasSupChoice(NeedsActions act) => true;

  Future<void> _supPick(NeedsActions act, Object id, String cur) async {
    final names = ref.read(purchProvider).value?.supplierNames ?? const <String>[];
    final v = await showFields(context, title: 'تعيين المذخر', fields: [FSpec('s', 'المذخر', initial: cur, kind: FKind.select, options: [('', 'بلا مذخر'), for (final n in names) (n, n)])]);
    if (v == null) return;
    await act.supSet(id, v['s'] ?? '');
    _re();
  }

  Widget _settings(NeedsActions act, Map<String, dynamic> r) {
    final c = Map<String, dynamic>.from(r['cfg'] as Map);
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
      onPressed: () async {
        List<(String, String)> o(List<int> a, String Function(int) f) => [for (final x in a) ('$x', f(x))];
        final v = await showFields(context, title: 'متى تُعدّ المادة ناقصة؟', width: 460, fields: [
          FSpec('counted', 'إظهار المواد المجرودة فقط', kind: FKind.toggle, initial: r['counted'] == true ? '1' : '0'),
          FSpec('on', 'احتساب الناقص من معدل البيع', kind: FKind.toggle, initial: c['on'] == false ? '0' : '1'),
          FSpec('lead', 'مدة التوريد', kind: FKind.select, initial: '${c['lead']}', options: o([1, 2, 3, 5, 7, 10, 14], (x) => '$x يوماً')),
          FSpec('safe', 'أيام الأمان', kind: FKind.select, initial: '${c['safe']}', options: o([0, 2, 3, 5, 7], (x) => '$x يوماً')),
          FSpec('review', 'مدة المراجعة', kind: FKind.select, initial: '${c['review']}', options: o([3, 7], (x) => '$x أيام')),
          FSpec('cover', 'مدة التغطية للطلب', kind: FKind.select, initial: '${c['cover']}', options: o([7, 14, 21, 30], (x) => '$x يوماً')),
          FSpec('weeks', 'قياس المبيعات', kind: FKind.select, initial: '${c['weeks']}', options: o([2, 4, 8, 12], (x) => 'آخر $x أسبوعاً')),
          FSpec('dead', 'الراكدة بعد', kind: FKind.select, initial: '${c['dead']}', options: o([60, 90, 120, 180], (x) => '$x يوماً')),
          FSpec('deadOn', 'إخفاء المواد الراكدة من النواقص', kind: FKind.toggle, initial: c['deadOn'] == false ? '0' : '1'),
        ], info: (_) => 'حد الطلب = معدل البيع اليومي × (مدة التوريد + أيام الأمان + مدة المراجعة). الحد العام للمخزن يُعدَّل من إعدادات المخزن.');
        if (v == null) return;
        if ((v['counted'] == '1') != (r['counted'] == true)) await act.counted(v['counted'] == '1');
        for (final k in ['lead', 'safe', 'review', 'cover', 'weeks', 'dead']) {
          if (v[k] != '${c[k]}') await act.spo(k, int.parse(v[k]!));
        }
        for (final k in ['on', 'deadOn']) {
          if ((v[k] == '1') != (c[k] != false)) await act.spo(k, v[k] == '1');
        }
        final cfg = act.list({'tab': 'list'})?['cfg'];
        if (cfg != null) {
          try {
            await act.loadSales(Map<String, dynamic>.from(cfg as Map));
          } catch (_) {}
        }
        _re();
      },
      icon: const Icon(LucideIcons.settings, size: 18),
      label: const Text('متى تُعدّ المادة ناقصة؟'),
    );
  }

  // ---------- إضافة مادة ----------
  Future<void> _addDialog(NeedsActions act) async {
    final picked = await showDialog<Object>(context: context, builder: (_) => _AddDlg(act: act));
    if (picked == null) return;
    if (picked is String) {
      await act.addCustom(picked);
      final ls = ref.read(needsLsProvider) ?? const {};
      _re();
      if (ls.isEmpty) return;
    } else {
      await act.addPick(picked);
      _sel.add(picked);
    }
    setState(() {
      _tab = 1;
      _q = '';
      _supF = '';
    });
  }

  // ---------- إصدار الطلب ----------
  Future<void> _issue(NeedsActions act, Map<String, dynamic> r) async {
    final names = [for (final s in (r['supNames'] as List? ?? const [])) '$s'];
    final v = await showFields(context, title: 'إصدار طلب شراء', width: 460, confirmLabel: 'إصدار', fields: [
      FSpec('sup', 'المذخر (للمواد التي بلا مذخر محدد)', kind: FKind.combo, options: [for (final n in names) (n, n)]),
      const FSpec('note', 'ملاحظة', kind: FKind.multiline),
    ], info: (_) => 'تُجمَّع المواد حسب مذخر كل مادة، ويُصدر طلب مستقل لكل مذخر.');
    if (v == null) return;
    final ok = await DiwanBusy.instance.run(() async => act.issue(_sel.toList(), (v['sup'] ?? '').trim(), (v['note'] ?? '').trim()));
    if (ok == true) {
      setState(() {
        _sel.clear();
        _tab = 3;
      });
    }
  }

  // ---------- راكدة ----------
  Widget _dead(NeedsActions act, Map<String, dynamic> r) {
    final rows = [for (final e in (r['rows'] as List? ?? const [])) Map<String, dynamic>.from(e as Map)];
    return ListView(padding: const EdgeInsets.all(12), children: [
      Text('مواد نافدة أو قليلة لكن لم تُبَع منذ ${fmtNum(_n((r['cfg'] as Map)['dead']))} يوماً، فلا تُطلب تلقائياً. اختر «إبقاء في النواقص» لمادة تريد طلبها رغم ذلك.', style: TextStyle(color: context.cTextSub)),
      const SizedBox(height: 8),
      if (rows.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('لا توجد مواد راكدة.'))),
      for (final x in rows)
        DCard(
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${x['name']}', textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text('المتوفر: ${x['stock']} • بلا مبيعات منذ ${fmtNum(_n(x['dead']))} يوماً', style: TextStyle(color: context.cTextSub, fontSize: 12)),
              ]),
            ),
            OutlinedButton(onPressed: () async { await act.keep(x['id'] as Object); _re(); }, child: const Text('إبقاء في النواقص')),
          ]),
        ),
    ]);
  }

  // ---------- الطلبات ----------
  Widget _orders(NeedsActions act, Map<String, dynamic> r) {
    final orders = [for (final e in (r['orders'] as List? ?? const [])) Map<String, dynamic>.from(e as Map)];
    if (orders.isEmpty) return Center(child: Text('لم تُصدر أي طلبات بعد.', style: TextStyle(color: context.cTextSub)));
    Map<String, dynamic>? cur;
    for (final o in orders) {
      if (o['id'] == _orderId) cur = o;
    }
    cur ??= orders.first;
    final curId = '${cur['id']}';
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        width: 340,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          for (final o in orders)
            InkWell(
              onTap: () => setState(() => _orderId = '${o['id']}'),
              child: DCard(
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${o['no']} • ${'${o['supplier']}'.isEmpty ? 'بلا مذخر' : o['supplier']}', style: TextStyle(fontWeight: o['id'] == curId ? FontWeight.w900 : FontWeight.w700)),
                      Text('${dmy('${o['date']}')} • ${fmtNum((o['items'] as List).length)} مادة', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                    ]),
                  ),
                  Text('${o['statTxt']}', style: TextStyle(color: o['status'] == 'received' ? DiwanColors.success : (o['late'] == true ? DiwanColors.danger : DiwanColors.goldDark), fontWeight: FontWeight.w700, fontSize: 12)),
                ]),
              ),
            ),
        ]),
      ),
      Expanded(child: _orderDetail(act, cur)),
    ]);
  }

  Widget _orderDetail(NeedsActions act, Map<String, dynamic> o) {
    final id = '${o['id']}';
    final items = [for (final x in (o['items'] as List)) Map<String, dynamic>.from(x as Map)];
    final done = o['status'] == 'received';
    return ListView(padding: const EdgeInsets.all(12), children: [
      DCard(
        child: Wrap(spacing: 28, runSpacing: 8, children: [
          _kv('الطلب', '${o['no']}'),
          _kv('المذخر', '${o['supplier']}'.isEmpty ? '—' : '${o['supplier']}'),
          _kv('التاريخ', dmy('${o['date']}')),
          _kv('المواد', fmtNum(items.length)),
          _kv('الحالة', '${o['statTxt']}'),
        ]),
      ),
      if ('${o['note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text('ملاحظة: ${o['note']}', style: TextStyle(color: context.cTextSub))),
      DCard(
        child: Column(children: [
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                SizedBox(width: 28, child: Text('${i + 1}', style: TextStyle(color: context.cTextSub))),
                Expanded(child: Text('${items[i]['name']}', textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w700))),
                Text('${_n(items[i]['rcv']) > 0 ? '${fmtNum(_n(items[i]['rcv']) < _n(items[i]['qty']) ? _n(items[i]['rcv']) : _n(items[i]['qty']))} / ' : ''}× ${fmtNum(_n(items[i]['qty']))}'),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: DiwanColors.success, minimumSize: const Size(0, 40)),
          onPressed: () => _wa(act, id, '${o['supplier']}'),
          icon: const Icon(LucideIcons.messageCircle, size: 18),
          label: const Text('إرسال واتساب'),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: act.orderText(id)));
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم نسخ نص الطلب'), duration: Duration(seconds: 2)));
          },
          icon: const Icon(LucideIcons.copy, size: 18),
          label: const Text('نسخ النص'),
        ),
        if (done)
          OutlinedButton(onPressed: () async { await act.reopen(id); _re(); }, child: const Text('إعادة فتح'))
        else
          FilledButton(style: FilledButton.styleFrom(backgroundColor: DiwanColors.navy, minimumSize: const Size(0, 40)), onPressed: () async { await act.receive(id); _re(); }, child: const Text('تم الاستلام')),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: DiwanColors.danger, minimumSize: const Size(0, 40)),
          onPressed: () async { await act.deleteOrder(id); _orderId = ''; _re(); },
          icon: const Icon(LucideIcons.trash2, size: 18),
          label: const Text('حذف الطلب'),
        ),
      ]),
    ]);
  }

  Future<void> _wa(NeedsActions act, String id, String sup) async {
    final ph = act.supplierPhone(sup);
    final url = 'https://wa.me/$ph?text=${Uri.encodeComponent(act.orderText(id))}';
    await Process.run('cmd', ['/c', 'start', '', url.replaceAll('&', '^&')]);
  }

  Widget _kv(String k, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(k, style: TextStyle(color: context.cTextSub, fontSize: 12)),
        Text(v, style: const TextStyle(fontWeight: FontWeight.w800)),
      ]);
}

class _AddDlg extends StatefulWidget {
  const _AddDlg({required this.act});
  final NeedsActions act;
  @override
  State<_AddDlg> createState() => _AddDlgState();
}

class _AddDlgState extends State<_AddDlg> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final res = _q.trim().isEmpty ? const <Map<String, dynamic>>[] : widget.act.search(_q);
    return AlertDialog(
      title: const Text('إضافة مادة للقائمة'),
      content: SizedBox(
        width: 460,
        height: 380,
        child: Column(children: [
          TextField(autofocus: true, decoration: const InputDecoration(hintText: 'ابحث بالاسم أو الباركود', isDense: true), onChanged: (v) => setState(() => _q = v)),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(children: [
              for (final p in res)
                ListTile(
                  dense: true,
                  title: Text('${p['name']}', textDirection: TextDirection.ltr),
                  subtitle: Text('المتوفر: ${p['stock']}'),
                  onTap: () => Navigator.pop(context, p['id'] as Object),
                ),
              if (_q.trim().isNotEmpty && res.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('المادة غير موجودة في المخزن.')),
              if (_q.trim().isNotEmpty)
                ListTile(
                  dense: true,
                  leading: const Icon(LucideIcons.plus, size: 18),
                  title: Text('إضافة «${_q.trim()}» كمادة خارج المخزن'),
                  onTap: () => Navigator.pop(context, _q.trim()),
                ),
            ]),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق'))],
    );
  }
}
