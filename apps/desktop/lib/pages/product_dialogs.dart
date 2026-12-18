import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import 'count_actions.dart';
import 'registry_actions.dart';
import 'registry_forms.dart';

/// نوافذ المادة المشتركة بين سجل الأدوية والجرد.

/// تعديل مادة (أو إضافة جديدة عند id=0) مع قسم «الجرد» في البطاقة. يرجع رقم المادة المحفوظة أو null.
Future<int?> editProduct(BuildContext context, WidgetRef ref, int id, {String barcode = ''}) async {
  final act = RegistryActions(ref, context);
  final user = ref.read(sessionProvider).value;
  final data = act.form(id);
  if (data == null || user == null) return null;
  Map<String, dynamic>? count;
  if (user.can('invList')) {
    final ca = CountActions(ref, context);
    List<Map<String, dynamic>> lists;
    try {
      lists = await ca.fetchLists();
    } catch (_) {
      lists = await ca.localLists();
    }
    count = ca.form(lists, id);
  }
  if (!context.mounted) return null;
  final draft = await showDialog<Map<String, dynamic>>(context: context, barrierDismissible: false, builder: (_) => ProductFormDialog(act: act, data: data, owner: user.isOwner, barcode: barcode, count: count));
  if (draft == null) return null;
  final cn = draft.remove('_cn') as Map<String, dynamic>?;
  if (!await act.save(draft) || !context.mounted) return null;
  final ca = CountActions(ref, context);
  final pid = id != 0 ? id : ca.newestByName('${draft['name']}');
  if (pid == null) return null;
  if (cn != null) await ca.op({'kind': 'form', 'fm': {...cn, 'pid': pid}}, lid: '${cn['list']}');
  return pid;
}

Future<void> barcodeDialog(BuildContext context, RegistryActions act, Map<String, dynamic> row) async {
  final codes = [for (final b in row['bc'] as List) '$b'];
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('باركودات المادة'),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${row['name']}', textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (codes.isEmpty) const Text('لا يوجد باركود مربوط.'),
          for (final b in codes) Text(b, textDirection: TextDirection.ltr),
        ]),
      ),
      actions: [
        if (codes.isNotEmpty) TextButton(onPressed: () => Navigator.pop(ctx, 'clear'), child: const Text('حذف الباركودات')),
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(140, 44)), onPressed: () => Navigator.pop(ctx, 'add'), child: const Text('إضافة باركود')),
      ],
    ),
  );
  if (!context.mounted) return;
  if (r == 'add') {
    final code = await askTextDialog(context, 'امسح الباركود', label: 'الباركود');
    if (code != null && code.isNotEmpty) await act.act({'kind': 'addcode', 'id': row['id'], 'code': code});
  } else if (r == 'clear') {
    if (await showDiwanConfirm(context, title: 'حذف باركودات المادة؟', message: '${row['name']}', confirmLabel: 'حذف', danger: true)) await act.act({'kind': 'clearcode', 'id': row['id']});
  }
}

/// ضم مادتين: تُختار الثانية ثم المادة الباقية، وتُوجَّه أسطر قوائم الجرد إليها.
Future<bool> mergeDialog(BuildContext context, WidgetRef ref, RegistryActions act, Map<String, dynamic> row) async {
  var q = '';
  final other = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final res = q.trim().isEmpty ? const [] : [for (final x in (act.list({'q': q, 'limit': 9})?['rows'] as List? ?? const [])) if ((x as Map)['id'] != row['id']) x];
      return AlertDialog(
        title: Text('ضم «${row['name']}» مع مادة أخرى'),
        content: SizedBox(
          width: 460,
          height: 360,
          child: Column(children: [
            TextField(autofocus: true, decoration: const InputDecoration(hintText: 'ابحث عن المادة المطابقة', isDense: true), onChanged: (v) => set(() => q = v)),
            Expanded(child: ListView(children: [for (final p in res) ListTile(dense: true, title: Text('${p['name']}', textDirection: TextDirection.ltr), subtitle: Text('المتوفر: ${p['stock']}'), onTap: () => Navigator.pop(ctx, Map<String, dynamic>.from(p as Map)))])),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء'))],
      );
    }),
  );
  if (other == null || !context.mounted) return false;
  final keep = await showDialog<int>(
    context: context,
    builder: (ctx) => SimpleDialog(title: const Text('أي مادة تبقى؟ تُنقل إليها الكمية والباركودات، وتُحذف الأخرى إلى سلة المحذوفات.'), children: [
      for (final p in [other, row]) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, p['id'] as int), child: Text('${p['name']}  •  ${p['stock']}', textDirection: TextDirection.ltr)),
    ]),
  );
  if (keep == null || !context.mounted) return false;
  final gone = keep == row['id'] ? other : row;
  if (!await showDiwanConfirm(context, title: 'تأكيد الضم', message: 'تُحذف «${gone['name']}» وتنتقل كميتها وسجلاتها إلى المادة الباقية.', confirmLabel: 'ضم', danger: true)) return false;
  if (!await act.act({'kind': 'merge', 'id': gone['id'], 'dst': keep}) || !context.mounted) return false;
  await CountActions(ref, context).repoint(gone['id'] as int, keep);
  return true;
}
