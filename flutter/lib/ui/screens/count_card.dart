// «حالة الجرد» at the top of a count list (web count.js cnStatusHtml, cnLeft):
// how many items were counted, and ONE amount whose method is picked from a
// drop-down (Saad 2/1/2027; the web shows the three at once).
import 'package:flutter/material.dart';

import '../../core/count_export.dart';
import '../../core/count_list.dart';
import '../../core/js.dart';
import '../../core/stock.dart';
import '../web/css.dart';
import '../web/drop_list.dart';
import '../web/header.dart';
import '../web/tools.dart';
import '../widgets/common.dart';

const _line = Color(0xFFE2E8F0), _mute = Color(0xFF64748B), _warn = Color(0xFFB45309);

const _amounts = [
  ('cur', 'مبلغ الجرد الحالي'),
  ('parts', 'بعد التحويل إلى أجزاء'),
  ('prio', 'حسب أولوية العبوة أو الجزء'),
];

/// Kept while the app is open, as the web keeps its panel.
bool _open = false;
String _mode = 'cur';

String _dmy(Object? v) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(str(v));
  return m == null ? '' : '${m[3]}/${m[2]}/${m[1]}';
}

class CountStatusCard extends StatefulWidget {
  const CountStatusCard({super.key, required this.list, required this.items, required this.stale, required this.onLine});
  final Json list;
  final Map<int, Json> items;
  final bool stale;

  /// An item with no count was picked: its line.
  final ValueChanged<String> onLine;

  @override
  State<CountStatusCard> createState() => _CardState();
}

class _CardState extends State<CountStatusCard> {
  Widget _figure(String key, String label, int n, [VoidCallback? onTap]) => Expanded(
        child: GestureDetector(
          key: Key(key),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(children: [
            Text(label, style: css(12.5, FontWeight.w400, _mute, 19)),
            Text('${fmtNum(n)}${onTap == null ? '' : ' ‹'}', style: css(20, FontWeight.w800, onTap == null ? wNavy : _warn, 30)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final rows = countRows(widget.list);
    final pids = {for (final r in rows) if (widget.items.containsKey(intOf(r['pid']))) intOf(r['pid'])};
    final done = {for (final r in rows) if (str(r['cnt']).isNotEmpty) intOf(r['pid'])};
    final seen = <int>{};
    final left = [for (final r in rows) if (pids.contains(intOf(r['pid'])) && !done.contains(intOf(r['pid'])) && seen.add(intOf(r['pid']))) r];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: _line), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          key: const Key('cn-st'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Expanded(child: Text('حالة الجرد', style: css(15, FontWeight.w800, wNavy, 23))),
              WebIc(_open ? 'lu_chevron_up' : 'lu_chevron_down', size: 16, color: wText),
            ]),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                _figure('cn-st-done', 'تم جرده', pids.where(done.contains).length),
                _figure(
                  'cn-st-left',
                  'لم يُجرد',
                  left.length,
                  left.isEmpty
                      ? null
                      : () async {
                          final id = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => _LeftScreen(widget.list, left, widget.items)));
                          if (id != null && mounted) widget.onLine(id);
                        },
                ),
              ]),
              const SizedBox(height: 8),
              Builder(
                builder: (at) => GestureDetector(
                  key: const Key('cn-st-mode'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () async {
                    dropFrom(at);
                    final v = await dropList<String>(at, _amounts, _mode, 'cn-st-mode-o');
                    if (v != null && mounted) setState(() => _mode = v.$1);
                  },
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(border: Border.all(color: wControl), borderRadius: BorderRadius.circular(12)),
                    child: Row(children: [
                      Expanded(child: Text(_amounts.firstWhere((a) => a.$1 == _mode).$2, style: css(14.4, FontWeight.w700, wText, 22))),
                      const WebIc('lu_chevron_down', size: 16, color: wText),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text(fmtNum(countValueSum(rows, widget.items, _mode)), key: const Key('cn-st-sum'), style: css(24, FontWeight.w800, wNavy, 36)),
                const SizedBox(width: 6),
                Text('د.ع', style: css(13, FontWeight.w400, _mute, 20)),
              ]),
              if (widget.list['frozen'] == true) Text('الأعداد مثبّتة منذ ${_dmy(widget.list['frozenAt'])} ولا تتبع المخزن.', textAlign: TextAlign.center, style: css(12.5, FontWeight.w400, _mute, 20)),
              if (widget.stale) Text('جارٍ تحديث المخزن من السحابة، وقد تتغير المبالغ بعد اكتماله.', textAlign: TextAlign.center, style: css(12.5, FontWeight.w700, _warn, 20)),
            ]),
          ),
      ]),
    );
  }
}

/// cnLeft: the list's items with no count yet.
class _LeftScreen extends StatelessWidget {
  const _LeftScreen(this.list, this.rows, this.items);
  final Json list;
  final List<Json> rows;
  final Map<int, Json> items;

  @override
  Widget build(BuildContext context) {
    final groups = {for (final g in countGroups(list)) str(g['id']): str(g['name'])};
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Column(children: [
        WebHeader(title: 'مواد لم يُجرد لها عدد', icon: const SizedBox.shrink(), actions: headerTools(context), close: HeaderClose.back),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: rows.length,
            itemBuilder: (c, i) {
              final r = rows[i], p = items[intOf(r['pid'])]!;
              return GestureDetector(
                key: Key('cn-left-${r['id']}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.pop(context, str(r['id'])),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.white, border: Border.all(color: _line), borderRadius: BorderRadius.circular(12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(str(p['name']), textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(14.4, FontWeight.w800, wText, 22)),
                    Text('${groups[str(r['gid'])] ?? 'بدون مجموعة'} • بالمخزن: ${stockLabel(p)}', style: css(12.5, FontWeight.w400, _mute, 20)),
                  ]),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}
