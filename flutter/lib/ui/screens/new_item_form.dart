// Adding an item: one full screen, saving needs a connection
// (ui/stock_changes.dart saveNewItem). Returns the id of the item to open.
part of 'stock_forms.dart';

const openingNote = 'الكمية الافتتاحية تُسجَّل جرداً لا شراءً.\nلا تُدخلها مرة ثانية في «الوارد».';
const noCostNote = 'لا خصم من البائعين على هذه المادة\nحتى تُدخَل كلفتها من الموقع.';

const _sellPriorities = [('pack', 'العبوة أولاً'), ('part', 'الجزء أولاً'), ('packOnly', 'العبوة فقط'), ('partOnly', 'الجزء فقط')];

/// «إضافة صنف» from the stock screen: the item card opens once it is there.
Future<void> openNewItem(BuildContext context) async {
  final id = await Navigator.push<int>(context, MaterialPageRoute<int>(builder: (_) => const NewItemScreen()));
  if (id != null && context.mounted && AppScope.read(context).product('$id') != null) showItemSheet(context, '$id');
}

/// A box that opens a list: the chosen label, or [hint].
class _Choice extends StatelessWidget {
  const _Choice({super.key, required this.title, required this.value, required this.options, required this.onPicked, this.hint = 'اختر'});
  final String title, value, hint;
  final List<(String, String)> options;
  final ValueChanged<String> onPicked;

  @override
  Widget build(BuildContext context) {
    final label = options.where((o) => o.$1 == value).firstOrNull?.$2 ?? hint;
    return _labelled(
      title,
      ChoiceBox(label, height: 48, onTap: () async {
        FocusScope.of(context).unfocus();
        final picked = await dropList(context, options, value, 'pick');
        if (picked != null) onPicked(picked.$1);
      }),
    );
  }
}

class NewItemScreen extends StatefulWidget {
  const NewItemScreen({super.key, this.barcode, this.name = '', this.brand = '', this.fromPurchase = false});

  /// The scanned code it starts with.
  final String? barcode;

  /// The name and company typed in «وارد جديد» (puCreateProduct, ptNew).
  final String name, brand;

  /// Opened from «وارد جديد»: the quantity comes from the list itself.
  final bool fromPurchase;
  @override
  State<NewItemScreen> createState() => _NewState();
}

class _NewState extends State<NewItemScreen> {
  /// This form's item id: one per form, so that it is never added twice.
  late final int _id;
  final _name = TextEditingController(), _brand = TextEditingController(), _active = TextEditingController(), _meta = TextEditingController(),
      _price = TextEditingController(), _min = TextEditingController(), _count = TextEditingController(), _size = TextEditingController(),
      _part = TextEditingController(), _code = TextEditingController();
  String _dept = '', _cat = '', _form = '', _pricing = 'manual', _priority = 'pack';
  late final List<String> _codes = [if (cleanBarcode(widget.barcode).isNotEmpty) cleanBarcode(widget.barcode)];
  final List<_Row> _rows = [_Row('', 0, 0, 0)];
  bool _saving = false, _sizeTyped = false;
  final _qk = QuickEntry();

  /// qkApply on what is typed so far.
  void _quickFill() {
    final x = _qk.apply(AppScope.read(context), name: _name.text, meta: _meta.text, brand: _brand.text, active: _active.text, isNew: true);
    setState(() {
      if (x.form != null) _form = x.form!;
      if (x.department != null) {
        _dept = x.department!;
        if (!subsFor(AppScope.read(context).engine.settings, _dept).contains(_cat)) _cat = '';
      }
      if (x.category != null) _cat = x.category!;
      if (x.active != null) _active.text = x.active!;
      if (x.brand != null) _brand.text = x.brand!;
    });
  }

  @override
  void initState() {
    super.initState();
    _id = AppScope.read(context).outbox.serverNow.millisecondsSinceEpoch;
    _name.text = widget.name;
    _brand.text = widget.brand;
    _qk.userBrand = widget.brand.isNotEmpty;
    AppScope.read(context).pref('qk').then((v) {
      if (!mounted) return;
      _qk.config = quickConfig(v);
      _quickFill();
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _brand, _active, _meta, _price, _min, _count, _size, _part, _code]) {
      c.dispose();
    }
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  int get _parts {
    final n = wholeNumber(_count.text) ?? 0;
    return n > 1 ? n : 0;
  }

  bool get _dirty =>
      [_name, _brand, _active, _meta, _price, _min, _count].any((c) => c.text.trim().isNotEmpty) || _rows.any((r) => _positive(r.packs.text) > 0 || r.exp.isNotEmpty);

  /// The part size follows the package and the number of parts until typed.
  void _autoSize() {
    if (!_sizeTyped) _size.text = partSizeCalc(_meta.text, _parts);
    setState(() {});
  }

  void _addCode(String code) {
    final c = cleanBarcode(code);
    if (c.isEmpty) return;
    setState(() {
      if (!_codes.contains(c)) _codes.add(c);
      _code.clear();
    });
  }

  Future<void> _scan() async {
    final code = await scanCode(context);
    if (code != null && mounted) _addCode(code);
  }

  /// The dosage forms: automatic, none, the list, and the ones added as text.
  List<(String, String)> _forms(AppState s) => [
        ('', 'تلقائي (حسب الاسم والعبوة)'),
        ('none', 'بدون شكل دوائي'),
        ...s.forms.choices(),
      ];

  Future<bool> _leave(BuildContext context) async =>
      !_dirty || await appConfirm(context, title: 'تجاهل المادة الجديدة؟', text: 'لم تُحفظ بعد، وسيضيع ما أُدخل.', confirm: 'تجاهل', cancel: 'متابعة الإدخال');

  Future<void> _open(int id) async {
    if (await _leave(context) && mounted) Navigator.pop(context, id);
  }

  Json _item(AppState s) {
    _addCode(_code.text);
    final form = s.forms.read(_form);
    return {
      'name': _name.text.trim(),
      'brand': _brand.text.trim(),
      'department': _dept,
      'category': _cat,
      'form': form.form,
      'formOther': form.other,
      'active': _active.text.trim(),
      'meta': _meta.text.trim(),
      'price': wholeNumber(_price.text) ?? 0,
      'pricing': _pricing,
      'subCount': _parts,
      'subType': _parts > 0 ? _size.text.trim() : '',
      'subPrice': _parts > 0 ? _positive(_part.text) : 0,
      'sellPri': _priority,
      'barcodes': List.of(_codes),
      'minQty': wholeNumber(_min.text),
      'rows': [
        for (final r in _rows) {'e': r.exp, 'q': _positive(r.packs.text), 'l': _parts > 0 ? _positive(r.parts.text) : 0, 'pr': _positive(r.price.text)}
      ],
    };
  }

  Future<void> _submit() async {
    if (_saving) return;
    final s = AppScope.read(context);
    Future<void> bad(String text) => appNotice(context, title: 'بيانات ناقصة', text: text);
    final numbers = [_price, _min, _count, _part, for (final r in _rows) ...[r.packs, r.parts, r.price]];
    if (numbers.any((c) => (wholeNumber(c.text) ?? 0) < 0)) return bad('اكتب الأعداد صحيحة بلا إشارة ولا كسور.');
    if (_name.text.trim().isEmpty) return bad('اكتب اسم المادة.');
    if (_dept.isEmpty) return bad('اختر القسم.');
    if (_cat.isEmpty) return bad('اختر التصنيف.');
    if ((wholeNumber(_price.text) ?? 0) <= 0) return bad('اكتب سعر البيع عدداً صحيحاً أكبر من صفر.');
    if (_parts > 0 && _size.text.trim().isEmpty) return bad('اكتب حجم الجزء (مثل 8).');
    setState(() => _saving = true);
    try {
      final like = similarNames(_name.text, s.products);
      final waiting = similarNames(_name.text, [for (final o in s.outbox.ops) if (o.isNew) {'name': o.data['name']}]);
      if (like.isNotEmpty || waiting.isNotEmpty) {
        final names = [for (final p in like) str(p['name']), for (final p in waiting) '${str(p['name'])} (تنتظر الإرسال)'].join('\n');
        if (!await appConfirm(context, title: 'مادة مشابهة موجودة', text: '$names\nهل هي مادة مختلفة فعلاً؟', confirm: 'أضفها')) return;
        if (!mounted) return;
      }
      FocusScope.of(context).unfocus();
      final done = await s.busy(() => s.saveNewItem(id: _id, item: _item(s)));
      if (!mounted) return;
      if (!done.sent) {
        appToast(context, 'حُفظت على الهاتف وتنتظر الإرسال');
        Navigator.pop(context);
        return;
      }
      if (s.isOwner) await appNotice(context, title: 'أُضيفت المادة', text: noCostNote);
      if (mounted) Navigator.pop(context, done.id);
    } on Refused catch (e) {
      if (mounted) await appNotice(context, title: e.title, text: e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _text(String label, TextEditingController c, String key, {bool ltr = true, String hint = '', VoidCallback? onChanged}) =>
      _labelled(label, AppField(key: Key(key), controller: c, hint: hint, ltr: ltr, onChanged: (_) => (onChanged ?? () => setState(() {}))()));

  Widget _pair(Widget a, Widget b) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    void changed() => setState(() {});
    final depts = deptList(s.engine.settings, s.products);
    final cats = subsFor(s.engine.settings, _dept);
    final like = similarNames(_name.text, s.products);
    final parts = _parts;
    final price = wholeNumber(_price.text) ?? 0;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (popped, _) async {
        if (popped || _saving) return;
        final navigator = Navigator.of(context);
        if (await _leave(context) && mounted) navigator.pop();
      },
      child: _Form(title: 'إضافة صنف', p: null, onSave: _submit, saving: _saving, children: [
        _text('اسم المادة', _name, 'new-name', onChanged: _quickFill),
        for (final p in like)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Expanded(child: Text('مشابهة: \u2066${str(p['name'])}\u2069', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, FontWeight.w800, const Color(0xFFB91C1C)))),
              const SizedBox(width: 8),
              ChoiceBox('افتحها', key: Key('new-open-${p['id']}'), onTap: () => _open(intOf(p['id']))),
            ]),
          ),
        _pair(
          _text('الشركة', _brand, 'new-brand', hint: genericBrand, onChanged: () {
            _qk.userBrand = true;
            _quickFill();
          }),
          _Choice(key: const Key('new-form'), title: 'الشكل الدوائي', value: _form, options: _forms(s), onPicked: (v) => setState(() {
                _qk.userForm = true;
                _form = v;
              })),
        ),
        _pair(
          _Choice(
              key: const Key('new-dept'),
              title: 'القسم',
              value: _dept,
              options: [for (final d in depts) (d, d)],
              onPicked: (v) => setState(() {
                    _qk.userDepartment = true;
                    _dept = v;
                    if (!subsFor(s.engine.settings, v).contains(_cat)) _cat = '';
                  })),
          _Choice(key: const Key('new-cat'), title: 'التصنيف', value: _cat, options: [for (final c in cats) (c, c)], onPicked: (v) => setState(() {
                _qk.userDepartment = true;
                _cat = v;
              })),
        ),
        const SizedBox(height: 10),
        _text('المادة الفعالة', _active, 'new-active', onChanged: () => setState(() => _qk.userActive = true)),
        _pair(_text('العبوة', _meta, 'new-meta', onChanged: () {
          _autoSize();
          _quickFill();
        }), _number('سعر البيع (د.ع)', _price, changed, 'new-price')),
        _pair(
          _Choice(key: const Key('new-pricing'), title: 'نوع التسعير', value: _pricing, options: const [('manual', 'سعر اللاصق'), ('free', 'تسعير حر')], onPicked: (v) => setState(() => _pricing = v)),
          _number('حد التنبيه', _min, changed, 'new-min', hint: 'الحد العام'),
        ),
        _pair(_number('أجزاء العبوة', _count, _autoSize, 'new-parts'), _text('حجم الجزء', _size, 'new-size', onChanged: () => setState(() => _sizeTyped = _size.text.isNotEmpty))),
        if (parts > 0)
          _pair(
            _number('سعر الجزء', _part, changed, 'new-part-price', hint: price > 0 ? jsStr(subPriceCalc(price, parts)) : ''),
            _Choice(key: const Key('new-priority'), title: 'أولوية البيع', value: _priority, options: _sellPriorities, onPicked: (v) => setState(() => _priority = v)),
          ),
        const SizedBox(height: 10),
        _labelled(
          'الباركود',
          Row(children: [
            Expanded(child: AppField(key: const Key('new-code'), controller: _code, hint: 'امسح أو اكتب', ltr: true, onSubmitted: _addCode, onChanged: (_) => changed())),
            const SizedBox(width: 8),
            SizedBox(width: 90, child: AppButton('مسح', key: const Key('new-scan'), onTap: _scan)),
          ]),
        ),
        for (final c in _codes)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Expanded(child: Text('\u2066$c\u2069', maxLines: 1, style: ts(13.5, FontWeight.w800, navy))),
              RoundButton('lu_trash', label: 'حذف الباركود', color: danger, onTap: () async {
                if (await appConfirm(context, title: 'حذف الباركود؟', text: c, confirm: 'حذف') && mounted) setState(() => _codes.remove(c));
              }),
            ]),
          ),
        const SizedBox(height: 10),
        QuickBox(entry: _qk),
        const SizedBox(height: 14),
        Text('الكمية الافتتاحية', style: ts(15, FontWeight.w800, navy)),
        _note(openingNote, key: const Key('new-opening-note')),
        for (final (i, r) in _rows.indexed)
          Container(
            key: ObjectKey(r),
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: _MonthButton(r.exp, (e) => setState(() => r.exp = e), key: Key('new-month-$i'))),
                if (_rows.length > 1) ...[
                  const SizedBox(width: 8),
                  RoundButton('lu_trash', key: Key('new-delete-$i'), label: 'حذف الدفعة', size: 48, color: danger, onTap: () async {
                    if (!await appConfirm(context, title: 'حذف الدفعة؟', text: 'تُحذف دفعة «${monthLabel(r.exp)}».', confirm: 'حذف') || !mounted) return;
                    setState(() => _rows.remove(r));
                    WidgetsBinding.instance.addPostFrameCallback((_) => r.dispose());
                  }),
                ],
              ]),
              const SizedBox(height: 8),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: _number('عبوات', r.packs, changed, 'new-packs-$i')),
                if (parts > 0) ...[const SizedBox(width: 8), Expanded(child: _number('أجزاء', r.parts, changed, 'new-loose-$i'))],
                const SizedBox(width: 8),
                Expanded(child: _number('سعر الدفعة', r.price, changed, 'new-batch-price-$i', hint: 'سعر المادة')),
              ]),
              if (pastMonth(r.exp, s.today)) _note(oldMonthNote),
            ]),
          ),
        const SizedBox(height: 8),
        AppButton('إضافة دفعة', key: const Key('new-row'), color: soft, textColor: navy, onTap: () => setState(() => _rows.add(_Row('', 0, 0, 0)))),
        _note(noCostNote, key: const Key('new-cost-note')),
      ]),
    );
  }
}
