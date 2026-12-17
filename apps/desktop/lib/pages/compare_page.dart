import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';

/// أرقام البرنامج جاهزة للمقارنة مع الويب (نفس دوال الويب تحسبها). لا كتابة ولا تعديل.
class ComparePage extends ConsumerWidget {
  const ComparePage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(catalogProvider).value;
    final user = ref.watch(sessionProvider).value;
    if (st == null) return const Center(child: CircularProgressIndicator(color: DiwanColors.gold));
    final s = st.summary;
    final db = ref.read(dbProvider);
    return FutureBuilder<List<int>>(
      future: Future.wait([db.countColl('pharmacy_products'), db.countColl('pharmacy_stock'), db.countColl('pharmacy_cost')]),
      builder: (context, snap) {
        final c = snap.data ?? [0, 0, 0];
        final lines = <(String, String, String)>[
          ('عدد المواد (كل ما في السحابة)', fmtNum(s.n), 'الويب: المخزن ← كل المواد (قبل التصفية)'),
          ('غير متوفر', fmtNum(s.out), 'الويب: الرئيسية ← غير متوفر'),
          ('كمية قليلة', fmtNum(s.low), 'الويب: الرئيسية ← كمية قليلة'),
          ('قريب الانتهاء', fmtNum(s.exp), 'الويب: الرئيسية ← قريب الانتهاء'),
          ('كل التنبيهات', fmtNum(s.alerts), 'الويب: شارة التنبيهات'),
          ('قيمة المخزون بسعر البيع', fmtNum(s.valueSale), 'الويب: المصروفات والأرباح ← قيمة المخزون (للمالك)'),
          if (user?.isOwner ?? false) ('قيمة المخزون بالكلفة', fmtNum(s.valueCost), 'الويب: المصروفات والأرباح ← الكلفة (للمالك)'),
        ];
        final txt = lines.map((l) => '${l.$1}: ${l.$2}').join('\n');
        return ListView(padding: const EdgeInsets.all(16), children: [
          DCard(
            child: Text('قارن كل رقم هنا بنظيره في الويب بعد اكتمال التحديث. أي فرق يعني خطأ في البرنامج الجديد ويجب إبلاغي به قبل الاعتماد. المؤرشفة تدخل في «عدد المواد» ولا تدخل في التنبيهات.', style: TextStyle(color: context.cTextSub, height: 1.6)),
          ),
          const SizedBox(height: 12),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: DCard(
                child: Row(children: [
                  Expanded(flex: 4, child: Text(l.$1, style: const TextStyle(fontWeight: FontWeight.w700))),
                  Expanded(flex: 4, child: Text(l.$3, style: TextStyle(color: context.cTextSub, fontSize: 12))),
                  SizedBox(width: 150, child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text(l.$2, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))))),
                ]),
              ),
            ),
          const SizedBox(height: 6),
          DCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('حالة المزامنة المحلية', style: TextStyle(fontWeight: FontWeight.w800, color: context.cTitle)),
              const SizedBox(height: 8),
              Text('وثائق محفوظة: مواد ${fmtNum(c[0])} • مخزون ${fmtNum(c[1])} • كلفة ${fmtNum(c[2])}'),
              if (st.report != null) Text('آخر مزامنة: ${st.report!.firstLoad ? 'تحميل أول' : 'بالفرق'} — قراءات محسوبة ${fmtNum(st.report!.reads)} — وثائق جديدة/معدّلة ${st.report!.changed.entries.map((e) => '${e.key.replaceAll('pharmacy_', '')}: ${e.value}').join('، ')}${st.report!.skipped.isEmpty ? '' : ' — بلا صلاحية: ${st.report!.skipped.join('، ')}'}'),
              if (st.error != null) Text('خطأ: ${st.error}', style: const TextStyle(color: DiwanColors.danger)),
            ]),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: SizedBox(width: 220, child: FilledButton(onPressed: () => Clipboard.setData(ClipboardData(text: txt)), child: const Text('نسخ الأرقام'))),
          ),
        ]);
      },
    );
  }
}
