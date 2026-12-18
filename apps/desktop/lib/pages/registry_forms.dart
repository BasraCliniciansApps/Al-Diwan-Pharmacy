import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../ui_bits.dart';
import 'registry_actions.dart';

num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
String _s(Object? v) => v == null ? '' : '$v';
final _digits = [FilteringTextInputFormatter.digitsOnly];
final _decimal = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];

/// نافذة إدخال نص واحد (اسم قسم أو تصنيف أو باركود).
Future<String?> askTextDialog(BuildContext context, String title, {String initial = '', String label = 'الاسم'}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(width: 380, child: TextField(controller: c, autofocus: true, decoration: InputDecoration(labelText: label), onSubmitted: (v) => Navigator.pop(ctx, v.trim()))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(140, 44)), onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('حفظ')),
      ],
    ),
  );
}

/// تعديل العدد (علب كاملة + أجزاء مفتوحة). يعيد {q,l} أو null.
class CountDialog extends StatefulWidget {
  const CountDialog({super.key, required this.row});
  final Map<String, dynamic> row;
  @override
  State<CountDialog> createState() => _CountDialogState();
}

class _CountDialogState extends State<CountDialog> {
  late final _q = TextEditingController(text: '${widget.row['qty']}');
  late final _l = TextEditingController(text: '${widget.row['loose']}');

  void _ok() {
    final sc = _n(widget.row['sub']).toInt();
    var q = int.tryParse(_q.text) ?? 0, l = sc > 1 ? (int.tryParse(_l.text) ?? 0) : 0;
    if (sc > 1) {
      final t = q * sc + l;
      q = t ~/ sc;
      l = t % sc;
    }
    Navigator.pop(context, {'q': q, 'l': l});
  }

  @override
  Widget build(BuildContext context) {
    final sc = _n(widget.row['sub']).toInt();
    return AlertDialog(
      title: const Text('تعديل العدد'),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${widget.row['name']}', textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextField(controller: _q, autofocus: true, inputFormatters: _digits, decoration: const InputDecoration(labelText: 'علب كاملة'), onSubmitted: (_) => _ok())),
            if (sc > 1) ...[
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: _l, inputFormatters: _digits, decoration: InputDecoration(labelText: '${widget.row['subType']} مفتوحة'), onSubmitted: (_) => _ok())),
            ],
          ]),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')), FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(140, 44)), onPressed: _ok, child: const Text('حفظ'))],
    );
  }
}

/// نموذج المادة (جديدة أو تعديل). يعيد المسودة كما ينتظرها `__m9Save` أو null.
class ProductFormDialog extends StatefulWidget {
  const ProductFormDialog({super.key, required this.act, required this.data, required this.owner, this.barcode = '', this.count});

  /// قسم «الجرد» (من `__m10Form`)، ويغيب لمن لا يملك صلاحية الجرد.
  final Map<String, dynamic>? count;
  final RegistryActions act;
  final Map<String, dynamic> data;
  final bool owner;
  final String barcode;
  @override
  State<ProductFormDialog> createState() => _ProductFormDialogState();
}

class _ProductFormDialogState extends State<ProductFormDialog> {
  late final Map<String, dynamic> p = Map<String, dynamic>.from((widget.data['p'] as Map?) ?? const {});
  late final List<String> depts = [for (final d in widget.data['departments'] as List) '$d'];
  late final List<String> cats = [for (final c in widget.data['subCategories'] as List) '$c'];
  late final Map deptSubs = (widget.data['deptSubs'] as Map?) ?? const {};
  late final List<Map> forms = [for (final f in widget.data['forms'] as List) f as Map];
  late String dept = _s(p['department']).isNotEmpty ? _s(p['department']) : (depts.isEmpty ? '' : depts.first);
  late String cat = _s(p['category']);
  late String form = _s(p['form']);
  late String mode = _s(p['pricing']).isEmpty ? 'manual' : _s(p['pricing']);
  late final List<String> codes = [
    for (final b in (widget.data['barcodes'] as List? ?? const [])) '$b',
    if (widget.barcode.isNotEmpty) widget.barcode,
  ];
  late final List<_Batch> batches = [
    for (final b in (widget.data['batches'] as List? ?? const [])) _Batch.from(b as Map),
  ];
  final Map<String, TextEditingController> _c = {};
  final _code = TextEditingController();
  String _err = '';
  late bool _counted = widget.count?['counted'] == true;
  late String _cnList = '${widget.count?['list'] ?? ''}', _cnGroup = '${widget.count?['group'] ?? ''}';
  late final _cp = TextEditingController(text: '${widget.count?['cp'] ?? ''}'), _cu = TextEditingController(text: '${widget.count?['cu'] ?? ''}');

  /// ما غيّره المستخدم في قسم الجرد ويحتاج تطبيقاً على قائمة (cnFormApply).
  Map<String, dynamic>? get _cnChange {
    final k = widget.count;
    if (k == null || _cnList.isEmpty) return null;
    if (_cnList == '${k['list']}' && _cnGroup == '${k['group']}' && _cp.text.trim() == '${k['cp']}' && _cu.text.trim() == '${k['cu']}') return null;
    return {'list': _cnList, 'group': _cnGroup, 'counted': _counted, 'cp': _cp.text.trim(), 'cu': _cu.text.trim(), 'cp0': '${k['cp']}', 'cu0': '${k['cu']}'};
  }

  Widget _countSection() {
    final k = widget.count!;
    final lists = [for (final l in k['lists'] as List) l as Map];
    final groups = [for (final l in lists) if (l['id'] == _cnList) for (final g in l['groups'] as List) g as Map];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      const Text('الجرد', style: TextStyle(fontWeight: FontWeight.w800)),
      SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: const Text('المادة مجرودة'), value: _counted, onChanged: (v) async {
        if (await showDiwanConfirm(context, title: v ? 'تحويل المادة إلى «مجرودة»؟' : 'تحويل المادة إلى «غير مجرودة»؟', confirmLabel: 'متابعة') && mounted) setState(() => _counted = v);
      }),
      _drop('قائمة الجرد', _cnList, {'': 'غير مضافة لأي قائمة', for (final l in lists) '${l['id']}': '${l['name']}'}, (v) {
        _cnList = v;
        _cnGroup = '';
      }),
      if (_cnList.isNotEmpty) ...[
        const SizedBox(height: 10),
        _drop('مجموعة الجرد', _cnGroup, {'': 'بدون مجموعة', for (final g in groups) '${g['id']}': '${g['name']}'}, (v) => _cnGroup = v),
        const SizedBox(height: 10),
        _row([
          TextField(controller: _cp, inputFormatters: _digits, decoration: const InputDecoration(labelText: 'العدد المجرود (علب)', isDense: true)),
          if (k['retail'] == true) TextField(controller: _cu, inputFormatters: _digits, decoration: InputDecoration(labelText: 'العدد المجرود (${k['sub']})', isDense: true)) else const SizedBox(),
        ]),
      ],
    ]);
  }

  TextEditingController c(String k, [Object? init]) => _c.putIfAbsent(k, () {
        final v = init ?? p[k];
        return TextEditingController(text: v == null || (v is num && v == 0 && k != 'qty') ? '' : '$v');
      });

  int get sc => int.tryParse(c('subCount').text) ?? 0;

  /// حجم الجزء: المكتوب، وإلا المحسوب من العبوة ÷ عدد الأجزاء كالويب.
  String get subType => c('subType').text.trim().isNotEmpty ? c('subType').text.trim() : widget.act.partSize(c('meta').text, sc);

  Map<String, dynamic>? get preview => widget.act.price(mode, num.tryParse(c('costPrice').text) ?? 0, num.tryParse(c('markupPct').text) ?? 0, sc, num.tryParse(c('price').text) ?? 0);

  void _addCode() {
    final v = _code.text.trim();
    if (v.isEmpty) return;
    final dup = widget.act.byBarcode(v);
    if (dup != null && '${dup['id']}' != '${p['id']}') {
      setState(() => _err = 'هذا الباركود مسجّل للمادة: ${dup['name']}');
      return;
    }
    setState(() {
      if (!codes.contains(v)) codes.add(v);
      _code.clear();
      _err = '';
    });
  }

  void _save() {
    final name = c('name').text.trim();
    final cost = num.tryParse(c('costPrice').text) ?? 0;
    final mk = num.tryParse(c('markupPct').text);
    String err = '';
    if (name.isEmpty) err = 'يرجى إدخال اسم المادة.';
    if (err.isEmpty && widget.owner && mode == 'syndicate' && !(cost > 0)) err = 'التسعير حسب كتاب النقابة يحتاج سعر الشراء.';
    if (err.isEmpty && widget.owner && mode == 'percent' && (!(cost > 0) || mk == null)) err = 'التسعير بنسبة يحتاج سعر الشراء ونسبة الإضافة.';
    if (err.isEmpty && sc > 1 && subType.isEmpty) err = 'هذه المادة تُباع بالتجزئة: اكتب حجم الجزء.';
    if (_code.text.trim().isNotEmpty) _addCode();
    if (err.isEmpty && _err.isNotEmpty) err = _err;
    if (err.isNotEmpty) {
      setState(() => _err = err);
      return;
    }
    final pr = preview;
    final price = (pr?['price'] as num?) ?? num.tryParse(c('price').text) ?? 0;
    Navigator.pop(context, <String, dynamic>{
      'id': p['id'] ?? 0,
      'name': name,
      'brand': c('brand').text.trim(),
      'activeIngredient': c('activeIngredient').text.trim(),
      'department': dept,
      'category': cat,
      'extraDepartments': p['extraDepartments'] ?? const [],
      'extraCategories': p['extraCategories'] ?? const [],
      'form': form,
      'formOther': form == 'other' ? c('formOther').text.trim() : '',
      'details': c('details').text.trim(),
      'meta': c('meta').text.trim(),
      'keywords': c('keywords').text.trim(),
      'img': p['img'] ?? '',
      'qty': int.tryParse(c('qty').text) ?? 0,
      'loose': sc > 1 ? (int.tryParse(c('loose').text) ?? 0) : 0,
      'minQty': c('minQty').text.trim(),
      'pricing': mode,
      'costPrice': cost,
      'price': price,
      'markupPct': mk ?? '',
      'subCount': sc,
      'subType': sc > 1 ? subType : '',
      'subPrice': sc > 1 ? (num.tryParse(c('subPrice').text) ?? '') : '',
      'sellPri': p['sellPri'] ?? 'pack',
      'batches': [for (final b in batches) b.toMap()],
      'barcodes': codes,
      if (widget.count != null && _counted != (widget.count!['counted'] == true)) 'cnStatus': _counted,
      if (_cnChange != null) '_cn': _cnChange,
    });
  }

  Widget _field(String k, String label, {bool ltr = false, List<TextInputFormatter>? fmt, bool live = false, bool readOnly = false, String? hint}) => TextField(
        controller: c(k),
        readOnly: readOnly,
        textDirection: ltr ? TextDirection.ltr : null,
        inputFormatters: fmt,
        onChanged: live ? (_) => setState(() {}) : null,
        decoration: InputDecoration(labelText: label, hintText: hint, isDense: true),
      );

  Widget _drop(String label, String value, Map<String, String> items, void Function(String) on) => DropdownButtonFormField<String>(
        key: ValueKey('$label:$value:${items.length}'),
        initialValue: items.containsKey(value) ? value : (items.isEmpty ? null : items.keys.first),
        isExpanded: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
        onChanged: (v) => setState(() => on(v ?? '')),
      );

  Widget _row(List<Widget> w) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < w.length; i++) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: w[i])],
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final sub = [for (final x in (deptSubs[dept] as List? ?? const [])) '$x'];
    final catItems = {'': 'بلا تصنيف', for (final x in (sub.isEmpty ? cats : sub)) x: x, if (cat.isNotEmpty) cat: cat};
    final formItems = {'': 'غير محدد', for (final f in forms) if (f['id'] != 'other') '${f['id']}': '${f['t']}', 'other': 'Other'};
    final pr = preview;
    final auto = pr?['price'] != null;
    final left = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _row([_field('name', 'الاسم التجاري', ltr: true), _field('brand', 'الشركة', ltr: true)]),
      _row([_field('activeIngredient', 'المادة الفعالة', ltr: true), _field('meta', 'العبوة والتركيز', ltr: true)]),
      _row([
        _drop('القسم', dept, {for (final d in depts) d: d, if (dept.isNotEmpty) dept: dept}, (v) => dept = v),
        _drop('التصنيف', cat, catItems, (v) => cat = v),
      ]),
      _row([_drop('الشكل الدوائي', form, formItems, (v) => form = v), if (form == 'other') _field('formOther', 'اكتب الشكل') else _field('minQty', 'الحد الأدنى', fmt: _digits)]),
      if (form == 'other') _row([_field('minQty', 'الحد الأدنى', fmt: _digits), const SizedBox()]),
      _row([
        _field('qty', 'العلب', fmt: _digits),
        _field('subCount', 'أجزاء العلبة', fmt: _digits, live: true),
        if (sc > 1) TextField(controller: c('subType'), onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: 'حجم الجزء', hintText: widget.act.partSize(c('meta').text, sc), floatingLabelBehavior: FloatingLabelBehavior.always, isDense: true)) else const SizedBox(),
        if (sc > 1) _field('loose', 'أجزاء مفتوحة', fmt: _digits) else const SizedBox(),
      ]),
      _row([_field('details', 'التفاصيل'), _field('keywords', 'كلمات البحث')]),
      Row(children: [
        Expanded(child: TextField(controller: _code, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'إضافة باركود (امسح أو اكتب ثم Enter)', isDense: true), onSubmitted: (_) => _addCode())),
      ]),
      Wrap(spacing: 6, children: [for (final b in codes) InputChip(label: Text(b, textDirection: TextDirection.ltr), onDeleted: () => setState(() => codes.remove(b)))]),
    ]);
    final right = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _drop('طريقة التسعير', mode, const {'manual': 'تسعيرة وزارة الصحة (الملصق)', 'free': 'يدوي', 'syndicate': 'حسب كتاب النقابة', 'percent': 'بنسبة أدخلها أنا'}, (v) => mode = v),
      const SizedBox(height: 10),
      if (widget.owner) ...[_field('costPrice', 'سعر الشراء', fmt: _decimal, live: true), const SizedBox(height: 10)],
      if (widget.owner && mode == 'percent') ...[_field('markupPct', 'نسبة الإضافة %', fmt: _decimal, live: true), const SizedBox(height: 10)],
      if (_s(pr?['hint']).isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_s(pr!['hint']), style: TextStyle(color: context.cTextSub, fontSize: 12))),
      if (auto)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('سعر البيع: ${fmtNum(_n(pr!['price']))} د.ع', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)))
      else ...[_field('price', 'سعر البيع', fmt: _decimal, live: true), const SizedBox(height: 10)],
      if (sc > 1) ...[_field('subPrice', 'سعر الجزء', fmt: _decimal, hint: _n(pr?['subPrice']) > 0 ? 'المحسوب: ${fmtNum(_n(pr!['subPrice']))}' : null), const SizedBox(height: 10)],
      const Text('تواريخ النفاذ والدفعات', style: TextStyle(fontWeight: FontWeight.w800)),
      for (final b in batches)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Expanded(flex: 3, child: TextField(controller: b.e, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'سنة-شهر', hintText: '2027-05', isDense: true))),
            const SizedBox(width: 6),
            Expanded(flex: 2, child: TextField(controller: b.q, inputFormatters: _digits, decoration: const InputDecoration(labelText: 'علب', isDense: true))),
            if (sc > 1) ...[const SizedBox(width: 6), Expanded(flex: 2, child: TextField(controller: b.l, inputFormatters: _digits, decoration: const InputDecoration(labelText: 'أجزاء', isDense: true)))],
            IconButton(tooltip: 'حذف الدفعة', icon: const Icon(LucideIcons.x, size: 16), onPressed: () async {
              if (await showDiwanConfirm(context, title: 'حذف هذه الدفعة؟', confirmLabel: 'حذف', danger: true) && mounted) setState(() => batches.remove(b));
            }),
          ]),
        ),
      Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(onPressed: () => setState(() => batches.add(_Batch('', '', '', 0))), icon: const Icon(LucideIcons.plus, size: 16), label: const Text('إضافة دفعة'))),
      if (widget.count != null) _countSection(),
    ]);
    return AlertDialog(
      title: Text(p['id'] == null ? 'مادة جديدة' : 'تعديل بيانات المادة'),
      content: SizedBox(
        width: 940,
        child: SingleChildScrollView(child: Padding(padding: const EdgeInsets.only(top: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 3, child: left), const SizedBox(width: 18), Expanded(flex: 2, child: right)]))),
      ),
      actions: [
        if (_err.isNotEmpty) Text(_err, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w700)),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(140, 44)), onPressed: _save, child: const Text('حفظ')),
      ],
    );
  }
}

class _Batch {
  _Batch(String e, String q, String l, this.pr)
      : e = TextEditingController(text: e),
        q = TextEditingController(text: q),
        l = TextEditingController(text: l);
  factory _Batch.from(Map m) => _Batch('${m['e'] ?? ''}', _n(m['q']) > 0 ? '${m['q']}' : '', _n(m['l']) > 0 ? '${m['l']}' : '', _n(m['pr']));
  final TextEditingController e, q, l;
  final num pr;
  Map<String, dynamic> toMap() => {'e': e.text.trim(), 'q': int.tryParse(q.text) ?? 0, 'l': int.tryParse(l.text) ?? 0, 'pr': pr};
}

/// الأقسام والتصنيفات: إضافة، تعديل اسم، نقل تصنيف، تحميل الأقسام الجاهزة.
class TaxonomyDialog extends StatefulWidget {
  const TaxonomyDialog({super.key, required this.act});
  final RegistryActions act;
  @override
  State<TaxonomyDialog> createState() => _TaxonomyDialogState();
}

class _TaxonomyDialogState extends State<TaxonomyDialog> {
  String _dept = '';

  Future<void> _do(Map<String, dynamic> a, {String? name}) async {
    await widget.act.taxonomy(a, name: name);
    if (mounted) setState(() {});
  }

  Future<void> _addDept() async {
    final v = await askTextDialog(context, 'قسم جديد');
    if (v != null && v.isNotEmpty) await _do({'kind': 'addDept', 'name': v});
  }

  Future<void> _addCat() async {
    final v = await askTextDialog(context, 'تصنيف جديد');
    if (v != null && v.isNotEmpty) await _do({'kind': 'addCat', 'name': v, 'dept': _dept});
  }

  Future<void> _rename(String kind, String old) async {
    final v = await askTextDialog(context, 'تعديل الاسم', initial: old);
    if (v == null || v.isEmpty || v == old) return;
    await _do({'kind': kind, 'old': old}, name: v);
  }

  Future<void> _move(String cat, List<String> depts) async {
    final d = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(title: Text('نقل «$cat» إلى قسم'), children: [
        for (final x in ['', ...depts]) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, x), child: Text(x.isEmpty ? 'بدون قسم' : x)),
      ]),
    );
    if (d != null) await _do({'kind': 'moveCat', 'old': cat, 'dept': d});
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.act.form(0);
    if (f == null) return const SizedBox.shrink();
    final depts = [for (final d in f['departments'] as List) '$d'];
    final deptSubs = (f['deptSubs'] as Map?) ?? const {};
    final linked = <String>{for (final l in deptSubs.values) for (final x in (l as List)) '$x'};
    if (_dept.isEmpty || !depts.contains(_dept)) _dept = depts.isEmpty ? '' : depts.first;
    final cats = [for (final x in (deptSubs[_dept] as List? ?? const [])) '$x'];
    final loose = [for (final x in f['subCategories'] as List) if (!linked.contains('$x')) '$x'];
    Widget catTile(String x) => ListTile(
          dense: true,
          title: Text(x),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: 'تعديل الاسم', icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () => _rename('renameCat', x)),
            IconButton(tooltip: 'نقل إلى قسم', icon: const Icon(LucideIcons.folderInput, size: 16), onPressed: () => _move(x, depts)),
          ]),
        );
    return AlertDialog(
      title: const Text('الأقسام والتصنيفات'),
      content: SizedBox(
        width: 720,
        height: 460,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: ListView(children: [
              for (final d in depts)
                ListTile(
                  dense: true,
                  selected: d == _dept,
                  title: Text(d),
                  onTap: () => setState(() => _dept = d),
                  trailing: IconButton(tooltip: 'تعديل الاسم', icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () => _rename('renameDept', d)),
                ),
            ]),
          ),
          const VerticalDivider(),
          Expanded(
            child: ListView(children: [
              for (final x in cats) catTile(x),
              if (loose.isNotEmpty) const Padding(padding: EdgeInsets.all(10), child: Text('تصنيفات بلا قسم', style: TextStyle(fontWeight: FontWeight.w800))),
              for (final x in loose) catTile(x),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton.icon(onPressed: _addDept, icon: const Icon(LucideIcons.plus, size: 16), label: const Text('قسم')),
        TextButton.icon(onPressed: _addCat, icon: const Icon(LucideIcons.plus, size: 16), label: const Text('تصنيف')),
        TextButton(onPressed: () => _do({'kind': 'seed'}), child: const Text('تحميل الأقسام الجاهزة')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
      ],
    );
  }
}
