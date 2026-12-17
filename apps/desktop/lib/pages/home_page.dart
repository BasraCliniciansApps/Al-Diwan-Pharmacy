import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cat = ref.watch(catalogProvider);
    final user = ref.watch(sessionProvider).value;
    final st = cat.value;
    if (st == null) {
      return Center(child: cat.hasError ? Text('تعذّر تحميل البيانات: ${cat.error}', style: const TextStyle(color: DiwanColors.danger)) : _Loading(label: 'جارٍ تحميل البيانات...'));
    }
    final s = st.summary;
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 860 ? 4 : 2;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('أهلاً ${user?.displayName ?? ''}', style: ruqaa(size: 24, color: context.cTitle)),
          const SizedBox(height: 12),
          GridView(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, crossAxisSpacing: 12, mainAxisSpacing: 12, mainAxisExtent: 92),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              Kpi(label: 'غير متوفر', value: fmtNum(s.out), color: DiwanColors.danger, onTap: () => context.push('/stock?tab=out')),
              Kpi(label: 'كمية قليلة', value: fmtNum(s.low), color: DiwanColors.goldDark, onTap: () => context.push('/alerts?f=low')),
              Kpi(label: 'قريب الانتهاء', value: fmtNum(s.exp), color: DiwanColors.goldDark, onTap: () => context.push('/alerts?f=m6')),
              Kpi(label: 'كل التنبيهات', value: fmtNum(s.alerts), onTap: () => context.push('/alerts')),
            ],
          ),
          const SizedBox(height: 14),
          GridView(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols == 4 ? 3 : 2, crossAxisSpacing: 12, mainAxisSpacing: 12, mainAxisExtent: 104),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              Kpi(label: 'عدد المواد', value: fmtNum(s.n), hint: 'تشمل المؤرشفة', onTap: () => context.push('/stock')),
              Kpi(label: 'قيمة المخزون بسعر البيع', value: fmtNum(s.valueSale), hint: 'المواد المجرودة والمسعّرة بكلفتها فقط (حساب الويب)'),
              if (user?.isOwner ?? false) Kpi(label: 'قيمة المخزون بالكلفة', value: fmtNum(s.valueCost), hint: 'للمالك فقط'),
            ],
          ),
          const SizedBox(height: 18),
          DCard(
            child: Row(children: [
              const Icon(LucideIcons.info, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text('هذه نسخة قراءة فقط (المرحلة 1): البيع والوارد والجرد تُضاف في المراحل التالية. البيانات تتحدث بالفرق من السحابة وتُحفظ على الجهاز.', style: TextStyle(color: context.cTextSub))),
            ]),
          ),
        ]),
      );
    });
  }
}

class _Loading extends StatelessWidget {
  const _Loading({required this.label});
  final String label;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(width: 36, height: 36, child: CircularProgressIndicator(color: DiwanColors.gold)),
        const SizedBox(height: 12),
        Text(label, style: TextStyle(color: context.cTextSub)),
      ]);
}
