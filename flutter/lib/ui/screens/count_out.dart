// «طباعة» and «Excel» of a count list: the choices, then the sheet or the file.
import 'package:flutter/material.dart';

import '../../core/count_export.dart';
import '../../core/count_list.dart';
import '../../core/js.dart';
import '../app_state.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/drop_list.dart';
import '../web/overlays.dart';
import 'print.dart' show reportFor;

const _mute = Color(0xFF64748B), _teal = Color(0xFF0F766E);

Future<CountOptions?> _ask(BuildContext context, Json list, String title, String go, {required bool print}) {
  var group = 'all', mode = 'cur', zero = false, blank = false, pages = false;
  final groups = <(String, String)>[('all', 'كل المجموعات'), for (final g in countGroups(list)) (str(g['id']), str(g['name'])), if (countRows(list).any((r) => str(r['gid']).isEmpty)) ('', 'بدون مجموعة')];
  return showDialog<CountOptions>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, draw) {
      Widget pick(String key, String label, List<(String, String)> options, String now, ValueChanged<String> to) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(label, style: css(13.6, FontWeight.w700, _mute, 22)),
            const SizedBox(height: 4),
            Builder(
              builder: (at) => GestureDetector(
                key: Key(key),
                onTap: () async {
                  dropFrom(at);
                  final v = await dropList<String>(at, options, now, '$key-o');
                  if (v != null) draw(() => to(v.$1));
                },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(border: Border.all(color: wControl), borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Expanded(child: Text(options.firstWhere((o) => o.$1 == now).$2, style: css(14.4, FontWeight.w400, wText, 22))),
                    const WebIc('lu_chevron_down', size: 16, color: wText),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ]);
      Widget tick(String key, String text, bool on, ValueChanged<bool> to) => CheckboxListTile(
            key: Key(key),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: _teal,
            dense: true,
            title: Text(text, style: css(13.6, FontWeight.w400, wText, 22)),
            value: on,
            onChanged: (v) => draw(() => to(v == true)),
          );
      return Dialog(
        backgroundColor: Colors.white,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: css(18, FontWeight.w800, wNavy, 27)),
            const SizedBox(height: 10),
            if (print) pick('cn-out-group', 'المجموعة', groups, group, (v) => group = v),
            pick('cn-out-mode', 'طريقة احتساب الجرد', countModes, mode, (v) => mode = v),
            tick('cn-out-zero', 'إخفاء المواد ذات العدد صفر', zero, (v) => zero = v),
            tick('cn-out-blank', 'بدون أعداد (لأملأها بخط اليد)', blank, (v) => blank = v),
            if (print) tick('cn-out-pages', 'كل مجموعة في صفحة جديدة', pages, (v) => pages = v),
            const SizedBox(height: 8),
            webDialogButton(go, wNavy, Colors.white, () => Navigator.pop(c, CountOptions(group: group, mode: mode, hideZero: zero, blank: blank, pages: pages)), key: const Key('cn-out-go')),
            const SizedBox(height: 8),
            webDialogButton('إلغاء', const Color(0xFFEEF2F7), wText, () => Navigator.pop(c)),
          ]),
        ),
      );
    }),
  );
}

String _file(Json list) => 'Al-Diwan-Pharmacy_Inventory_${str(list['date'])}';

/// cnPrintDialog.
Future<void> countPrint(BuildContext context, AppState s, Json list, Map<int, Json> items) async {
  final o = await _ask(context, list, 'طباعة قائمة الجرد', 'معاينة وطباعة', print: true);
  if (o == null || !context.mounted) return;
  final m = s.invMeta;
  final doc = countDoc(list, items, o, (p, part) => s.forms.dispName(p, part: part), addr: m.addr, phone: m.phone);
  if (doc.isEmpty) return webToast(context, 'لا توجد مواد للطباعة');
  await reportFor(context, doc, title: str(list['name']), name: _file(list));
}

/// cnExcel.
Future<void> countExcel(BuildContext context, AppState s, Json list, Map<int, Json> items) async {
  if (countRows(list).isEmpty) return webToast(context, 'القائمة فارغة');
  final o = await _ask(context, list, 'تصدير Excel', 'تصدير', print: false);
  if (o == null || !context.mounted) return;
  try {
    final name = _file(list);
    final path = await s.printer.write(name, countXlsx(list, items, o, (p, part) => s.forms.dispName(p, part: part)), ext: 'xlsx');
    final saved = await s.printer.save(path, name, ext: 'xlsx', mime: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    if (saved && context.mounted) await webAlert(context, 'حُفظ الملف', info: true);
  } catch (_) {
    if (context.mounted) webToast(context, 'تعذّر حفظ الملف', kind: SheetKind.danger);
  }
}
