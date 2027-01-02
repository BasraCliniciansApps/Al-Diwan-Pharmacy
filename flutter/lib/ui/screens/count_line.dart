// What a count line's buttons do with the product itself (web count.js
// cnBarcode, cnMergeOpen's button, linkpick.js lkCountLink). Every change goes
// through the item's own protected save (ui/stock_changes.dart).
import 'package:flutter/material.dart';

import '../../core/barcode.dart';
import '../../core/js.dart';
import '../app_state.dart';
import '../selling.dart';
import '../stock_changes.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/overlays.dart';
import '../widgets/common.dart';
import 'scanner.dart' show scanCode;

const _mute = Color(0xFF64748B), _line = Color(0xFFE2E8F0);

bool _mayChange(BuildContext context, AppState s) {
  if (s.canEditStock) return true;
  webToast(context, 'هذا يحتاج صلاحية تعديل المواد', kind: SheetKind.warning);
  return false;
}

/// One field of the item, saved the way the item form saves it.
Future<bool> _save(BuildContext context, AppState s, int pid, Map<String, dynamic> edit) async {
  try {
    await s.saveStock(pid: pid, type: 'form', body: {'edit': edit});
    return true;
  } on Refused catch (e) {
    if (context.mounted) webToast(context, e.message, kind: SheetKind.warning, ms: 3500);
    return false;
  }
}

Widget _frame(String title, List<Widget> children) => Dialog(
      backgroundColor: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: css(18, FontWeight.w800, wNavy, 27)),
          const SizedBox(height: 10),
          ...children,
        ]),
      ),
    );

Widget _item(String text, {Widget? end}) => Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        Expanded(child: Text(text, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(14, FontWeight.w700, wText, 21))),
        if (end != null) end,
      ]),
    );

Future<void> _scanAndAdd(BuildContext context, AppState s, Json p) async {
  final raw = await scanCode(context);
  if (raw == null || !context.mounted) return;
  final gs1 = parseGS1(raw), code = gs1 != null ? str(gs1['gtin']) : cleanBarcode(raw);
  if (code.isEmpty) return;
  final have = barcodesOf(p);
  if (have.contains(code)) return webToast(context, 'الباركود مسجّل لهذه المادة');
  if (await _save(context, s, intOf(p['id']), {'barcodes': [...have, code]}) && context.mounted) webToast(context, 'رُبط الباركود');
}

/// cnBarcode: none yet, scan one; otherwise the codes, with add and delete.
Future<void> countBarcodes(BuildContext context, AppState s, Json p) async {
  if (!_mayChange(context, s)) return;
  final codes = barcodesOf(p);
  if (codes.isEmpty) return _scanAndAdd(context, s, p);
  final got = await showDialog<String>(
    context: context,
    builder: (c) => _frame('باركودات المادة', [
      _item(str(p['name'])),
      for (final b in codes) _item(b),
      const SizedBox(height: 6),
      webDialogButton('إضافة باركود', wNavy, Colors.white, () => Navigator.pop(c, 'add'), key: const Key('cn-bc-add')),
      const SizedBox(height: 8),
      webDialogButton('حذف الباركودات', const Color(0xFFFEE2E2), const Color(0xFFB91C1C), () => Navigator.pop(c, 'del'), key: const Key('cn-bc-del')),
      const SizedBox(height: 8),
      webDialogButton('إغلاق', const Color(0xFFEEF2F7), wText, () => Navigator.pop(c)),
    ]),
  );
  if (!context.mounted) return;
  if (got == 'add') return _scanAndAdd(context, s, p);
  if (got != 'del') return;
  final ok = await appConfirm(context, title: 'حذف باركودات المادة؟', text: str(p['name']), confirm: 'حذف');
  if (ok && context.mounted) await _save(context, s, intOf(p['id']), {'barcodes': <String>[]});
}

/// The items offered with [p] (lkRaw).
List<Json> _links(Json p) {
  final raw = p['links'] is List ? p['links'] as List : [if (p['link'] is Map) p['link']];
  return [for (final x in raw) if (x is Map && intOf(x['pid']) > 0) x.cast<String, dynamic>()];
}

/// lkCountLink.
Future<void> countLinks(BuildContext context, AppState s, Json p) async {
  if (!_mayChange(context, s)) return;
  final pid = intOf(p['id']);
  var links = _links(p);
  while (context.mounted) {
    final got = await showDialog<Object>(
      context: context,
      builder: (c) => _frame('المواد المرافقة', [
        if (links.isEmpty) Text('لا توجد مواد مرافقة.', style: css(13.6, FontWeight.w400, _mute, 22)),
        for (final x in links)
          _item(
            '${str(s.product('${intOf(x['pid'])}')?['name'] ?? '#${intOf(x['pid'])}')} ×${intOf(x['qty'])}',
            end: IconButton(key: Key('cn-unlink-${intOf(x['pid'])}'), icon: const WebIc('lu_x', size: 18, color: Color(0xFFB91C1C)), onPressed: () => Navigator.pop(c, intOf(x['pid']))),
          ),
        const SizedBox(height: 6),
        webDialogButton('إضافة مادة', wNavy, Colors.white, () => Navigator.pop(c, 'add'), key: const Key('cn-link-add')),
        const SizedBox(height: 8),
        webDialogButton('إغلاق', const Color(0xFFEEF2F7), wText, () => Navigator.pop(c), key: const Key('cn-link-close')),
      ]),
    );
    if (got == null || !context.mounted) return;
    List<Json> next;
    if (got is int) {
      final ok = await appConfirm(context, title: 'إزالة المادة المرافقة؟', text: str(s.product('$got')?['name']), confirm: 'إزالة');
      if (!ok) continue;
      next = [for (final x in links) if (intOf(x['pid']) != got) x];
    } else {
      final other = await showDialog<int>(context: context, builder: (c) => _Pick(s, {pid, for (final x in links) intOf(x['pid'])}));
      if (other == null || !context.mounted) continue;
      final n = await webInput(context, title: 'عدد المرافق لكل قطعة مباعة', label: 'أمبولة / فيال', value: '1', confirm: 'حفظ', keyPrefix: 'cn-link-n');
      if (n == null || !context.mounted) continue;
      next = [...links, {'pid': other, 'qty': (int.tryParse(n) ?? 1).clamp(1, 999)}];
    }
    if (!context.mounted) return;
    if (await _save(context, s, pid, {'links': next})) links = next;
  }
}

/// A product found by name.
class _Pick extends StatefulWidget {
  const _Pick(this.s, this.not);
  final AppState s;
  final Set<int> not;
  @override
  State<_Pick> createState() => _PickState();
}

class _PickState extends State<_Pick> {
  var _found = const <Json>[];

  @override
  Widget build(BuildContext context) => _frame('اختر المادة', [
        TextField(
          key: const Key('cn-pick-q'),
          autofocus: true,
          style: css(16, FontWeight.w400, wText, 24),
          decoration: const InputDecoration(hintText: 'ابحث عن مادة'),
          onChanged: (v) => setState(() => _found = v.trim().isEmpty ? const [] : widget.s.search(v).where((p) => !widget.not.contains(intOf(p['id']))).take(6).toList()),
        ),
        const SizedBox(height: 8),
        for (final p in _found)
          GestureDetector(
            key: Key('cn-pick-${p['id']}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.pop(context, intOf(p['id'])),
            child: _item(str(p['name'])),
          ),
        webDialogButton('إلغاء', const Color(0xFFEEF2F7), wText, () => Navigator.pop(context)),
      ]);
}
