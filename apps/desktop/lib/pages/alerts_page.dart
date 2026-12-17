import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';

String monthsTxt(int n) => n == 1 ? 'شهر' : n == 2 ? 'شهرين' : n + (n <= 10 ? 0 : 0) == 0 ? '' : '$n ${n <= 10 ? 'أشهر' : 'شهراً'}';

class AlertsPage extends ConsumerStatefulWidget {
  const AlertsPage({super.key, this.filter = 'all'});
  final String filter;
  @override
  ConsumerState<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends ConsumerState<AlertsPage> {
  late String _f = widget.filter;

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(catalogProvider).value;
    if (st == null) return const Center(child: CircularProgressIndicator(color: DiwanColors.gold));
    final am = ((st.summary.raw['alertMonths'] as List?) ?? const [1, 3, 6]).map((e) => (e as num).toInt()).toList();
    final kinds = <(String, String, bool Function(CatalogRow))>[
      ('all', 'كل التنبيهات', (r) => r.any),
      ('expired', 'منتهية الصلاحية', (r) => r.expired),
      ('m1', 'تنتهي خلال ${monthsTxt(am[0])}', (r) => r.m1),
      ('m3', 'تنتهي خلال ${monthsTxt(am[1])}', (r) => r.m3),
      ('m6', 'تنتهي خلال ${monthsTxt(am[2])}', (r) => r.m6),
      ('low', 'مخزون منخفض', (r) => r.low),
    ];
    final cur = kinds.firstWhere((k) => k.$1 == _f, orElse: () => kinds.first);
    final rows = st.summary.rows.where((r) => !r.arch && cur.$3(r)).toList()
      ..sort((a, b) => (a.days ?? 99999).compareTo(b.days ?? 99999));
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final k in kinds)
            ChoiceChip(
              label: Text('${k.$2}  (${fmtNum(st.summary.rows.where((r) => !r.arch && k.$3(r)).length)})'),
              selected: k.$1 == cur.$1,
              onSelected: (_) => setState(() => _f = k.$1),
              selectedColor: DiwanColors.navy,
              labelStyle: TextStyle(color: k.$1 == cur.$1 ? DiwanColors.gold : null, fontWeight: FontWeight.w700),
            ),
        ]),
        const SizedBox(height: 12),
        Expanded(
          child: rows.isEmpty
              ? Center(child: Text('لا توجد مواد في هذا التنبيه', style: TextStyle(color: context.cTextSub)))
              : ListView.builder(
                  itemExtent: 52,
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final r = rows[i];
                    final p = st.byId[r.id];
                    final days = r.days;
                    final dtxt = days == null ? '' : days <= 0 ? 'منتهية منذ ${-days} يوماً' : 'بعد $days يوماً';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: DCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        onTap: () => context.push('/stock?id=${r.id}'),
                        child: Row(children: [
                          Expanded(flex: 5, child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
                          Expanded(flex: 2, child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text(r.date.isEmpty ? '—' : r.date)))),
                          Expanded(flex: 2, child: Text(dtxt, style: TextStyle(color: (days ?? 1) <= 0 ? DiwanColors.danger : DiwanColors.goldDark, fontWeight: FontWeight.w700, fontSize: 13))),
                          Expanded(flex: 1, child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text('${p?['qty'] ?? 0}')))),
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
