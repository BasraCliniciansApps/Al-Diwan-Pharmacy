import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../print/paper.dart';
import '../providers.dart';
import '../ui_bits.dart';
import 'money_actions.dart';
import 'purch_data.dart';

num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
String _s(Object? v) => v == null ? '' : '$v';
String _money(Object? v) => fmtNum(_n(v).round());

/// الزبائن والآجل (المالك أو صلاحية customers): من فواتير البيع نفسها عبر customers.js.
class CustomersPage extends ConsumerStatefulWidget {
  const CustomersPage({super.key, this.open});
  final int? open;
  @override
  ConsumerState<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends ConsumerState<CustomersPage> {
  bool _all = false, _ready = false;
  String _q = '';
  String? _key;

  @override
  void initState() {
    super.initState();
    () async {
      await MoneyActions.loadLocal(ref);
      if (mounted) setState(() => _ready = true);
    }();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).value;
    final md = ref.watch(moneyProvider);
    final cat = ref.watch(catalogProvider).value;
    ref.watch(purchProvider);
    ref.watch(moneyLsProvider);
    if (user != null && !(user.isOwner || user.can('customers'))) return const Center(child: Text('لا تملك صلاحية الزبائن.'));
    if (user == null || md.value == null || cat == null || !_ready) return const Center(child: CircularProgressIndicator());
    final act = MoneyActions(ref, context);
    final list = act.read('__m11Cus', {'all': _all, 'q': _q});
    if (list == null) return const SizedBox.shrink();
    final rows = (list['rows'] as List).cast<Map>();
    if (_key == null && widget.open != null && widget.open! < rows.length) _key = _s(rows[widget.open!]['key']);
    final one = _key == null ? null : act.read('__m11CusOne', {'key': _key});
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        width: 340,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('مجموع الآجل', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                Text('${_money(list['owed'])} د.ع', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: DiwanColors.danger)),
                Text('${fmtNum(_n(list['count']))} زبون', style: TextStyle(color: context.cTextSub, fontSize: 12)),
              ]),
            ),
            const SizedBox(height: 8),
            Row(children: [
              ChoiceChip(label: const Text('عليهم آجل'), selected: !_all, onSelected: (_) => setState(() => _all = false)),
              const SizedBox(width: 8),
              ChoiceChip(label: const Text('كل الزبائن'), selected: _all, onSelected: (_) => setState(() => _all = true)),
              const Spacer(),
              IconButton(tooltip: 'تحديث', onPressed: () => ref.read(moneyProvider.notifier).sync(manual: true, force: true), icon: const Icon(LucideIcons.refreshCw, size: 18)),
            ]),
            const SizedBox(height: 8),
            TextField(decoration: const InputDecoration(labelText: 'ابحث باسم الزبون', isDense: true), onChanged: (v) => setState(() => _q = v)),
            if (md.value?.error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('تعذّرت المزامنة، تُعرض النسخة المحلية.', style: TextStyle(color: context.cTextSub, fontSize: 12))),
            const SizedBox(height: 8),
            Expanded(
              child: rows.isEmpty
                  ? Center(child: Text(_all ? 'لا يوجد زبائن بعد.' : 'لا يوجد آجل على أحد.'))
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (_, i) {
                        final x = rows[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: DCard(
                            selected: x['key'] == _key,
                            onTap: () => setState(() => _key = _s(x['key'])),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            child: Row(children: [
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(_s(x['name']), style: const TextStyle(fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                                  Text('${fmtNum(_n(x['n']))} فاتورة • آخرها ${x['last']}', style: TextStyle(color: context.cTextSub, fontSize: 11.5)),
                                ]),
                              ),
                              if (_n(x['owed']) > 0) Text(_money(x['owed']), style: const TextStyle(fontWeight: FontWeight.w800, color: DiwanColors.danger)),
                            ]),
                          ),
                        );
                      },
                    ),
            ),
          ]),
        ),
      ),
      VerticalDivider(width: 1, color: context.cBorder),
      Expanded(child: one == null ? const Center(child: Text('اختر زبوناً لعرض كشف حسابه.')) : _statement(act, one)),
    ]);
  }

  Widget _statement(MoneyActions act, Map<String, dynamic> d) {
    final stmt = [for (final x in d['stmt'] as List) (x as List).cast<Object?>()];
    const widths = [86.0, 0.0, 72.0, 72.0, 82.0];
    Widget line(List<String> c, {bool header = false}) => Container(
          color: header ? context.cBorder.withValues(alpha: .45) : null,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(children: [
            for (var i = 0; i < 5; i++)
              if (widths[i] == 0)
                Expanded(child: Text(c[i], style: TextStyle(fontSize: 13, fontWeight: header ? FontWeight.w800 : FontWeight.w500)))
              else
                SizedBox(width: widths[i], child: Text(c[i], textAlign: i == 0 ? TextAlign.start : TextAlign.end, style: TextStyle(fontSize: 13, fontWeight: header || i == 4 ? FontWeight.w800 : FontWeight.w500))),
          ]),
        );
    final cells = [for (final x in stmt) [_s(x[0]), _s(x[1]), _n(x[2]) != 0 ? _money(x[2]) : '', _n(x[3]) != 0 ? _money(x[3]) : '', _money(x[4])]];
    return ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(_s(d['name']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        Text('المتبقي: ${_money(d['owed'])} د.ع', style: TextStyle(fontWeight: FontWeight.w800, color: _n(d['owed']) > 0 ? DiwanColors.danger : DiwanColors.success)),
        Text('مجموع المشتريات: ${_money(d['total'])} د.ع', style: TextStyle(color: context.cTextSub)),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 10, runSpacing: 8, children: [
        if (_n(d['owed']) > 0)
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy, minimumSize: const Size(0, 44)),
            onPressed: () => _pay(act, d),
            icon: const Icon(LucideIcons.banknote, size: 18),
            label: const Text('تسديد دفعة'),
          ),
        OutlinedButton.icon(onPressed: () => _print(d, cells, false), icon: const Icon(LucideIcons.printer, size: 18), label: const Text('طباعة كشف الحساب')),
        OutlinedButton.icon(onPressed: () => _print(d, cells, true), icon: const Icon(LucideIcons.fileDown, size: 18), label: const Text('حفظ PDF')),
      ]),
      const SizedBox(height: 12),
      DCard(
        padding: EdgeInsets.zero,
        child: Column(children: [
          line(const ['التاريخ', 'البيان', 'مدين', 'دائن', 'الرصيد'], header: true),
          for (final c in cells) ...[Divider(height: 1, color: context.cBorder), line(c)],
        ]),
      ),
    ]);
  }

  Future<void> _pay(MoneyActions act, Map<String, dynamic> d) async {
    final key = _key!;
    final input = TextEditingController(text: '${d['owed']}');
    String? err;
    final amount = await showDialog<num>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          void done() {
            final v = num.tryParse(input.text.replaceAll(',', '').trim()) ?? 0;
            if (v <= 0) return set(() => err = 'أدخل مبلغاً صحيحاً');
            Navigator.pop(ctx, v);
          }

          return AlertDialog(
            title: Text('تسديد دفعة — ${d['name']}'),
            content: SizedBox(
              width: 360,
              child: TextField(controller: input, autofocus: true, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'المبلغ (المتبقي ${_money(d['owed'])})', errorText: err), onSubmitted: (_) => done()),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('رجوع')), FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(140, 44)), onPressed: done, child: const Text('متابعة'))],
          );
        },
      ),
    );
    if (amount == null || !mounted) return;
    await act.pay(key, _s(d['name']), amount, (d['debts'] as List).cast<String>());
    if (mounted) setState(() {});
  }

  Future<void> _print(Map<String, dynamic> d, List<List<String>> cells, bool pdf) async {
    final title = 'كشف حساب: ${d['name']}';
    final pages = await paintA4Tables(title, [
      (name: '', head: const ['التاريخ', 'البيان', 'مدين', 'دائن', 'الرصيد'], rows: cells),
      (name: 'المتبقي: ${_money(d['owed'])} د.ع', head: const [], rows: const []),
    ], const [28, 72, 30, 30, 30]);
    await DiwanBusy.instance.run(() async {
      if (pdf) {
        await saveA4Pdf(title, pages);
      } else {
        await printA4Pages(title, pages);
      }
    });
  }
}
