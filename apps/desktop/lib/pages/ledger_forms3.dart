import 'package:diwan_ui/diwan_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';
import 'ledger_actions.dart';
import 'purch_actions.dart' show todayIso;
import 'purch_data.dart';

/// حقل بحث في المخزن مع قائمة نتائج (يُستعمل في البونص والمناقلة والتوحيد).
class StockPicker extends StatefulWidget {
  const StockPicker({super.key, required this.cat, required this.onPick, this.label = 'ابحث عن مادة من المخزن', this.limit = 6});
  final CatalogState cat;
  final void Function(Map<String, dynamic> p) onPick;
  final String label;
  final int limit;
  @override
  State<StockPicker> createState() => _StockPickerState();
}

class _StockPickerState extends State<StockPicker> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _c.text.trim();
    final ids = q.isEmpty ? const <int>[] : widget.cat.engine.search(q).take(widget.limit).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: _c, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: widget.label, prefixIcon: const Icon(LucideIcons.search, size: 18))),
      if (q.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(top: 4),
          decoration: BoxDecoration(border: Border.all(color: context.cBorder), borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            for (final id in ids)
              Builder(builder: (_) {
                final p = widget.cat.byId[id];
                if (p == null) return const SizedBox.shrink();
                return ListTile(
                  dense: true,
                  title: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${p['name']}', overflow: TextOverflow.ellipsis))),
                  subtitle: Text('بالمخزن ${fmtNum(numOf(p['qty']))}${numOf(p['costPrice']) > 0 ? ' • شراء ${fmtNum(numOf(p['costPrice']))}' : ''}', style: const TextStyle(fontSize: 11)),
                  onTap: () {
                    widget.onPick(p);
                    setState(_c.clear);
                  },
                );
              }),
            if (ids.isEmpty) Padding(padding: const EdgeInsets.all(10), child: Text('لا توجد نتائج', style: TextStyle(color: context.cTextSub))),
          ]),
        ),
    ]);
  }
}

Widget _dlg(BuildContext context, {required String title, required Widget body, required List<Widget> actions, double width = 560}) => Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: context.cSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width, maxHeight: 720),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: ruqaa(size: 22, color: context.cTitle)),
              const SizedBox(height: 12),
              Flexible(child: SingleChildScrollView(padding: const EdgeInsets.only(top: 8), child: body)),
              const SizedBox(height: 14),
              Row(children: actions),
            ]),
          ),
        ),
      ),
    );

ButtonStyle _gold() => FilledButton.styleFrom(backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy, minimumSize: const Size(0, 44));

// ---------------------------------------------------------------------------------------------
// بونص مستلم (هدية مندوب / عرض)
// ---------------------------------------------------------------------------------------------
class BonusDialog extends StatefulWidget {
  const BonusDialog({super.key, required this.act, required this.data, required this.cat, this.edit});
  final LedgerActions act;
  final PurchData data;
  final CatalogState cat;
  final Map<String, dynamic>? edit;
  @override
  State<BonusDialog> createState() => _BonusDialogState();
}

class _BonusDialogState extends State<BonusDialog> {
  late final Map<String, dynamic>? e = widget.edit;
  late final _name = TextEditingController(text: '${e?['name'] ?? ''}');
  late final _company = TextEditingController(text: '${e?['company'] ?? ''}');
  late final _qty = TextEditingController(text: e == null ? '' : '${e!['qty']}');
  late final _exp = TextEditingController(text: '${e?['expiry'] ?? ''}');
  late final _sup = TextEditingController(text: '${e?['supplier'] ?? ''}');
  late final _list = TextEditingController(text: '${e?['listNo'] ?? ''}');
  late final _date = TextEditingController(text: e?['date'] != null && '${e!['date']}'.isNotEmpty ? '${e!['date']}' : todayIso());
  late final _rep = TextEditingController(text: '${e?['rep'] ?? ''}');
  late final _sale = TextEditingController(text: e != null && numOf(e!['sale']) > 0 ? '${numOf(e!['sale']).round()}' : '');
  bool _stock = true, _busy = false;
  String _err = '';
  Map<String, dynamic>? _prod;

  @override
  void initState() {
    super.initState();
    _stock = e == null || e!['stockAdd'] == true;
    _prod = _find('${e?['name'] ?? ''}');
  }

  @override
  void dispose() {
    for (final c in [_name, _company, _qty, _exp, _sup, _list, _date, _rep, _sale]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic>? _find(String n) {
    final k = n.trim().toLowerCase();
    if (k.isEmpty) return null;
    for (final p in widget.cat.byId.values) {
      if ('${p['name']}'.trim().toLowerCase() == k) return p;
    }
    return null;
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _err = 'اكتب اسم المادة');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(_date.text.trim())) return setState(() => _err = 'اكتب التاريخ بصيغة 2026-12-31');
    final qty = int.tryParse(_qty.text.trim()) ?? 0;
    if (qty <= 0) return setState(() => _err = 'أدخل عدد العلب المجانية');
    setState(() {
      _busy = true;
      _err = '';
    });
    final ok = await widget.act.saveBonusRequest(e?['id'] as String?, {
      'name': name,
      'company': _company.text.trim(),
      'qty': qty,
      'expiry': _exp.text.trim(),
      'supplier': _sup.text.trim(),
      'listNo': _list.text.trim(),
      'date': _date.text.trim(),
      'rep': _rep.text.trim(),
      'sale': _sale.text.trim(),
      'stockAdd': _stock && _prod != null,
    });
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _dlg(
      context,
      title: e == null ? 'بونص مستلم (هدية مندوب أو عرض)' : 'تعديل البونص',
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        StockPicker(
          cat: widget.cat,
          onPick: (p) => setState(() {
            _prod = p;
            _name.text = '${p['name']}';
            if (_company.text.isEmpty && '${p['brand'] ?? ''}'.isNotEmpty) _company.text = '${p['brand']}';
            _stock = true;
          }),
        ),
        const SizedBox(height: 10),
        TextField(controller: _name, textDirection: TextDirection.ltr, onChanged: (v) => setState(() => _prod = _find(v)), decoration: const InputDecoration(labelText: 'المادة')),
        const SizedBox(height: 4),
        Text(_prod == null ? 'المادة غير موجودة بالمخزن: ستُسجَّل في السجل فقط.' : 'الكمية الحالية في المخزن: ${fmtNum(numOf(_prod!['qty']))}', style: TextStyle(color: context.cTextSub, fontSize: 12)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(controller: _qty, keyboardType: TextInputType.number, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'العدد المجاني'))),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: _sale, keyboardType: TextInputType.number, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'سعر البيع الكلي (اختياري)'))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(controller: _date, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'التاريخ'))),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: _exp, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'تاريخ النفاذ (اختياري)'))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Autocomplete<String>(
              initialValue: TextEditingValue(text: _sup.text),
              optionsBuilder: (v) => widget.data.supplierNames.where((n) => n.contains(v.text)),
              onSelected: (v) => _sup.text = v,
              fieldViewBuilder: (ctx, c, f, _) => TextField(controller: c, focusNode: f, onChanged: (v) => _sup.text = v, decoration: const InputDecoration(labelText: 'المذخر')),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: _list, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'رقم القائمة'))),
        ]),
        const SizedBox(height: 10),
        TextField(controller: _rep, decoration: const InputDecoration(labelText: 'المندوب (اختياري)')),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _stock && _prod != null,
          onChanged: _prod == null ? null : (v) => setState(() => _stock = v),
          title: const Text('إضافة الكمية إلى المخزن'),
        ),
        if (_err.isNotEmpty) Text(_err, style: const TextStyle(color: DiwanColors.danger, fontWeight: FontWeight.w700)),
      ]),
      actions: [
        FilledButton.icon(style: _gold(), onPressed: _busy ? null : _save, icon: const Icon(LucideIcons.save, size: 18), label: const Text('حفظ', style: TextStyle(fontWeight: FontWeight.w800))),
        const SizedBox(width: 8),
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('إلغاء')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// مناقلة بين الصيدليات
// ---------------------------------------------------------------------------------------------
class XferDialog extends StatefulWidget {
  const XferDialog({super.key, required this.act, required this.cat, required this.pharmacies, this.pharmacy = ''});
  final LedgerActions act;
  final CatalogState cat;
  final List<String> pharmacies;
  final String pharmacy;
  @override
  State<XferDialog> createState() => _XferDialogState();
}

class _XferDialogState extends State<XferDialog> {
  late String _ph = widget.pharmacy.isNotEmpty ? widget.pharmacy : (widget.pharmacies.isNotEmpty ? widget.pharmacies.first : '');
  String _dir = 'out', _mode = 'credit', _err = '';
  bool _stock = true, _busy = false;
  final _date = TextEditingController(text: todayIso());
  final _note = TextEditingController();
  final List<Map<String, dynamic>> _lines = [];
  late final String _evId = 'lg${DateTime.now().millisecondsSinceEpoch}${DateTime.now().microsecond % 999}';

  @override
  void dispose() {
    _date.dispose();
    _note.dispose();
    super.dispose();
  }

  num get _sum => _lines.fold<num>(0, (s, l) => s + (numOf(l['qty']) > 0 ? numOf(l['qty']) * numOf(l['cost']) : 0));

  Future<void> _save() async {
    if (_ph.isEmpty) return setState(() => _err = 'اختر الصيدلية، أو أضف صيدلية جديدة من شاشة المناقلة');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(_date.text.trim())) return setState(() => _err = 'اكتب التاريخ بصيغة 2026-12-31');
    final lines = [for (final l in _lines) if (numOf(l['qty']) > 0) {'pid': l['pid'], 'name': l['name'], 'qty': numOf(l['qty']).toInt(), 'cost': numOf(l['cost']), 'expiry': l['expiry'] ?? ''}];
    if (lines.isEmpty) return setState(() => _err = 'أضف مادة واحدة على الأقل بعدد صحيح');
    setState(() {
      _busy = true;
      _err = '';
    });
    final ok = await widget.act.saveTransfer({'evId': _evId, 'pharmacy': _ph, 'dir': _dir, 'mode': _mode, 'date': _date.text.trim(), 'note': _note.text.trim(), 'stock': _stock, 'lines': lines});
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _dlg(
      context,
      width: 720,
      title: 'مناقلة بين الصيدليات',
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            flex: 3,
            child: DropdownButtonFormField<String>(
              initialValue: _ph.isEmpty ? null : _ph,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'الصيدلية'),
              items: [for (final n in widget.pharmacies) DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => _ph = v ?? ''),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: DropdownButtonFormField<String>(
              initialValue: _dir,
              decoration: const InputDecoration(labelText: 'الاتجاه'),
              items: const [DropdownMenuItem(value: 'out', child: Text('إرسال إلى الصيدلية')), DropdownMenuItem(value: 'in', child: Text('استلام من الصيدلية'))],
              onChanged: (v) => setState(() => _dir = v ?? 'out'),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            flex: 3,
            child: DropdownButtonFormField<String>(
              initialValue: _mode,
              decoration: const InputDecoration(labelText: 'نوع المناقلة'),
              items: const [DropdownMenuItem(value: 'credit', child: Text('بالآجل')), DropdownMenuItem(value: 'consign', child: Text('على التصريف')), DropdownMenuItem(value: 'cash', child: Text('نقداً'))],
              onChanged: (v) => setState(() => _mode = v ?? 'credit'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(flex: 3, child: TextField(controller: _date, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'التاريخ'))),
        ]),
        const SizedBox(height: 10),
        for (var i = 0; i < _lines.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(flex: 5, child: Directionality(textDirection: TextDirection.ltr, child: Text('${_lines[i]['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)))),
              const SizedBox(width: 8),
              SizedBox(width: 80, child: TextField(controller: TextEditingController(text: '${_lines[i]['qty']}'), keyboardType: TextInputType.number, textDirection: TextDirection.ltr, onChanged: (v) => setState(() => _lines[i]['qty'] = int.tryParse(v) ?? 0), decoration: const InputDecoration(labelText: 'العدد'))),
              const SizedBox(width: 8),
              SizedBox(width: 110, child: TextField(controller: TextEditingController(text: '${numOf(_lines[i]['cost']).round()}'), keyboardType: TextInputType.number, textDirection: TextDirection.ltr, onChanged: (v) => setState(() => _lines[i]['cost'] = double.tryParse(v) ?? 0), decoration: const InputDecoration(labelText: 'سعر المناقلة'))),
              IconButton(onPressed: () => setState(() => _lines.removeAt(i)), icon: const Icon(LucideIcons.x, size: 18)),
            ]),
          ),
        StockPicker(
          cat: widget.cat,
          onPick: (p) => setState(() {
            final ex = _lines.where((l) => l['pid'] == p['id']);
            if (ex.isNotEmpty) {
              ex.first['qty'] = numOf(ex.first['qty']).toInt() + 1;
            } else {
              _lines.add({'pid': p['id'], 'name': p['name'], 'qty': 1, 'cost': numOf(p['costPrice']), 'expiry': ''});
            }
          }),
        ),
        const SizedBox(height: 10),
        TextField(controller: _note, decoration: const InputDecoration(labelText: 'ملاحظات')),
        SwitchListTile(contentPadding: EdgeInsets.zero, value: _stock, onChanged: (v) => setState(() => _stock = v), title: Text(_dir == 'out' ? 'تعديل المخزن (إنقاص الكميات عند الإرسال)' : 'تعديل المخزن (زيادة الكميات عند الاستلام)')),
        if (_err.isNotEmpty) Text(_err, style: const TextStyle(color: DiwanColors.danger, fontWeight: FontWeight.w700)),
      ]),
      actions: [
        FilledButton.icon(style: _gold(), onPressed: _busy ? null : _save, icon: const Icon(LucideIcons.save, size: 18), label: const Text('حفظ المناقلة', style: TextStyle(fontWeight: FontWeight.w800))),
        const SizedBox(width: 8),
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('إلغاء')),
        const Spacer(),
        Directionality(textDirection: TextDirection.ltr, child: Text('المبلغ: ${fmtNum(_sum)} د.ع', style: const TextStyle(fontWeight: FontWeight.w800))),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// ربط بونص: بقائمة وارد أو هدية مندوب
// ---------------------------------------------------------------------------------------------
class BlinkDialog extends StatefulWidget {
  const BlinkDialog({super.key, required this.act, required this.row, required this.reps});
  final LedgerActions act;
  final Map<String, dynamic> row;
  final List<String> reps;
  @override
  State<BlinkDialog> createState() => _BlinkDialogState();
}

class _BlinkDialogState extends State<BlinkDialog> {
  bool _byRep = false, _busy = false;
  String _rid = '', _err = '';
  late final _rep = TextEditingController(text: '${widget.row['rep'] ?? ''}');
  final _q = TextEditingController();
  late final List<Map<String, dynamic>> _cands = widget.act.blinkCandidates('${widget.row['id']}');

  @override
  void dispose() {
    _rep.dispose();
    _q.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_byRep && _rep.text.trim().isEmpty) return setState(() => _err = 'اكتب اسم المندوب');
    if (!_byRep && _rid.isEmpty) return setState(() => _err = 'اختر قائمة وارد');
    setState(() => _busy = true);
    final ok = await widget.act.blinkSet('${widget.row['id']}', rid: _byRep ? '' : _rid, rep: _byRep ? _rep.text.trim() : '');
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    final shown = _cands.where((c) => q.isEmpty || '${c['supplier']} ${c['no']}'.toLowerCase().contains(q)).take(60).toList();
    return _dlg(
      context,
      title: 'ربط البونص',
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${widget.row['name']} — ${fmtNum(numOf(widget.row['qty']))} مجاني', style: const TextStyle(fontWeight: FontWeight.w800)))),
        const SizedBox(height: 10),
        SegmentedButton<bool>(
          segments: const [ButtonSegment(value: false, label: Text('بقائمة وارد')), ButtonSegment(value: true, label: Text('هدية مندوب (بدون فاتورة)'))],
          selected: {_byRep},
          onSelectionChanged: (s) => setState(() => _byRep = s.first),
        ),
        const SizedBox(height: 10),
        if (!_byRep) ...[
          TextField(controller: _q, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'ابحث برقم القائمة أو المذخر', prefixIcon: Icon(LucideIcons.search, size: 18))),
          const SizedBox(height: 6),
          for (final c in shown)
            ListTile(
              dense: true,
              selected: _rid == c['id'],
              selectedTileColor: DiwanColors.gold.withValues(alpha: .15),
              onTap: () => setState(() => _rid = '${c['id']}'),
              title: Text('${c['supplier']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('قائمة ${c['no']} • ${'${c['date']}'}${c['same'] == true ? ' • نفس المذخر' : ''}', style: const TextStyle(fontSize: 12)),
              trailing: _rid == c['id'] ? const Icon(LucideIcons.check, size: 18) : null,
            ),
          if (shown.isEmpty) Padding(padding: const EdgeInsets.all(10), child: Text('لا توجد قوائم وارد.', style: TextStyle(color: context.cTextSub))),
        ] else
          Autocomplete<String>(
            initialValue: TextEditingValue(text: _rep.text),
            optionsBuilder: (v) => widget.reps.where((n) => n.contains(v.text)),
            onSelected: (v) => _rep.text = v,
            fieldViewBuilder: (ctx, c, f, _) => TextField(controller: c, focusNode: f, onChanged: (v) => _rep.text = v, decoration: const InputDecoration(labelText: 'اسم المندوب')),
          ),
        if (_err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err, style: const TextStyle(color: DiwanColors.danger, fontWeight: FontWeight.w700))),
      ]),
      actions: [
        FilledButton.icon(style: _gold(), onPressed: _busy ? null : _save, icon: const Icon(LucideIcons.link, size: 18), label: const Text('حفظ الربط', style: TextStyle(fontWeight: FontWeight.w800))),
        const SizedBox(width: 8),
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('إلغاء')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------
// اختيار مادة من المخزن لتوحيد الوارد عليها
// ---------------------------------------------------------------------------------------------
Future<Map<String, dynamic>?> pickStockItem(BuildContext context, CatalogState cat, {required String title, String? hint}) async {
  Map<String, dynamic>? picked;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => _dlg(
        ctx,
        title: title,
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (hint != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(hint, style: TextStyle(color: ctx.cTextSub, fontSize: 12))),
          if (picked != null)
            DCard(selected: true, child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${picked!['name']}', style: const TextStyle(fontWeight: FontWeight.w800))))),
          const SizedBox(height: 8),
          StockPicker(cat: cat, limit: 8, onPick: (p) => set(() => picked = p)),
        ]),
        actions: [
          FilledButton(style: _gold(), onPressed: picked == null ? null : () => Navigator.pop(ctx), child: const Text('اعتماد المادة', style: TextStyle(fontWeight: FontWeight.w800))),
          const SizedBox(width: 8),
          TextButton(
              onPressed: () {
                picked = null;
                Navigator.pop(ctx);
              },
              child: const Text('إلغاء')),
        ],
      ),
    ),
  );
  return picked;
}

// ---------------------------------------------------------------------------------------------
// منتهي / تالف: خسارة بسعر الشراء مع إنقاص المخزن اختيارياً
// ---------------------------------------------------------------------------------------------
const expReasons = ['منتهي الصلاحية', 'تالف', 'كسر', 'تلف تخزين', 'أخرى'];

class ExpDialog extends StatefulWidget {
  const ExpDialog({super.key, required this.act, required this.cat});
  final LedgerActions act;
  final CatalogState cat;
  @override
  State<ExpDialog> createState() => _ExpDialogState();
}

class _ExpDialogState extends State<ExpDialog> {
  String _reason = expReasons.first, _err = '';
  bool _stock = true, _busy = false;
  final _date = TextEditingController(text: todayIso());
  final _note = TextEditingController();
  final List<Map<String, dynamic>> _lines = [];
  late final String _evId = 'lg${DateTime.now().millisecondsSinceEpoch}${DateTime.now().microsecond % 999}';

  @override
  void dispose() {
    _date.dispose();
    _note.dispose();
    super.dispose();
  }

  num get _sum => _lines.fold<num>(0, (s, l) => s + (numOf(l['qty']) > 0 ? numOf(l['qty']) * numOf(l['cost']) : 0));

  Future<void> _save() async {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(_date.text.trim())) return setState(() => _err = 'اكتب التاريخ بصيغة 2026-12-31');
    final lines = [for (final l in _lines) if (numOf(l['qty']) > 0) {'pid': l['pid'], 'name': l['name'], 'qty': numOf(l['qty']).toInt(), 'cost': numOf(l['cost']), 'expiry': '${l['expiry'] ?? ''}'.trim()}];
    if (lines.isEmpty) return setState(() => _err = 'أضف مادة واحدة على الأقل بعدد صحيح');
    setState(() {
      _busy = true;
      _err = '';
    });
    final ok = await widget.act.saveExpired({'evId': _evId, 'reason': _reason, 'date': _date.text.trim(), 'note': _note.text.trim(), 'stock': _stock, 'lines': lines});
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _dlg(
      context,
      width: 760,
      title: 'منتهي / تالف',
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _reason,
              decoration: const InputDecoration(labelText: 'السبب'),
              items: [for (final r in expReasons) DropdownMenuItem(value: r, child: Text(r))],
              onChanged: (v) => setState(() => _reason = v ?? expReasons.first),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: _date, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'التاريخ'))),
        ]),
        const SizedBox(height: 10),
        for (var i = 0; i < _lines.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(flex: 5, child: Directionality(textDirection: TextDirection.ltr, child: Text('${_lines[i]['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)))),
              const SizedBox(width: 8),
              SizedBox(
                width: 70,
                child: TextField(
                  controller: TextEditingController(text: '${_lines[i]['qty']}'),
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  onChanged: (v) => setState(() => _lines[i]['qty'] = int.tryParse(v) ?? 0),
                  decoration: const InputDecoration(labelText: 'العدد'),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 110,
                child: TextField(
                  controller: TextEditingController(text: '${numOf(_lines[i]['cost']).round()}'),
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  onChanged: (v) => setState(() => _lines[i]['cost'] = double.tryParse(v) ?? 0),
                  decoration: const InputDecoration(labelText: 'سعر الشراء'),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 100,
                child: TextField(
                  controller: TextEditingController(text: '${_lines[i]['expiry'] ?? ''}'),
                  textDirection: TextDirection.ltr,
                  onChanged: (v) => _lines[i]['expiry'] = v,
                  decoration: const InputDecoration(labelText: 'النفاذ'),
                ),
              ),
              IconButton(onPressed: () => setState(() => _lines.removeAt(i)), icon: const Icon(LucideIcons.x, size: 18)),
            ]),
          ),
        StockPicker(
          cat: widget.cat,
          onPick: (p) => setState(() {
            final ex = _lines.where((l) => l['pid'] == p['id']);
            if (ex.isNotEmpty) {
              ex.first['qty'] = numOf(ex.first['qty']).toInt() + 1;
            } else {
              _lines.add({'pid': p['id'], 'name': p['name'], 'qty': 1, 'cost': numOf(p['costPrice']), 'expiry': ''});
            }
          }),
        ),
        const SizedBox(height: 10),
        TextField(controller: _note, decoration: const InputDecoration(labelText: 'ملاحظات')),
        SwitchListTile(contentPadding: EdgeInsets.zero, value: _stock, onChanged: (v) => setState(() => _stock = v), title: const Text('تعديل المخزن (إنقاص الكميات)')),
        if (_err.isNotEmpty) Text(_err, style: const TextStyle(color: DiwanColors.danger, fontWeight: FontWeight.w700)),
      ]),
      actions: [
        FilledButton.icon(style: _gold(), onPressed: _busy ? null : _save, icon: const Icon(LucideIcons.save, size: 18), label: const Text('حفظ', style: TextStyle(fontWeight: FontWeight.w800))),
        const SizedBox(width: 8),
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('إلغاء')),
        const Spacer(),
        Directionality(textDirection: TextDirection.ltr, child: Text('الخسارة: ${fmtNum(_sum)} د.ع', style: const TextStyle(fontWeight: FontWeight.w800))),
      ],
    );
  }
}
