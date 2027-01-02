// «مواد لم تدخل قوائم الجرد» (web count.js cnPending, cnPendRender,
// cnPendAdd): the stock items no count list names, each to be counted, merged,
// edited or deleted.
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/count_list.dart';
import '../../core/js.dart';
import '../../core/stock.dart';
import '../../data/count_lists.dart';
import '../app_state.dart';
import '../count_apply.dart';
import '../selling.dart';
import '../stock_changes.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/drop_list.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/tools.dart';
import '../widgets/common.dart';
import 'item_actions.dart' show mergeStart;
import 'item_form.dart' show openItemForm;
import '../web/tab_strip.dart';

const _line = Color(0xFFE2E8F0), _mute = Color(0xFF64748B), _page = Color(0xFFF8FAFC), _teal = Color(0xFF0F766E);
const _shown = 100;

class CountPendingScreen extends StatefulWidget {
  const CountPendingScreen({super.key});
  @override
  State<CountPendingScreen> createState() => _PendingState();
}

class _PendingState extends State<CountPendingScreen> {
  List<Json>? _lists;
  String _q = '', _f = 'all';
  bool _started = false;

  AppState get _s => AppScope.of(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<List<Json>> _local() async {
    final s = AppScope.read(context);
    return s.counts.overlay((await cachedCounts(s.db)).lists);
  }

  /// The phone's copy first, then the server's.
  Future<void> _load() async {
    final s = AppScope.read(context);
    final kept = await _local();
    if (mounted && kept.isNotEmpty) setState(() => _lists = kept);
    if (!mounted) return;
    final got = await s.busy(() => readCounts(s.db, s.remote));
    if (mounted) setState(() => _lists = s.counts.overlay(got.lists));
  }

  Future<void> _reload() async {
    final got = await _local();
    if (mounted) setState(() => _lists = got);
  }

  /// cnPendItems: not archived, in no list.
  List<Json> _items() {
    final used = {for (final l in _lists!) for (final r in countRows(l)) intOf(r['pid'])};
    bool out(Map p) => p['arch'] != true && !used.contains(intOf(p['id']));
    if (_q.trim().isNotEmpty) return _s.search(_q).where(out).toList();
    return _s.products.where(out).toList()..sort((a, b) => str(a['name']).compareTo(str(b['name'])));
  }

  Future<void> _add(Json p) async {
    final s = AppScope.read(context);
    if (!s.sellingOn || !(s.isOwner || s.can('invList'))) return webToast(context, 'لا تملك صلاحية الجرد', kind: SheetKind.warning);
    if (_lists!.isEmpty) return webAlert(context, 'أنشئ قائمة جرد أولاً', text: 'ادخل «قوائم الجرد» وأنشئ قائمة ثم عد هنا.', info: true);
    if (p['counted'] == true && !await appConfirm(context, title: 'المادة مجرودة سابقاً', text: 'هل تريد إضافتها إلى قائمة جرد رغم ذلك؟', confirm: 'نعم، أضفها')) return;
    if (!mounted) return;
    final got = await showDialog<({String list, String group, Map<String, int> counts})>(context: context, builder: (_) => _AddDialog(p, _lists!));
    if (got == null || !mounted) return;
    final now = await _local();
    final found = now.where((x) => x['id'] == got.list).firstOrNull;
    if (found == null) return;
    final l = (jsonDecode(jsonEncode(found)) as Map).cast<String, dynamic>();
    final pid = intOf(p['id']);
    countAdd(l, p, got.group, DateTime.now().millisecondsSinceEpoch);
    final rows = [for (final r in countRows(l)) if (intOf(r['pid']) == pid) r];
    for (final r in rows) {
      r['cnt'] = '${got.counts['${r['unit']}'] ?? countStock(p, r['unit'])}';
    }
    l['upd'] = DateTime.now().toUtc().toIso8601String();
    await s.counts.put(l);
    if (l['apply'] != false && s.canEditStock) {
      for (final r in rows) {
        await s.counts.queueApply({'list': l['id'], 'row': r['id'], 'pid': pid, 'unit': r['unit'], 'what': 'cnt', 'value': countInt(r['cnt'])});
      }
      final why = await s.applyCounts();
      if (why != null && mounted) webToast(context, why, kind: SheetKind.warning, ms: 3500);
    }
    await _reload();
    if (mounted) webToast(context, 'أُضيفت إلى «${str(l['name'])}»');
  }

  bool _mayChange() {
    if (_s.canEditStock) return true;
    webToast(context, 'هذا يحتاج صلاحية تعديل المواد', kind: SheetKind.warning);
    return false;
  }

  Future<void> _merge(Json p) async {
    if (!_mayChange()) return;
    await mergeStart(context, p);
    if (mounted) await _reload();
  }

  Future<void> _edit(Json p) async {
    if (!_mayChange()) return;
    await openItemForm(context, intOf(p['id']));
    if (mounted) setState(() {});
  }

  Future<void> _delete(Json p) async {
    if (!_mayChange()) return;
    final ok = await appConfirm(context, title: 'حذف المادة؟', text: '${str(p['name'])}\nتنتقل إلى «سلة المحذوفات» ويمكنك استعادتها خلال 30 يوماً.', confirm: 'حذف');
    if (!ok || !mounted) return;
    final s = AppScope.read(context);
    try {
      await s.busy(() => s.deleteItem(intOf(p['id'])));
    } on StockRefused catch (e) {
      if (mounted) webAlert(context, e.title == 'لم يُحفظ التعديل' ? 'لم يُحذف الصنف' : e.title, text: e.message);
      return;
    }
    if (mounted) {
      setState(() {});
      webToast(context, 'حُذفت المادة');
    }
  }

  Widget _button(String key, String label, Color bg, Color fg, VoidCallback onTap) => Expanded(
        child: GestureDetector(
          key: Key(key),
          onTap: onTap,
          child: Container(
            height: 38,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
            child: Text(label, style: css(13, FontWeight.w700, fg, 20)),
          ),
        ),
      );

  Widget _row(Json p) {
    final id = intOf(p['id']);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: _line), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(str(p['name']), textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(14.4, FontWeight.w800, wText, 22)),
        Text('بالمخزن: ${stockLabel(p)} • ${p['counted'] == true ? 'مجرودة' : 'غير مجرودة'}', style: css(12.5, FontWeight.w400, p['counted'] == true ? _teal : _mute, 20)),
        const SizedBox(height: 8),
        Row(children: [
          _button('cn-pa-$id', 'للجرد', _teal, Colors.white, () => _add(p)),
          _button('cn-pm-$id', 'ضم', const Color(0xFFE0F2FE), const Color(0xFF0369A1), () => _merge(p)),
          _button('cn-pe-$id', 'تعديل', const Color(0xFFEEF2F7), wText, () => _edit(p)),
          _button('cn-pd-$id', 'حذف', const Color(0xFFFEE2E2), const Color(0xFFB91C1C), () => _delete(p)),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final base = _lists == null ? const <Json>[] : _items();
    final counted = base.where((p) => p['counted'] == true).length;
    final arr = _f == 'all' ? base : base.where((p) => (p['counted'] == true) == (_f == 'cnt')).toList();
    final first = arr.take(_shown).toList();
    return Scaffold(
      backgroundColor: _page,
      body: Column(children: [
        WebHeader(title: 'مواد لم تدخل قوائم الجرد', icon: const SizedBox.shrink(), actions: headerTools(context), close: HeaderClose.back),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Column(children: [
            TextField(
              key: const Key('cn-pq'),
              style: css(16, FontWeight.w400, wText, 24),
              decoration: InputDecoration(hintText: 'ابحث عن مادة', isDense: true, filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              onChanged: (v) => setState(() => _q = v),
            ),
            const SizedBox(height: 8),
            TabStrip(tabs: [('all', 'cn-pf-all', 'الكل ${fmtNum(base.length)}'), ('cnt', 'cn-pf-cnt', 'مجرودة ${fmtNum(counted)}'), ('unc', 'cn-pf-unc', 'غير مجرودة ${fmtNum(base.length - counted)}')], on: _f, onTap: (v) => setState(() => _f = v)),
          ]),
        ),
        Expanded(
          child: _lists == null
              ? Center(child: Text('جارٍ تحميل القوائم...', style: css(14.4, FontWeight.w400, _mute, 22)))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: first.length + 1,
                  itemBuilder: (c, i) {
                    if (i < first.length) return _row(first[i]);
                    final more = arr.isEmpty ? 'لا توجد مواد.' : (arr.length > _shown ? 'يظهر أول $_shown من ${fmtNum(arr.length)} — استعمل البحث.' : '');
                    return Padding(padding: const EdgeInsets.all(10), child: Text(more, textAlign: TextAlign.center, style: css(13.6, FontWeight.w400, _mute, 22)));
                  },
                ),
        ),
      ]),
    );
  }
}

class _AddDialog extends StatefulWidget {
  const _AddDialog(this.p, this.lists);
  final Json p;
  final List<Json> lists;
  @override
  State<_AddDialog> createState() => _AddState();
}

class _AddState extends State<_AddDialog> {
  late String _list = str(widget.lists.first['id']);
  String _group = '';
  late final _q = TextEditingController(text: '${intOf(widget.p['qty'])}');
  late final _l = TextEditingController(text: '${intOf(widget.p['loose'])}');

  @override
  void dispose() {
    _q.dispose();
    _l.dispose();
    super.dispose();
  }

  Widget _pick(String key, List<(String, String)> options, String now, ValueChanged<String> to) => Builder(
        builder: (at) => GestureDetector(
          key: Key(key),
          onTap: () async {
            dropFrom(at);
            final v = await dropList<String>(at, options, now, '$key-o');
            if (v != null && mounted) setState(() => to(v.$1));
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(border: Border.all(color: wControl), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(child: Text(options.firstWhere((o) => o.$1 == now).$2, style: css(14.4, FontWeight.w400, wText, 22))),
              const WebIc('lu_chevron_down', size: 16, color: wText),
            ]),
          ),
        ),
      );

  Widget _num(String key, String label, TextEditingController c) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          key: Key(key),
          controller: c,
          keyboardType: TextInputType.number,
          style: css(16, FontWeight.w400, wText, 24),
          decoration: InputDecoration(labelText: label, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l = widget.lists.firstWhere((x) => x['id'] == _list);
    final retail = hasRetail(widget.p);
    return Dialog(
      backgroundColor: Colors.white,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('إضافة إلى قائمة جرد', style: css(18, FontWeight.w800, wNavy, 27)),
          Text(str(widget.p['name']), textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(14, FontWeight.w700, _mute, 22)),
          const SizedBox(height: 10),
          _pick('cn-al', [for (final x in widget.lists) (str(x['id']), str(x['name']))], _list, (v) {
            _list = v;
            _group = '';
          }),
          _pick('cn-ag', [('', 'بدون مجموعة'), for (final g in countGroups(l)) (str(g['id']), str(g['name']))], _group, (v) => _group = v),
          _num('cn-aq', 'عدد العبوات', _q),
          if (retail) _num('cn-ap', 'عدد الأجزاء (${subTypeOf(widget.p)})', _l),
          webDialogButton('إضافة', wNavy, Colors.white, () {
            if (int.tryParse(_q.text.trim()) == null) return webToast(context, 'أدخل عدد العبوات', kind: SheetKind.warning);
            final q = countInt(_q.text), part = countInt(_l.text);
            Navigator.pop(context, (list: _list, group: _group, counts: {'pack': q < 0 ? 0 : q, 'part': part < 0 ? 0 : part}));
          }, key: const Key('cn-a-go')),
          const SizedBox(height: 8),
          webDialogButton('إلغاء', const Color(0xFFEEF2F7), wText, () => Navigator.pop(context)),
        ]),
      ),
    );
  }
}
