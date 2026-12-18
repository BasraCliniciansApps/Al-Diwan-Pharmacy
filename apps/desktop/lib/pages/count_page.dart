import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../print/a4_view.dart';
import '../print/paper.dart';
import '../providers.dart';
import '../ui_bits.dart';
import 'count_actions.dart';
import 'csv_out.dart';
import 'purch_data.dart';
import 'purch_log.dart' show dmy;
import 'registry_actions.dart';
import 'registry_forms.dart';

num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;

/// الجرد: قوائم جرد بمجموعات، إدخال بالباركود أو الاسم، والمواد التي لم تدخل القوائم (count.js عبر `_m10.js`).
class CountPage extends ConsumerStatefulWidget {
  const CountPage({super.key, this.open});

  /// فتح أول قائمة عند الدخول (/count?open=1).
  final int? open;
  @override
  ConsumerState<CountPage> createState() => _CountPageState();
}

class _CountPageState extends ConsumerState<CountPage> {
  List<Map<String, dynamic>>? _lists;
  String? _lid;
  int _tab = 0, _limit = 200;
  String _gid = 'all', _q = '', _pq = '', _pf = 'all', _err = '';
  bool _busy = false, _started = false;
  final _search = TextEditingController();
  final _focus = FocusNode();

  Future<void> _load() async {
    final act = CountActions(ref, context);
    try {
      final l = await act.fetchLists();
      _lists = l;
    } catch (_) {
      _lists = await act.localLists();
      _err = 'تعذّرت المزامنة، تُعرض النسخة المحلية.';
    }
    if (widget.open != null && _lists!.isNotEmpty) _lid = '${_lists!.first['id']}';
    if (mounted) setState(() {});
  }

  /// العمليات تُنفَّذ بالتتابع حتى لا تسبق كتابةٌ أختها.
  Future<void> _queue = Future.value();
  Future<void> _op(Map<String, dynamic> a) {
    return _queue = _queue.then((_) async {
      if (!mounted) return;
      setState(() => _busy = true);
      final r = await CountActions(ref, context).op(a, lid: a['kind'] == 'new' ? null : _lid);
      if (r != null) {
        _lists = r.lists;
        _lid = r.lid;
      }
      _busy = false;
      if (mounted) setState(() {});
    });
  }

  Future<void> _newList() async {
    final name = await askTextDialog(context, 'قائمة جرد جديدة', label: 'اسم القائمة');
    if (name != null && name.isNotEmpty) await _op({'kind': 'new', 'name': name});
  }

  void _submitSearch(RegistryActions reg) {
    final v = _search.text.trim();
    if (v.isEmpty) return;
    var id = reg.byBarcode(v)?['id'];
    if (id == null) {
      final rows = reg.list({'q': v, 'limit': 1})?['rows'] as List? ?? const [];
      if (rows.isNotEmpty && !RegExp(r'^\d{6,}$').hasMatch(v)) id = (rows.first as Map)['id'];
    }
    if (id == null) {
      setState(() => _err = 'لا توجد مادة مطابقة: $v');
    } else {
      _err = '';
      _search.clear();
      _q = '';
      _op({'kind': 'add', 'pid': id, 'gid': _gid == 'all' || _gid == '_' ? '' : _gid});
    }
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).value;
    final cat = ref.watch(catalogProvider).value;
    final pd = ref.watch(purchProvider).value;
    if (user != null && !user.can('invList')) return const Center(child: Text('لا تملك صلاحية الجرد.'));
    if (user == null || cat == null || pd == null) return const Center(child: CircularProgressIndicator());
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    if (_lists == null) return const Center(child: CircularProgressIndicator());
    final act = CountActions(ref, context);
    if (_lid != null) return _listView(act);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DiwanTabs(labels: const ['قوائم الجرد', 'مواد لم تدخل القوائم'], index: _tab, onChanged: (i) => setState(() => _tab = i)),
      if (_err.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text(_err, style: TextStyle(color: context.cTextSub, fontSize: 12))),
      Expanded(child: _tab == 0 ? _listsTab(act) : _pendingTab(act)),
    ]);
  }

  Widget _listsTab(CountActions act) {
    final sums = act.summaries(_lists!);
    return ListView(padding: const EdgeInsets.all(12), children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy, minimumSize: const Size(0, 44)), onPressed: _busy ? null : _newList, icon: const Icon(LucideIcons.plus, size: 18), label: const Text('قائمة جرد جديدة', style: TextStyle(fontWeight: FontWeight.w800))),
      ),
      if (sums.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('لا توجد قوائم جرد بعد.'))),
      for (final s in sums)
        Card(
          child: ListTile(
            title: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('${dmy('${s['date']}')} • ${fmtNum(_n(s['total']))} مادة • جُرد ${fmtNum(_n(s['counted']))} • ${fmtNum(_n(s['groups']))} مجموعة'),
            trailing: Text('${fmtNum(_n(s['cur']))} د.ع', style: const TextStyle(fontWeight: FontWeight.w800)),
            onTap: () => setState(() {
              _lid = '${s['id']}';
              _gid = 'all';
              _limit = 200;
            }),
          ),
        ),
    ]);
  }

  Widget _pendingTab(CountActions act) {
    final r = act.pending(_lists!, _pq, _pf);
    if (r == null) return const SizedBox.shrink();
    final all = _n(r['all']).toInt(), counted = _n(r['counted']).toInt();
    final rows = [for (final x in r['rows'] as List) x as Map];
    return ListView(padding: const EdgeInsets.all(12), children: [
      TextField(decoration: const InputDecoration(hintText: 'ابحث عن مادة', isDense: true), onChanged: (v) => setState(() => _pq = v)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        for (final (k, label, n) in [('all', 'الكل', all), ('cnt', 'مجرودة', counted), ('unc', 'غير مجرودة', all - counted)]) ChoiceChip(label: Text('$label (${fmtNum(n)})'), selected: _pf == k, onSelected: (_) => setState(() => _pf = k)),
      ]),
      for (final p in rows)
        ListTile(
          dense: true,
          title: Text('${p['name']}', textDirection: TextDirection.ltr),
          subtitle: Text('بالمخزن: ${p['stock']} • ${p['counted'] == true ? 'مجرودة' : 'غير مجرودة'}'),
          trailing: TextButton.icon(
            icon: const Icon(LucideIcons.plus, size: 16),
            label: const Text('للجرد'),
            onPressed: _lists!.isEmpty || _busy
                ? null
                : () async {
                    final lid = await showDialog<String>(context: context, builder: (ctx) => SimpleDialog(title: const Text('إلى أي قائمة؟'), children: [for (final s in act.summaries(_lists!)) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, '${s['id']}'), child: Text('${s['name']}'))]));
                    if (lid == null) return;
                    _lid = lid;
                    _gid = 'all';
                    await _op({'kind': 'add', 'pid': p['id']});
                  },
          ),
        ),
      if (_n(r['total']) > rows.length) Padding(padding: const EdgeInsets.all(8), child: Text('يظهر أول ${fmtNum(rows.length)} من ${fmtNum(_n(r['total']))}، استعمل البحث.')),
    ]);
  }

  Widget _listView(CountActions act) {
    final v = act.view(_lists!, _lid!);
    if (v == null) return const SizedBox.shrink();
    final reg = RegistryActions(ref, context);
    final groups = [for (final g in v['groups'] as List) g as Map];
    if (_gid != 'all' && _gid != '_' && !groups.any((g) => g['id'] == _gid)) _gid = 'all';
    final rows = [for (final r in v['rows'] as List) if (_gid == 'all' || (_gid == '_' ? '${(r as Map)['gid']}'.isEmpty : (r as Map)['gid'] == _gid)) r as Map<String, dynamic>];
    final status = v['status'] as Map;
    final found = _q.trim().isEmpty ? const [] : (reg.list({'q': _q, 'limit': 6})?['rows'] as List? ?? const []);
    final sum = rows.fold<num>(0, (a, r) => a + _n(r['total']));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 12, 4),
        child: Row(children: [
          IconButton(tooltip: 'رجوع', icon: const Icon(LucideIcons.arrowRight), onPressed: () => setState(() => _lid = null)),
          Expanded(child: Text('${v['name']} • ${dmy('${v['date']}')}${v['apply'] == true ? '' : ' • لا يغيّر المخزن'}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          OutlinedButton.icon(onPressed: () => _export(act, false), icon: const Icon(LucideIcons.printer, size: 16), label: const Text('طباعة')),
          const SizedBox(width: 8),
          OutlinedButton.icon(onPressed: () => _export(act, true), icon: const Icon(LucideIcons.sheet, size: 16), label: const Text('Excel (CSV)')),
          IconButton(tooltip: 'إعدادات القائمة', icon: const Icon(LucideIcons.settings, size: 18), onPressed: () => _settings(v)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          Expanded(
            child: TextField(controller: _search, focusNode: _focus, autofocus: true, decoration: const InputDecoration(hintText: 'امسح الباركود أو اكتب اسم المادة ثم Enter', prefixIcon: Icon(LucideIcons.scanBarcode, size: 18), isDense: true), onChanged: (x) => setState(() => _q = x), onSubmitted: (_) => _submitSearch(reg)),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<String>(
              key: ValueKey('g$_gid${groups.length}'),
              initialValue: _gid,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'المجموعة', isDense: true),
              items: [const DropdownMenuItem(value: 'all', child: Text('كل المجموعات')), for (final g in groups) DropdownMenuItem(value: '${g['id']}', child: Text('${g['name']}')), const DropdownMenuItem(value: '_', child: Text('بدون مجموعة'))],
              onChanged: (x) => setState(() => _gid = x ?? 'all'),
            ),
          ),
          IconButton(tooltip: 'مجموعة جديدة', icon: const Icon(LucideIcons.folderPlus, size: 18), onPressed: () async {
            final n = await askTextDialog(context, 'مجموعة جديدة');
            if (n != null && n.isNotEmpty) await _op({'kind': 'groupAdd', 'name': n});
          }),
          if (_gid != 'all' && _gid != '_') ...[
            IconButton(tooltip: 'تعديل اسم المجموعة', icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () async {
              final old = '${groups.firstWhere((g) => g['id'] == _gid)['name']}';
              final n = await askTextDialog(context, 'تعديل اسم المجموعة', initial: old);
              if (n != null && n.isNotEmpty && n != old) await _op({'kind': 'groupRename', 'gid': _gid, 'name': n});
            }),
            IconButton(tooltip: 'حذف المجموعة', icon: const Icon(LucideIcons.folderMinus, size: 16), onPressed: () => _op({'kind': 'groupDel', 'gid': _gid})),
          ],
        ]),
      ),
      if (found.isNotEmpty)
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          constraints: const BoxConstraints(maxHeight: 220),
          child: Card(
            child: ListView(shrinkWrap: true, children: [
              for (final p in found)
                ListTile(dense: true, title: Text('${(p as Map)['name']}', textDirection: TextDirection.ltr), trailing: Text('${p['stock']}'), onTap: () {
                  _search.clear();
                  _q = '';
                  _op({'kind': 'add', 'pid': p['id'], 'gid': _gid == 'all' || _gid == '_' ? '' : _gid});
                }),
            ]),
          ),
        ),
      if (_err.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text(_err, style: const TextStyle(color: Colors.orange))),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
        child: Text('المواد ${fmtNum(_n(status['total']))} • جُرد ${fmtNum(_n(status['counted']))} • الباقي ${fmtNum(_n(status['left']))} • مبلغ المعروض ${fmtNum(sum)} د.ع${_busy ? ' • جارٍ الحفظ…' : ''}', style: TextStyle(color: context.cTextSub, fontSize: 12)),
      ),
      Expanded(
        child: rows.isEmpty
            ? const Center(child: Text('امسح باركود أو ابحث عن مادة لإضافتها.'))
            : ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: rows.length > _limit ? _limit + 1 : rows.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) => i >= _limit
                    ? TextButton(onPressed: () => setState(() => _limit += 200), child: const Text('عرض المزيد'))
                    : _CountRow(key: ValueKey(rows[i]['id']), row: rows[i], onCount: (x) => _op({'kind': 'cnt', 'row': rows[i]['id'], 'value': x}), onPrice: (x) => _op({'kind': 'price', 'row': rows[i]['id'], 'value': x}), onDelete: () => _op({'kind': 'delRow', 'row': rows[i]['id']}), onMove: groups.isEmpty ? null : () => _move(rows[i], groups)),
              ),
      ),
    ]);
  }

  Future<void> _move(Map<String, dynamic> row, List<Map> groups) async {
    final g = await showDialog<String>(context: context, builder: (ctx) => SimpleDialog(title: const Text('نقل المادة إلى مجموعة'), children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, ''), child: const Text('بدون مجموعة')),
          for (final x in groups) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, '${x['id']}'), child: Text('${x['name']}')),
        ]));
    if (g != null) await _op({'kind': 'move', 'pid': row['pid'], 'gid': g});
  }

  Future<void> _settings(Map<String, dynamic> v) async {
    final name = TextEditingController(text: '${v['name']}'), date = TextEditingController(text: '${v['date']}');
    var apply = v['apply'] == true;
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('إعدادات القائمة'),
          content: SizedBox(
            width: 400,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: const InputDecoration(labelText: 'اسم القائمة')),
              const SizedBox(height: 10),
              TextField(controller: date, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'التاريخ (سنة-شهر-يوم)')),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('اعتماد الأعداد والأسعار على المخزن'), value: apply, onChanged: (x) => set(() => apply = x)),
            ]),
          ),
          actions: [
            if (_n(v['trash']) > 0) TextButton(onPressed: () => Navigator.pop(ctx, 'restore'), child: Text('استرجاع المحذوف (${fmtNum(_n(v['trash']))})')),
            TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: const Text('حذف القائمة')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(100, 44)), onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (r == 'save') {
      await _op({'kind': 'settings', 'name': name.text.trim(), 'date': date.text.trim(), 'apply': apply});
    } else if (r == 'restore') {
      await _op({'kind': 'restore'});
    } else if (r == 'delete' && mounted && await showDiwanConfirm(context, title: 'حذف قائمة الجرد «${v['name']}»؟', message: 'لا يتأثر المخزن، لكن القائمة تُحذف نهائياً.', confirmLabel: 'حذف', danger: true)) {
      await _op({'kind': 'delete'});
    }
  }

  Future<void> _export(CountActions act, bool csv) async {
    var mode = 'cur';
    var hz = false, blank = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(csv ? 'تصدير Excel' : 'طباعة قائمة الجرد'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                initialValue: mode,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'طريقة احتساب الجرد'),
                items: const [DropdownMenuItem(value: 'cur', child: Text('كما هو')), DropdownMenuItem(value: 'parts', child: Text('كل شيء بالأجزاء')), DropdownMenuItem(value: 'prio', child: Text('حسب أولوية العلبة أو الجزء'))],
                onChanged: (x) => mode = x ?? 'cur',
              ),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('إخفاء المواد ذات العدد صفر'), value: hz, onChanged: (x) => set(() => hz = x)),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('بدون أعداد (للكتابة باليد)'), value: blank, onChanged: (x) => set(() => blank = x)),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')), FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(100, 44)), onPressed: () => Navigator.pop(ctx, true), child: Text(csv ? 'تصدير' : 'طباعة'))],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final s = act.sections(_lists!, _lid!, {'g': _gid, 'mode': mode, 'hz': hz, 'blank': blank});
    final secs = [for (final x in (s?['sections'] as List? ?? const [])) x as Map];
    if (s == null || secs.isEmpty) return act.alert('تنبيه', 'لا توجد مواد.');
    const head = ['ت', 'اسم المادة', 'الوحدة', 'العدد', 'السعر', 'المجموع'];
    try {
      await DiwanBusy.instance.run(() async {
        if (csv) {
          await saveCsv('inventory-${s['date']}', [
            [...head, 'المجموعة'],
            for (final g in secs)
              for (final r in g['rows'] as List) [...r as List, g['name']],
          ]);
        } else {
          await printA4Pages('${s['name']}', await _pages('${s['name']} • ${dmy('${s['date']}')}', head, secs, s['total']));
        }
      });
      if (!csv && mounted) await act.alert('الطباعة', 'أُرسلت القائمة إلى الطابعة.');
    } catch (e) {
      if (mounted) await act.alert('تعذّر الإخراج', '$e');
    }
  }

  /// صفحات A4 لقائمة الجرد: الأعمدة من اليمين (ت، المادة، الوحدة، العدد، السعر، المجموع).
  Future<List<A4Page>> _pages(String title, List<String> head, List<Map> secs, Object? total) async {
    const widths = [12.0, 80.0, 22.0, 20.0, 26.0, 30.0]; // = 190 ملم
    const rowH = 6.2, perPage = 41;
    final lines = <({String kind, List<Object?> cells})>[];
    for (final g in secs) {
      lines.add((kind: 'group', cells: [g['name']]));
      lines.add((kind: 'head', cells: head));
      for (final r in g['rows'] as List) {
        lines.add((kind: 'row', cells: r as List));
      }
      if (g['sum'] != '') lines.add((kind: 'sum', cells: ['مجموع ${g['name']}', g['sum']]));
    }
    if (total != '' && secs.length > 1) lines.add((kind: 'sum', cells: ['المجموع الكلي', total]));
    final pages = <A4Page>[];
    for (var at = 0; at < lines.length; at += perPage) {
      final part = lines.skip(at).take(perPage).toList();
      final no = pages.length + 1, of = (lines.length / perPage).ceil();
      pages.add(await paintA4(200, (c) {
        final line = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.2
          ..color = const Color(0xFF777777);
        paintText(c, title, const Rect.fromLTWH(10, 10, 190, 8), pt: 14, bold: true);
        paintText(c, '$no / $of', const Rect.fromLTWH(10, 283, 190, 6), pt: 8, dir: TextDirection.ltr);
        var y = 22.0;
        for (final l in part) {
          if (l.kind == 'group') {
            paintText(c, '${l.cells[0]}', Rect.fromLTWH(10, y + 1, 190, rowH), pt: 11, bold: true, align: TextAlign.right, dir: TextDirection.rtl);
          } else if (l.kind == 'sum') {
            c.drawRect(Rect.fromLTWH(10, y, 190, rowH), line);
            paintText(c, '${l.cells[0]}', Rect.fromLTWH(60, y + 1, 138, rowH), pt: 9, bold: true, align: TextAlign.right, dir: TextDirection.rtl);
            paintText(c, fmtNum(_n(l.cells[1])), Rect.fromLTWH(10, y + 1, 45, rowH), pt: 9, bold: true, dir: TextDirection.ltr);
          } else {
            var right = 200.0;
            for (var i = 0; i < 6; i++) {
              final box = Rect.fromLTWH(right - widths[i], y, widths[i], rowH);
              c.drawRect(box, line);
              final v = l.cells[i];
              paintText(c, v is num && i >= 4 ? fmtNum(v) : '$v', box.deflate(0.8).translate(0, 0.3), pt: i == 1 ? 8 : 9, bold: l.kind == 'head', align: i == 1 && l.kind == 'row' ? TextAlign.left : TextAlign.center);
              right -= widths[i];
            }
          }
          y += rowH;
        }
      }));
    }
    return pages;
  }
}

/// سطر جرد: العدد والسعر يُعتمدان عند Enter أو مغادرة الحقل.
class _CountRow extends StatefulWidget {
  const _CountRow({super.key, required this.row, required this.onCount, required this.onPrice, required this.onDelete, this.onMove});
  final Map<String, dynamic> row;
  final void Function(String) onCount, onPrice;
  final VoidCallback onDelete;
  final VoidCallback? onMove;
  @override
  State<_CountRow> createState() => _CountRowState();
}

class _CountRowState extends State<_CountRow> {
  late final _cnt = TextEditingController(text: '${widget.row['cnt']}');
  late final _price = TextEditingController(text: '${widget.row['price']}');
  late final FocusNode _fc = FocusNode()..addListener(() => _fc.hasFocus ? null : _commit(_cnt, 'cnt', widget.onCount));
  late final FocusNode _fp = FocusNode()..addListener(() => _fp.hasFocus ? null : _commit(_price, 'price', widget.onPrice));
  final Map<String, String> _sent = {};

  void _commit(TextEditingController c, String k, void Function(String) on) {
    final v = c.text.trim();
    if (v == '${widget.row[k]}' || _sent[k] == v || (v.isNotEmpty && num.tryParse(v) == null)) return;
    _sent[k] = v;
    on(v);
  }

  @override
  void didUpdateWidget(_CountRow old) {
    super.didUpdateWidget(old);
    for (final (c, f, k) in [(_cnt, _fc, 'cnt'), (_price, _fp, 'price')]) {
      if (!f.hasFocus && old.row[k] != widget.row[k]) {
        c.text = '${widget.row[k]}';
        _sent.remove(k);
      }
    }
  }

  @override
  void dispose() {
    _cnt.dispose();
    _price.dispose();
    _fc.dispose();
    _fp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    return SizedBox(
      height: 58,
      child: Row(children: [
        SizedBox(width: 44, child: Text('${r['n']}', textAlign: TextAlign.center, style: TextStyle(color: context.cTextSub, fontSize: 12))),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r['name']}', textDirection: TextDirection.ltr, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(r['missing'] == true ? 'المادة غير موجودة في السجل، السطر محفوظ' : '${r['unitLabel']} • بالنظام: ${r['sys']}${r['applied'] == true ? ' • اعتُمد' : ''}', style: TextStyle(color: context.cTextSub, fontSize: 11)),
          ]),
        ),
        SizedBox(width: 100, child: TextField(controller: _cnt, focusNode: _fc, textAlign: TextAlign.center, decoration: const InputDecoration(labelText: 'العدد', isDense: true), onSubmitted: (_) => _commit(_cnt, 'cnt', widget.onCount))),
        const SizedBox(width: 8),
        SizedBox(width: 110, child: TextField(controller: _price, focusNode: _fp, textAlign: TextAlign.center, decoration: const InputDecoration(labelText: 'السعر', isDense: true), onSubmitted: (_) => _commit(_price, 'price', widget.onPrice))),
        SizedBox(width: 110, child: Text(r['total'] == null ? '—' : fmtNum(_n(r['total'])), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800))),
        if (widget.onMove != null) IconButton(tooltip: 'نقل إلى مجموعة', icon: const Icon(LucideIcons.folderInput, size: 16), onPressed: widget.onMove),
        IconButton(tooltip: 'حذف من القائمة', icon: const Icon(LucideIcons.x, size: 16), onPressed: widget.onDelete),
      ]),
    );
  }
}
