import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import 'followups_actions.dart';
import 'needs_actions.dart';
import 'purch_actions.dart' show todayIso;
import 'purch_data.dart';

/// ماذا فعل الزبون / سبب عدم البيع (FM_ALT / FM_WHY في followups.js).
const missAlt = {'none': 'غادر دون شراء', 'accepted': 'قبل بديلاً', 'other': 'اشترى من مكان آخر'};
const missWhy = {'out': 'نافدة من المخزن', 'never': 'لا نوفرها أصلاً', 'price': 'السعر', 'brand': 'ماركة محددة'};

/// سطر «اسم: قيمة» في نوافذ التفاصيل.
Widget kvRow(BuildContext c, String k, String v, {bool ltr = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 150, child: Text(k, style: TextStyle(color: c.cTextSub, fontSize: 12))),
        Expanded(child: Text(v, textDirection: ltr ? TextDirection.ltr : null, style: const TextStyle(fontWeight: FontWeight.w700))),
      ]),
    );

/// نافذة بحث واختيار مادة من المخزن. تعيد {id, name, stock}.
class ProductPickDialog extends StatefulWidget {
  const ProductPickDialog({super.key, required this.ref, this.title = 'اختيار مادة'});
  final WidgetRef ref;
  final String title;
  @override
  State<ProductPickDialog> createState() => _ProductPickDialogState();
}

class _ProductPickDialogState extends State<ProductPickDialog> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final res = _q.trim().isEmpty ? const <Map<String, dynamic>>[] : NeedsActions(widget.ref, context).search(_q);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 460,
        height: 360,
        child: Column(children: [
          TextField(autofocus: true, decoration: const InputDecoration(hintText: 'ابحث بالاسم أو الباركود', isDense: true), onChanged: (v) => setState(() => _q = v)),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(children: [
              for (final p in res) ListTile(dense: true, title: Text('${p['name']}', textDirection: TextDirection.ltr), subtitle: Text('المتوفر: ${p['stock']}'), onTap: () => Navigator.pop(context, p)),
              if (_q.trim().isNotEmpty && res.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('المادة غير موجودة في المخزن.')),
            ]),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق'))],
    );
  }
}

/// تسجيل طلب غير متوفر (fmQuick): مادة من المخزن أو اسم حر، ماذا فعل الزبون، السبب، الكمية، الزبون والهاتف.
class MissDialog extends StatefulWidget {
  const MissDialog({super.key, required this.ref, this.pid, this.name = ''});
  final WidgetRef ref;
  final Object? pid;
  final String name;
  @override
  State<MissDialog> createState() => _MissDialogState();
}

class _MissDialogState extends State<MissDialog> {
  late Object? _pid = widget.pid;
  late final _item = TextEditingController(text: widget.name);
  final _qty = TextEditingController(text: '1'), _cust = TextEditingController(), _phone = TextEditingController();
  late final _date = TextEditingController(text: todayIso());
  String _alt = 'none', _why = '';
  bool _rx = false;
  String? _err;

  Future<void> _pick() async {
    final p = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => ProductPickDialog(ref: widget.ref));
    if (p != null) {
      setState(() {
        _pid = p['id'];
        _item.text = '${p['name']}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تسجيل طلب غير متوفر'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(child: TextField(controller: _item, textDirection: TextDirection.ltr, onChanged: (_) => _pid = null, decoration: const InputDecoration(labelText: 'المادة المطلوبة', isDense: true))),
              const SizedBox(width: 8),
              OutlinedButton.icon(onPressed: _pick, icon: const Icon(LucideIcons.search, size: 16), label: const Text('من المخزن')),
            ]),
            if (_pid != null) const Padding(padding: EdgeInsets.only(top: 4), child: Text('تم اختيار المادة من المخزن', style: TextStyle(color: DiwanColors.success, fontSize: 12))),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _alt,
              decoration: const InputDecoration(labelText: 'ماذا فعل الزبون؟', isDense: true),
              items: [for (final e in missAlt.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _alt = v ?? 'none'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _why,
              decoration: const InputDecoration(labelText: 'سبب عدم البيع (اختياري)', isDense: true),
              items: [const DropdownMenuItem(value: '', child: Text('تلقائي')), for (final e in missWhy.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _why = v ?? ''),
            ),
            const SizedBox(height: 10),
            Row(children: [
              SizedBox(width: 120, child: TextField(controller: _qty, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: const InputDecoration(labelText: 'الكمية', isDense: true))),
              const SizedBox(width: 12),
              Switch(value: _rx, onChanged: (v) => setState(() => _rx = v)),
              const Text('بوصفة طبية'),
              const SizedBox(width: 12),
              Expanded(child: TextField(controller: _date, decoration: const InputDecoration(labelText: 'تاريخ الطلب', isDense: true))),
            ]),
            const SizedBox(height: 10),
            TextField(controller: _cust, decoration: const InputDecoration(labelText: 'اسم الزبون (اختياري)', isDense: true)),
            const SizedBox(height: 10),
            TextField(controller: _phone, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'رقم الهاتف (اختياري، للاتصال عند توفر المادة)', isDense: true)),
            if (_err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err!, style: const TextStyle(color: DiwanColors.danger))),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: DiwanColors.navy),
          onPressed: () {
            if (_item.text.trim().isEmpty) return setState(() => _err = 'اكتب اسم المادة');
            Navigator.pop(context, {'pid': _pid, 'item': _item.text.trim(), 'alt': _alt, 'why': _why, 'qty': _qty.text, 'rx': _rx, 'cust': _cust.text, 'phone': _phone.text, 'date': _date.text.trim()});
          },
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}

/// نموذج وعد مندوب (promise) أو مادة مأخوذة (loan) بحقول الويب نفسها. يعيد المسودة لـ fuSave0.
class FuFormDialog extends ConsumerStatefulWidget {
  const FuFormDialog({super.key, required this.ref, required this.act, required this.type, this.edit});
  final WidgetRef ref;
  final FollowActions act;
  final String type;
  final Map<String, dynamic>? edit;
  @override
  ConsumerState<FuFormDialog> createState() => _FuFormDialogState();
}

class _FuFormDialogState extends ConsumerState<FuFormDialog> {
  late final bool _isP = widget.type == 'promise';
  late final Map<String, dynamic> _e = widget.edit ?? const {};
  String _s(String k) => _e[k] == null ? '' : '${_e[k]}';
  late final _rep = TextEditingController(text: _s('rep')), _co = TextEditingController(text: _s('company')), _ph = TextEditingController(text: _s('phone'));
  late final _person = TextEditingController(text: _s('person')), _qty = TextEditingController(text: _s('qty') == '0' ? '' : _s('qty')), _loose = TextEditingController(text: _s('loose') == '0' ? '' : _s('loose'));
  late final _amount = TextEditingController(text: _s('amount') == '0' ? '' : _s('amount')), _bonus = TextEditingController(text: _s('bonus')), _note = TextEditingController(text: _s('note'));
  late final _date = TextEditingController(text: _s('date').isEmpty ? todayIso() : _s('date')), _item = TextEditingController(text: _s('item'));
  late String _supplier = _s('supplier');
  late Object? _pid = _e['pid'];
  late String _mode = _s('mode').isEmpty ? 'item' : _s('mode');
  late bool _pulled = _e['status'] == 'wait_bonus', _deduct = true;
  String? _err;

  bool get _locked => widget.edit != null && !_isP && _e['stockOut'] == true;

  Future<void> _pick() async {
    final p = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => ProductPickDialog(ref: widget.ref));
    if (p != null) {
      setState(() {
        _pid = p['id'];
        _item.text = '${p['name']}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = ref.read(purchProvider).value?.supplierNames ?? const <String>[];
    final reps = [for (final r in (widget.act.reps()?['names'] as List? ?? const [])) '$r'];
    Widget f(String label, TextEditingController c, {bool num = false, bool ltr = false, int lines = 1, bool enabled = true}) => TextField(
          controller: c,
          enabled: enabled,
          minLines: lines,
          maxLines: lines,
          keyboardType: num ? TextInputType.number : null,
          inputFormatters: num ? [FilteringTextInputFormatter.digitsOnly] : null,
          textDirection: ltr ? TextDirection.ltr : null,
          decoration: InputDecoration(labelText: label, isDense: true),
        );
    final title = _isP ? (widget.edit == null ? 'وعد جديد من مندوب' : 'تعديل وعد') : (widget.edit == null ? 'مادة مأخوذة جديدة' : 'تعديل مادة مأخوذة');
    final itemRow = Row(children: [
      Expanded(child: TextField(controller: _item, enabled: !_locked, textDirection: TextDirection.ltr, onChanged: (_) => _pid = null, decoration: InputDecoration(labelText: _isP ? 'المادة المطلوب سحبها' : 'المادة المأخوذة', isDense: true))),
      const SizedBox(width: 8),
      OutlinedButton.icon(onPressed: _locked ? null : _pick, icon: const Icon(LucideIcons.search, size: 16), label: const Text('من المخزن')),
    ]);
    const gap = SizedBox(height: 10);
    final me = ref.read(sessionProvider).value;
    final stockOk = me != null && (me.isOwner || me.can('stockEdit') || me.can('sell'));
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            if (!_isP) ...[f('اسم الشخص أو الصيدلية', _person), gap],
            f(_isP ? 'المندوب' : 'اسم المندوب (اختياري)', _rep),
            if (reps.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(spacing: 6, children: [
                  for (final n in reps.take(8))
                    ActionChip(
                      label: Text(n),
                      onPressed: () {
                        final i = widget.act.repInfo(n);
                        setState(() {
                          _rep.text = n;
                          if (_co.text.isEmpty) _co.text = '${i?['company'] ?? ''}';
                          if (_ph.text.isEmpty) _ph.text = '${i?['phone'] ?? ''}';
                        });
                      },
                    ),
                ]),
              ),
            gap,
            Row(children: [Expanded(child: f('الشركة', _co)), const SizedBox(width: 10), Expanded(child: f('الهاتف (اختياري)', _ph, ltr: true))]),
            gap,
            if (!_isP) ...[
              SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'item', label: Text('مادة بمادة')), ButtonSegment(value: 'amount', label: Text('تعويض بمبلغ'))],
                selected: {_mode},
                onSelectionChanged: _locked ? null : (s) => setState(() => _mode = s.first),
              ),
              gap,
            ],
            if (_isP || _mode == 'item' || _item.text.isNotEmpty) ...[itemRow, gap],
            if (_isP) ...[
              Row(children: [
                Expanded(child: f('الكمية المطلوب سحبها', _qty, num: true)),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: names.contains(_supplier) || _supplier.isEmpty ? _supplier : null,
                    decoration: const InputDecoration(labelText: 'المذخر الذي تسحب منه', isDense: true),
                    items: [const DropdownMenuItem(value: '', child: Text('—')), for (final n in names) DropdownMenuItem(value: n, child: Text(n))],
                    onChanged: (v) => _supplier = v ?? '',
                  ),
                ),
              ]),
              gap,
              f('البونص الموعود (مثال: 2 علبة، أو خصم 10٪)', _bonus),
              gap,
              Row(children: [
                Expanded(child: f('تاريخ الوعد', _date)),
                const SizedBox(width: 10),
                Switch(value: _pulled, onChanged: (v) => setState(() => _pulled = v)),
                const Text('تم سحب المادة بالفعل'),
              ]),
            ] else ...[
              if (_locked) const Padding(padding: EdgeInsets.only(bottom: 6), child: Text('الكمية والمادة مقفلتان لأنها خُصمت من المخزن. احذف السجل لإعادة الكمية ثم أنشئ غيره.', style: TextStyle(color: DiwanColors.goldDark, fontSize: 12))),
              Row(children: [Expanded(child: f('العلب', _qty, num: true, enabled: !_locked)), const SizedBox(width: 10), Expanded(child: f('الأجزاء', _loose, num: true, enabled: !_locked))]),
              gap,
              if (_mode == 'amount') ...[f('مبلغ المادة المتفق عليه (د.ع)', _amount, num: true), gap],
              f('التاريخ', _date),
              if (!_locked && _pid != null && widget.edit == null && stockOk)
                Row(children: [Switch(value: _deduct, onChanged: (v) => setState(() => _deduct = v)), const Expanded(child: Text('خصم الكمية من المخزن الآن (وتعود عند الإعادة)'))]),
            ],
            gap,
            f('ملاحظة (اختياري)', _note, lines: 2),
            if (_err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err!, style: const TextStyle(color: DiwanColors.danger))),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: DiwanColors.navy),
          onPressed: () {
            String? err;
            if (_isP) {
              if (_rep.text.trim().isEmpty) err = 'اكتب اسم المندوب';
              if (err == null && _item.text.trim().isEmpty) err = 'اختر المادة أو اكتب اسمها';
            } else {
              if (_person.text.trim().isEmpty) err = 'اكتب اسم من أخذ المادة';
              if (err == null && _mode == 'item' && _item.text.trim().isEmpty) err = 'اختر المادة المأخوذة';
              final q = int.tryParse(_qty.text) ?? 0, l = int.tryParse(_loose.text) ?? 0, a = double.tryParse(_amount.text) ?? 0;
              if (err == null && !(q > 0 || l > 0) && !(a > 0)) err = 'أدخل عدد العلب أو الأجزاء أو المبلغ';
            }
            if (err == null && _date.text.trim().isEmpty) err = 'اختر التاريخ';
            if (err != null) return setState(() => _err = err);
            Navigator.pop(context, <String, dynamic>{
              ...?widget.edit,
              'type': widget.type,
              'rep': _rep.text,
              'company': _co.text,
              'phone': _ph.text,
              'pid': _pid,
              'item': _item.text,
              'qty': _qty.text,
              'date': _date.text.trim(),
              'note': _note.text,
              if (_isP) ...{'supplier': _supplier, 'bonus': _bonus.text, 'pulled': _pulled},
              if (!_isP) ...{'person': _person.text, 'mode': _mode, 'loose': _loose.text, 'amount': _amount.text, 'deduct': _deduct},
            });
          },
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
