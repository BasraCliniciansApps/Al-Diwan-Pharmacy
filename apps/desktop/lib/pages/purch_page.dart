import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../ui_bits.dart';
import 'purch_actions.dart';
import 'purch_data.dart';
import 'purch_log.dart';
import 'purch_new.dart';
import 'purch_records.dart';
import 'purch_records3.dart' show PullSec;

const _tabs = ['وارد جديد', 'الفواتير', 'السجلات', 'المستحقات', 'المذاخر', 'مسحوبات المواد'];

/// قسم الوارد: نفس تبويبات الهاتف بتخطيط حاسوب.
class PurchPage extends ConsumerStatefulWidget {
  const PurchPage({super.key, this.tab = 0, this.records = 'month'});
  final int tab;
  final String records;
  @override
  ConsumerState<PurchPage> createState() => _PurchPageState();
}

class _PurchPageState extends ConsumerState<PurchPage> {
  late int _tab = widget.tab;

  @override
  Widget build(BuildContext context) {
    ref.watch(purchProvider);
    return Column(children: [
      DiwanTabs(labels: _tabs, index: _tab, onChanged: (i) => setState(() => _tab = i)),
      Expanded(
        child: switch (_tab) {
          0 => PurchNewTab(onSaved: () => setState(() => _tab = 1)),
          1 => PurchLogTab(onEdit: (r) {
              PurchActions(ref, context).loadForEdit(r);
              setState(() => _tab = 0);
            }),
          2 => PurchRecordsTab(initial: widget.records),
          3 => const PurchDebtTab(),
          4 => const PurchSuppliersTab(),
          5 => const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 16), child: PullSec()),
          _ => _Soon(label: _tabs[_tab]),
        },
      ),
    ]);
  }
}

class _Soon extends StatelessWidget {
  const _Soon({required this.label});
  final String label;
  @override
  Widget build(BuildContext context) => Center(
        child: DCard(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(LucideIcons.hammer, size: 30, color: DiwanColors.goldDark),
            const SizedBox(height: 10),
            Text(label, style: ruqaa(size: 22, color: context.cTitle)),
            const SizedBox(height: 6),
            Text('هذا السجل يُضاف في الدفعات القادمة من المرحلة الثالثة.', style: TextStyle(color: context.cTextSub)),
          ]),
        ),
      );
}

/// نافذة إدخال مبلغ (تسديد).
Future<num?> askAmount(BuildContext context, {required String title, required String hint, required num initial, required num max}) async {
  final c = TextEditingController(text: '${initial.round()}');
  final r = await showDialog<num>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: ctx.cSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(title, style: ruqaa(size: 20, color: ctx.cTitle)),
        content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(hint, style: TextStyle(color: ctx.cTextSub)),
            const SizedBox(height: 10),
            TextField(
              controller: c,
              autofocus: true,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: const InputDecoration(labelText: 'المبلغ (د.ع)', isDense: true),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('إلغاء', style: TextStyle(color: ctx.cTextSub))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(110, 44), backgroundColor: DiwanColors.navy),
            onPressed: () {
              final v = num.tryParse(c.text) ?? 0;
              if (v > 0) Navigator.pop(ctx, v > max ? max : v);
            },
            child: const Text('تسجيل الدفعة'),
          ),
        ],
      ),
    ),
  );
  c.dispose();
  return r;
}
