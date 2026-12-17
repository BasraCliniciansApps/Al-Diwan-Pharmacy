import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';
import 'ledger_actions.dart';
import 'purch_actions.dart' show todayIso;
import 'purch_data.dart';
import 'purch_log.dart' show dmy;

enum FKind { text, number, date, month, select, combo, multiline, toggle }

class FSpec {
  const FSpec(this.key, this.label, {this.initial = '', this.kind = FKind.text, this.options = const [], this.ltr = false, this.enabled = true});
  final String key, label, initial;
  final FKind kind;
  final List<(String, String)> options; // (قيمة، عنوان)
  final bool ltr, enabled;
}

final _dateRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _monthRe = RegExp(r'^\d{4}-\d{2}$');

String monthLabel(String m) => m.length >= 7 ? '${m.substring(5, 7)}/${m.substring(0, 4)}' : m;

/// نموذج حقول بسيط بنمط التطبيق. يعيد القيم (المفاتيح التبديلية '1'/'0') أو null عند الإلغاء.
Future<Map<String, String>?> showFields(
  BuildContext context, {
  required String title,
  required List<FSpec> fields,
  String confirmLabel = 'حفظ',
  String? Function(Map<String, String> v)? validate,
  void Function(String key, Map<String, String> v, void Function(String, String) set)? onChange,
  String Function(Map<String, String> v)? info,
  double width = 420,
}) {
  return showDialog<Map<String, String>>(
    context: context,
    builder: (_) => _FieldsDlg(title: title, fields: fields, confirmLabel: confirmLabel, validate: validate, onChange: onChange, info: info, width: width),
  );
}

class _FieldsDlg extends StatefulWidget {
  const _FieldsDlg({required this.title, required this.fields, required this.confirmLabel, this.validate, this.onChange, this.info, required this.width});
  final String title, confirmLabel;
  final List<FSpec> fields;
  final String? Function(Map<String, String>)? validate;
  final void Function(String, Map<String, String>, void Function(String, String))? onChange;
  final String Function(Map<String, String>)? info;
  final double width;
  @override
  State<_FieldsDlg> createState() => _FieldsDlgState();
}

class _FieldsDlgState extends State<_FieldsDlg> {
  late final Map<String, String> _v = {for (final f in widget.fields) f.key: f.initial};
  late final Map<String, TextEditingController> _c = {for (final f in widget.fields) f.key: TextEditingController(text: f.initial)};
  String? _err;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _set(String k, String v) {
    setState(() {
      _v[k] = v;
      if (_c[k]!.text != v) _c[k]!.text = v;
    });
  }

  void _changed(String k, String v) {
    setState(() {
      _v[k] = v;
      _err = null;
    });
    widget.onChange?.call(k, _v, _set);
  }

  Widget _field(FSpec f) {
    switch (f.kind) {
      case FKind.toggle:
        return SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(f.label), value: _v[f.key] == '1', onChanged: f.enabled ? (b) => _changed(f.key, b ? '1' : '0') : null);
      case FKind.select:
        return DropdownButtonFormField<String>(
          initialValue: f.options.any((o) => o.$1 == _v[f.key]) ? _v[f.key] : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: f.label, isDense: true),
          items: [for (final o in f.options) DropdownMenuItem(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis))],
          onChanged: f.enabled ? (s) => _changed(f.key, s ?? '') : null,
        );
      default:
        final num = f.kind == FKind.number;
        final ltr = f.ltr || num || f.kind == FKind.date || f.kind == FKind.month;
        return TextField(
          controller: _c[f.key],
          enabled: f.enabled,
          minLines: f.kind == FKind.multiline ? 2 : 1,
          maxLines: f.kind == FKind.multiline ? 4 : 1,
          textDirection: ltr ? TextDirection.ltr : null,
          keyboardType: num ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
          inputFormatters: num ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))] : null,
          onChanged: (s) => _changed(f.key, s),
          decoration: InputDecoration(
            labelText: f.label,
            isDense: true,
            hintText: f.kind == FKind.date ? 'YYYY-MM-DD' : (f.kind == FKind.month ? 'YYYY-MM' : null),
            suffixIcon: f.kind == FKind.combo
                ? PopupMenuButton<String>(
                    icon: const Icon(LucideIcons.chevronDown, size: 18),
                    tooltip: '',
                    onSelected: (s) {
                      _set(f.key, s);
                      widget.onChange?.call(f.key, _v, _set);
                    },
                    itemBuilder: (_) => [for (final o in f.options) PopupMenuItem(value: o.$1, child: Text(o.$2))],
                  )
                : null,
          ),
        );
    }
  }

  String? _check() {
    for (final f in widget.fields) {
      final s = (_v[f.key] ?? '').trim();
      if (f.kind == FKind.date && !_dateRe.hasMatch(s)) return 'اكتب ${f.label} بصيغة YYYY-MM-DD';
      if (f.kind == FKind.month && !_monthRe.hasMatch(s)) return 'اكتب ${f.label} بصيغة YYYY-MM';
    }
    return widget.validate?.call(_v);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: context.cSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(widget.title, style: ruqaa(size: 20, color: context.cTitle)),
        content: SizedBox(
          width: widget.width,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final f in widget.fields) ...[const SizedBox(height: 4), Padding(padding: const EdgeInsets.only(top: 6), child: _field(f))],
              if (widget.info != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(widget.info!(_v), style: TextStyle(color: context.cTextSub, fontWeight: FontWeight.w700))),
              if (_err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_err!, style: const TextStyle(color: DiwanColors.danger))),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text('إلغاء', style: TextStyle(color: context.cTextSub))),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(110, 44), backgroundColor: DiwanColors.navy),
            onPressed: () {
              final e = _check();
              if (e != null) {
                setState(() => _err = e);
                return;
              }
              Navigator.pop(context, {for (final e in _v.entries) e.key: e.value.trim()});
            },
            child: Text(widget.confirmLabel),
          ),
        ],
      ),
    );
  }
}

/// نافذة مردود جديد إلى مذخر (تطابق lgOpenReturn في الويب: مواد القائمة، المتاح للإرجاع، البونص، الاحتساب، إنقاص المخزن).
class NewReturnDialog extends StatefulWidget {
  const NewReturnDialog({super.key, required this.act, required this.data, required this.cat, this.supplier = '', this.listId = ''});
  final LedgerActions act;
  final PurchData data;
  final CatalogState cat;
  final String supplier, listId;
  @override
  State<NewReturnDialog> createState() => _NewReturnDialogState();
}

class _NewReturnDialogState extends State<NewReturnDialog> {
  late final TextEditingController _sup = TextEditingController(text: widget.supplier);
  final _date = TextEditingController(text: todayIso());
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _cn = TextEditingController();
  final _cnDate = TextEditingController();
  final _search = TextEditingController();
  late final String _evId = 'lg${DateTime.now().millisecondsSinceEpoch}${DateTime.now().microsecond % 999}';
  late List<String> _reasons = const ['قريب الانتهاء', 'منتهي الصلاحية', 'تالف', 'مشكلة في التسعيرة', 'لا يطابق المطلوب', 'ملصق ممزق', 'خطأ في الطلبية', 'أخرى'];
  String _listId = '', _reason = 'قريب الانتهاء', _mode = 'net', _refMonth = '', _err = '';
  bool _modeAuto = true, _closed = false, _deduct = true, _stmt = false;
  List<Map<String, dynamic>> _lines = [];

  @override
  void initState() {
    super.initState();
    final r = widget.act.returns({'kind': 'ret'}, 30);
    final rs = r?['reasons'];
    if (rs is List && rs.isNotEmpty) {
      _reasons = [for (final x in rs) '$x'];
      _reason = _reasons.first;
    }
    if (widget.listId.isNotEmpty) _pickList(widget.listId);
    _auto();
  }

  @override
  void dispose() {
    for (final c in [_sup, _date, _amount, _note, _cn, _cnDate, _search]) {
      c.dispose();
    }
    super.dispose();
  }

  void _auto() {
    final a = widget.act.autoMode(_listId, _date.text.trim());
    _refMonth = '${a['refMonth']}';
    _closed = a['closed'] == true;
    if (_modeAuto) _mode = '${a['mode']}';
  }

  void _pickList(String id) {
    _listId = id;
    final extra = _lines.where((l) => l['fromList'] != true).toList();
    _lines = id.isEmpty ? extra : [...widget.act.listLines(id), ...extra];
    _auto();
  }

  List<Map<String, dynamic>> get _lists {
    final k = keyOf(_sup.text);
    final out = [
      for (final r in widget.data.purchases)
        if (r['cancelled'] != true && !widget.data.row(r).bonusOnly && k.isNotEmpty && keyOf(r['supplier']) == k) r
    ]..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
    return out;
  }

  num get _auto$ => _lines.fold<num>(0, (s, l) => s + (numOf(l['qty']) > 0 ? numOf(l['qty']) * numOf(l['cost']) : 0));

  String get _hint {
    final m = monthLabel(_refMonth.isEmpty ? todayIso().substring(0, 7) : _refMonth);
    if (_closed) return 'شهر $m مُغلق، لذلك يُسجَّل تلقائياً «غير مقطوع» ولا يغيّر الكشف المُرسل.';
    return _mode == 'unrec' ? 'سيُسجَّل في «غير المقطوع» ولن يُخصم من أي كشف.' : 'سيُطرح من كشف شهر $m.';
  }

  Future<void> _save() async {
    final sup = _sup.text.trim();
    final draft = {
      'sup': sup,
      'date': _date.text.trim(),
      'listId': _listId,
      'lines': _lines,
      'reason': _reason,
      'amount': _amount.text.trim(),
      'note': _note.text.trim(),
      'cn': _cn.text.trim(),
      'cnDate': _cnDate.text.trim(),
      'mode': _mode,
      'deduct': _deduct,
      'stmt': _stmt,
    };
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(_date.text.trim())) {
      setState(() => _err = 'اكتب تاريخ الإرجاع بصيغة YYYY-MM-DD');
      return;
    }
    if (_cn.text.trim().isNotEmpty && _cnDate.text.trim().isNotEmpty && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(_cnDate.text.trim())) {
      setState(() => _err = 'اكتب تاريخ فاتورة المردود بصيغة YYYY-MM-DD');
      return;
    }
    setState(() => _err = '');
    final ok = await widget.act.saveReturn(draft, _evId);
    if (ok && mounted) Navigator.pop(context, true);
  }

  Widget _lineRow(int i) {
    final l = _lines[i];
    final fromList = l['fromList'] == true;
    final bmax = numOf(l['bmax']);
    String s(dynamic v) => v == null || v == 0 ? '' : (v is num && v == v.roundToDouble() ? '${v.toInt()}' : '$v');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${l['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)))),
              Text(fromList ? 'المتاح للإرجاع من القائمة: ${fmtNum(numOf(l['max']))}' : 'من المخزن (الموجود ${fmtNum(numOf(l['max']))})', style: TextStyle(color: context.cTextSub, fontSize: 11)),
            ]),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 84,
            child: TextField(
              key: ValueKey('q$i${l['pid']}'),
              controller: TextEditingController(text: s(l['qty']))..selection = TextSelection.collapsed(offset: s(l['qty']).length),
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'العدد', isDense: true),
              onChanged: (v) => setState(() => l['qty'] = int.tryParse(v) ?? 0),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 104,
            child: TextField(
              key: ValueKey('c$i${l['pid']}'),
              controller: TextEditingController(text: s(l['cost']))..selection = TextSelection.collapsed(offset: s(l['cost']).length),
              textDirection: TextDirection.ltr,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: const InputDecoration(labelText: 'السعر', isDense: true),
              onChanged: (v) => setState(() => l['cost'] = num.tryParse(v) ?? 0),
            ),
          ),
          if (!fromList) IconButton(tooltip: 'حذف', onPressed: () => setState(() => _lines.removeAt(i)), icon: const Icon(LucideIcons.x, size: 18)),
        ]),
        if (bmax > 0)
          Row(children: [
            Switch(value: l['bon'] == true, onChanged: (b) => setState(() {
                  l['bon'] = b;
                  l['bq'] = b ? bmax.toInt() : 0;
                })),
            Text('إرجاع البونص أيضاً (المتاح ${fmtNum(bmax)})', style: TextStyle(color: context.cTextSub, fontSize: 12)),
            if (l['bon'] == true) ...[
              const SizedBox(width: 10),
              SizedBox(
                width: 90,
                child: TextField(
                  key: ValueKey('b$i${l['pid']}'),
                  controller: TextEditingController(text: s(l['bq']))..selection = TextSelection.collapsed(offset: s(l['bq']).length),
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'كمية البونص', isDense: true),
                  onChanged: (v) => setState(() {
                    final n = int.tryParse(v) ?? 0;
                    l['bq'] = n > bmax ? bmax.toInt() : n;
                  }),
                ),
              ),
            ],
          ]),
      ]),
    );
  }

  Widget _results() {
    final q = _search.text.trim();
    if (q.isEmpty) return const SizedBox.shrink();
    final ids = widget.cat.engine.search(q).take(6).toList();
    return Container(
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
              onTap: () => setState(() {
                final ex = _lines.where((l) => l['pid'] == p['id'] && l['fromList'] != true);
                if (ex.isNotEmpty) {
                  ex.first['qty'] = numOf(ex.first['qty']).toInt() + 1;
                } else {
                  _lines.add({'pid': p['id'], 'name': p['name'], 'qty': 1, 'cost': numOf(p['costPrice']), 'max': numOf(p['qty']).toInt(), 'fromList': false});
                }
                _search.clear();
              }),
            );
          }),
        if (ids.isEmpty) Padding(padding: const EdgeInsets.all(10), child: Text('لا توجد نتائج', style: TextStyle(color: context.cTextSub))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lists = _lists;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: context.cSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760, maxHeight: 760),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('إرجاع إلى المذخر', style: ruqaa(size: 22, color: context.cTitle)),
              const SizedBox(height: 12),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _sup,
                          onChanged: (_) => setState(() {
                            _listId = '';
                            _lines.removeWhere((l) => l['fromList'] == true);
                            _auto();
                          }),
                          decoration: InputDecoration(
                            labelText: 'المذخر',
                            isDense: true,
                            suffixIcon: PopupMenuButton<String>(
                              icon: const Icon(LucideIcons.chevronDown, size: 18),
                              tooltip: '',
                              onSelected: (s) => setState(() {
                                _sup.text = s;
                                _listId = '';
                                _lines.removeWhere((l) => l['fromList'] == true);
                                _auto();
                              }),
                              itemBuilder: (_) => [for (final n in widget.data.supplierNames) PopupMenuItem(value: n, child: Text(n))],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: TextField(controller: _date, textDirection: TextDirection.ltr, onChanged: (_) => setState(_auto), decoration: const InputDecoration(labelText: 'تاريخ الإرجاع', hintText: 'YYYY-MM-DD', isDense: true)),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: lists.any((r) => r['id'] == _listId) ? _listId : '',
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'قائمة الشراء', isDense: true),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('بدون قائمة — مردود عام للمذخر')),
                        for (final r in lists) DropdownMenuItem(value: '${r['id']}', child: Text('${r['no']} — ${dmy(r['date'])} — ${fmtNum(widget.data.row(r).total)}')),
                      ],
                      onChanged: (v) => setState(() => _pickList(v ?? '')),
                    ),
                    const SizedBox(height: 10),
                    if (_lines.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('اختر قائمة شراء أو ابحث عن مادة من المخزن لإضافتها.', style: TextStyle(color: context.cTextSub))),
                    for (var i = 0; i < _lines.length; i++) _lineRow(i),
                    const SizedBox(height: 6),
                    TextField(controller: _search, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'أضف مادة أخرى من المخزن', prefixIcon: Icon(LucideIcons.search, size: 18), isDense: true)),
                    _results(),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _reasons.contains(_reason) ? _reason : null,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'السبب', isDense: true),
                          items: [for (final r in _reasons) DropdownMenuItem(value: r, child: Text(r))],
                          onChanged: (v) => setState(() => _reason = v ?? _reason),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _amount,
                          textDirection: TextDirection.ltr,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                          decoration: InputDecoration(labelText: 'المبلغ الكلي (د.ع)', hintText: _auto$ > 0 ? fmtNum(_auto$) : '0', isDense: true),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    TextField(controller: _note, decoration: const InputDecoration(labelText: 'ملاحظات', isDense: true)),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: TextField(controller: _cn, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'رقم فاتورة المردود (إن وُجدت)', isDense: true))),
                      const SizedBox(width: 10),
                      Expanded(child: TextField(controller: _cnDate, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'تاريخها', hintText: 'YYYY-MM-DD', isDense: true))),
                    ]),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _mode,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'طريقة الاحتساب', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'net', child: Text('يُخصم من كشف شهر القائمة')),
                        DropdownMenuItem(value: 'unrec', child: Text('مردود غير مقطوع (يتراكم)')),
                      ],
                      onChanged: (v) => setState(() {
                        _modeAuto = false;
                        _mode = v ?? _mode;
                      }),
                    ),
                    Padding(padding: const EdgeInsets.only(top: 6), child: Text(_hint, style: TextStyle(color: _closed ? DiwanColors.danger : context.cTextSub, fontSize: 12))),
                    SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('إنقاص الكميات من المخزن'), value: _deduct, onChanged: (b) => setState(() => _deduct = b)),
                    SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('استلمتُ الكشف'), value: _stmt, onChanged: (b) => setState(() => _stmt = b)),
                  ]),
                ),
              ),
              if (_err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_err, style: const TextStyle(color: DiwanColors.danger))),
              const SizedBox(height: 8),
              Row(children: [
                Text('مجموع المواد: ${fmtNum(_auto$)}', style: const TextStyle(fontWeight: FontWeight.w800)),
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(context), child: Text('إلغاء', style: TextStyle(color: context.cTextSub))),
                const SizedBox(width: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(150, 46), backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy),
                  onPressed: _save,
                  icon: const Icon(LucideIcons.save, size: 18),
                  label: const Text('حفظ المردود', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// تسجيل تسديد لمذخر بخصم (نسبة أو مبلغ يدوي) أو تعديله.
Future<bool> showPaymentForm(BuildContext context, LedgerActions act, PurchData data, {Map<String, dynamic>? ev}) async {
  var manual = ev != null && numOf(ev['disc']) > 0;
  String s(num n) => n == n.roundToDouble() ? '${n.toInt()}' : '$n';
  final net = ev == null ? '' : s(numOf(ev['gross']) - numOf(ev['disc']));
  final r = await showFields(
    context,
    title: ev == null ? 'تسجيل تسديد لمذخر' : 'تعديل تسديد لمذخر',
    fields: [
      FSpec('sup', 'المذخر', initial: '${ev?['supplier'] ?? ''}', kind: FKind.combo, options: [for (final n in data.supplierNames) (n, n)]),
      FSpec('date', 'التاريخ', initial: '${ev?['date'] ?? todayIso()}', kind: FKind.date),
      FSpec('net', 'المبلغ المسدَّد (الصافي بعد الخصم)', initial: net, kind: FKind.number),
      FSpec('pct', 'نسبة الخصم %', initial: ev?['pct'] == null || '${ev?['pct']}' == '' ? '' : '${ev?['pct']}', kind: FKind.number),
      FSpec('disc', 'مبلغ الخصم (اتركه ليُحسب من النسبة)', initial: ev == null || numOf(ev['disc']) == 0 ? '' : s(numOf(ev['disc'])), kind: FKind.number),
      FSpec('by', 'من سدّد', initial: '${ev?['by'] ?? 'accounts'}', kind: FKind.select, options: const [('accounts', 'الحسابات'), ('me', 'أنا')]),
      FSpec('no', 'رقم الوصل / القيد (اختياري)', initial: '${ev?['no'] ?? ''}', ltr: true),
      FSpec('note', 'ملاحظات', initial: '${ev?['note'] ?? ''}'),
      FSpec('stmt', 'استلمتُ كشف المذخر', initial: ev?['stmt'] == true ? '1' : '0', kind: FKind.toggle),
    ],
    onChange: (k, v, set) {
      if (k == 'disc') {
        manual = true;
        if ((v['disc'] ?? '').isEmpty) manual = false;
      }
      if (k == 'net' || k == 'pct' || (k == 'disc' && !manual)) {
        if (!manual) {
          final c = act.payCalc(v['net'] ?? '', v['pct'] ?? '');
          set('disc', '${c['disc']}');
        }
      }
    },
    info: (v) => 'المبلغ قبل الخصم: ${fmtNum((num.tryParse(v['net'] ?? '') ?? 0) + (num.tryParse(v['disc'] ?? '') ?? 0))} د.ع',
    validate: (v) {
      if ((v['sup'] ?? '').isEmpty) return 'اكتب اسم المذخر';
      if (!((num.tryParse(v['net'] ?? '') ?? 0) > 0)) return 'أدخل المبلغ المسدَّد';
      return null;
    },
  );
  if (r == null) return false;
  return act.savePayment(
    ev: ev,
    supplier: r['sup']!,
    date: r['date']!,
    net: r['net']!,
    pct: r['pct']!,
    disc: r['disc']!,
    manualDisc: manual,
    by: r['by']!,
    no: r['no']!,
    note: r['note']!,
    stmt: r['stmt'] == '1',
  );
}

Future<bool> showReceiptForm(BuildContext context, LedgerActions act, {Map<String, dynamic>? ev}) async {
  final r = await showFields(
    context,
    title: ev == null ? 'تسجيل وصل مقبوض من الحسابات' : 'تعديل وصل مقبوض',
    fields: [
      FSpec('date', 'التاريخ', initial: '${ev?['date'] ?? todayIso()}', kind: FKind.date),
      FSpec('no', 'رقم الوصل', initial: '${ev?['no'] ?? ''}', ltr: true),
      FSpec('amount', 'مبلغ الوصل (د.ع)', initial: ev == null ? '' : '${numOf(ev['amount'])}', kind: FKind.number),
      FSpec('note', 'ملاحظات', initial: '${ev?['note'] ?? ''}'),
    ],
    validate: (v) => (num.tryParse(v['amount'] ?? '') ?? 0) > 0 ? null : 'أدخل مبلغ الوصل',
  );
  if (r == null) return false;
  return act.saveReceipt(ev: ev, date: r['date']!, no: r['no']!, amount: r['amount']!, note: r['note']!);
}
