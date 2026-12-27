// Small widgets of the sale screen.
part of 'sale.dart';

/// .setup-sw: 52x32, the knob at the start when off.
class _Switch extends StatelessWidget {
  const _Switch({super.key, required this.on, required this.onTap});
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        toggled: on,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 52,
            height: 32,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: on ? const Color(0xFF0B7A5A) : wControl, borderRadius: BorderRadius.circular(999)),
            alignment: on ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [cssShadow(const Color(0x59000000), 0, 1, 3)]),
              child: on ? const Center(child: WebIc('lu_check', size: 14, color: Color(0xFF0B7A5A))) : null,
            ),
          ),
        ),
      );
}

/// border: 1px dashed, radius 10.
class _Dashed extends CustomPainter {
  const _Dashed({this.color = const Color(0xFF94A3B8)});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color;
    final path = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(.5), const Radius.circular(10)));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 6) {
        canvas.drawPath(m.extractPath(d, d + 3), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => false;
}

/// The eye button: the receipt picture, nothing to press but «إغلاق».
/// What a date field of the browser shows.
String webDate(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : '${d.month}/${d.day}/${d.year}';
}

class _Peek extends StatefulWidget {
  const _Peek({required this.load, required this.share, required this.a4, required this.width});
  final Future<List<ui.Image>> Function() load;
  final Future<void> Function() share;
  final bool a4;
  final int width;

  @override
  State<_Peek> createState() => _PeekState();
}

class _PeekState extends State<_Peek> {
  List<ui.Image>? _pages;
  bool _failed = false, _sharing = false;

  @override
  void initState() {
    super.initState();
    widget.load().then((p) {
      if (mounted) setState(() => _pages = p);
    }, onError: (Object _) {
      if (mounted) setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    for (final p in _pages ?? const <ui.Image>[]) {
      p.dispose();
    }
    super.dispose();
  }

  Future<void> _share() async {
    if (_sharing || _pages == null) return;
    _sharing = true;
    try {
      await widget.share();
    } catch (e) {
      if (mounted) webToast(context, 'تعذّر إنشاء ملف PDF', ms: 2500);
    } finally {
      _sharing = false;
    }
  }

  /// .pv-b
  Widget _button(String label, VoidCallback onTap, {String? icon, Key? key}) => Box(
        key: key,
        height: 48,
        color: Colors.white,
        radius: 12,
        border: wNavy,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        onTap: onTap,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[WebIc(icon, size: 20, color: wNavy), const SizedBox(width: 8)],
          Text(label, maxLines: 1, style: css(14, FontWeight.w700, wNavy)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final mm = widget.width == 576 ? '80' : '58';
    return Scaffold(
      backgroundColor: const Color(0xFFF2F4F8),
      body: Column(children: [
        Container(
          color: wNavy,
          padding: EdgeInsets.fromLTRB(16, pad.top, 16, 0),
          child: SizedBox(
            height: 48,
            child: Row(children: [
              Expanded(child: Text('معاينة الفاتورة', maxLines: 1, overflow: TextOverflow.ellipsis, style: css(16, FontWeight.w700, Colors.white))),
              Box(key: const Key('peek-x'), width: 48, height: 48, label: 'رجوع', onTap: () => Navigator.pop(context), child: const WebIc('lu_x', size: 22, color: Colors.white)),
            ]),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: _failed
                ? Text('تعذّر تجهيز المعاينة', textAlign: TextAlign.center, style: css(14, FontWeight.w700, wRed))
                : _pages == null
                    ? Padding(padding: const EdgeInsets.all(24), child: Text('جاري التجهيز', textAlign: TextAlign.center, style: css(14, FontWeight.w700, wMute)))
                    : Column(children: [
                        for (final (i, p) in _pages!.indexed) ...[
                          if (i > 0) const SizedBox(height: 16),
                          Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 380),
                              child: Container(
                                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), boxShadow: [cssShadow(const Color(0x1A0F1C38), 0, 6, 18)]),
                                child: AspectRatio(aspectRatio: p.width / p.height, child: RawImage(image: p, fit: BoxFit.contain, filterQuality: FilterQuality.medium)),
                              ),
                            ),
                          ),
                          if (!widget.a4) ...[
                            const SizedBox(height: 8),
                            Text('الورق $mm ملم · منطقة الطباعة ${widget.width ~/ 8} ملم', textAlign: TextAlign.center, style: css(12, FontWeight.w700, const Color(0xFF5B6B82))),
                          ],
                        ],
                      ]),
          ),
        ),
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + pad.bottom),
          child: Row(children: [
            Expanded(child: _button('PDF (حفظ ومشاركة)', _share, icon: 'lu_file_text', key: const Key('peek-pdf'))),
            const SizedBox(width: 8),
            _button('رجوع', () => Navigator.pop(context), key: const Key('peek-back')),
          ]),
        ),
      ]),
    );
  }
}

/// «بيانات الفاتورة»: the web shows it as a full page.
class _InfoPage extends StatefulWidget {
  const _InfoPage({required this.actions, required this.needCustomer, required this.today, required this.bill, required this.names, required this.company, required this.customer, required this.doctor, required this.notes, this.edit = false, this.requireName = false});
  final bool edit;
  /// A credit sale: no going on with an empty name, prefilled or not.
  final bool requireName;
  final List<Widget> actions;
  final bool needCustomer;
  final DateTime today;
  final Bill bill;
  final Map<String, List<String>> names;
  final TextEditingController company, customer, doctor, notes;

  @override
  State<_InfoPage> createState() => _InfoPageState();
}

class _InfoPageState extends State<_InfoPage> {
  String? _error;
  late String _date = widget.bill.date.isEmpty ? dateIso(widget.today) : widget.bill.date;
  final _focus = <TextEditingController, FocusNode>{};
  // typed here, and copied out only by «متابعة» (web p2AskInfo)
  late final _to = TextEditingController(text: widget.company.text), _name = TextEditingController(text: widget.customer.text);
  late final _doc = TextEditingController(text: widget.doctor.text), _note = TextEditingController(text: widget.notes.text);

  @override
  void dispose() {
    for (final c in [_to, _name, _doc, _note]) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final d = await showDatePicker(context: context, initialDate: DateTime.parse(_date), firstDate: DateTime(2020), lastDate: DateTime(widget.today.year + 1, 12, 31), helpText: 'التاريخ', cancelText: 'إلغاء', confirmText: 'تعيين',
        builder: (c, child) => Localizations.override(context: c, locale: const Locale('ar'), delegates: GlobalMaterialLocalizations.delegates, child: child!));
    if (d == null || !mounted) return;
    setState(() => _date = dateIso(d));
  }

  void _confirm() {
    if ((widget.needCustomer || widget.requireName) && _name.text.trim().isEmpty) {
      setState(() => _error = 'اسم الزبون مطلوب للبيع الآجل');
      return;
    }
    widget.company.text = _to.text;
    widget.customer.text = _name.text;
    widget.doctor.text = _doc.text;
    widget.notes.text = _note.text;
    _keepDate();
    Navigator.pop(context, true);
  }

  void _keepDate() => widget.bill.date = _date == dateIso(widget.today) ? '' : _date;

  Widget _field(String label, Key key, TextEditingController c, {String hint = 'اختياري', int lines = 1, bool focus = false, List<String> names = const []}) {
    OutlineInputBorder b(Color color) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: color, width: 2));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(label, style: css(13.12, FontWeight.w800, wLabel, 22.96)),
        const SizedBox(height: 4),
        // names typed before on this phone, like the web's list under the field
        RawAutocomplete<String>(
          textEditingController: c,
          focusNode: _focus.putIfAbsent(c, FocusNode.new),
          optionsBuilder: (v) => names.where((n) => n != v.text && n.contains(v.text.trim())).take(6),
          fieldViewBuilder: (context, controller, node, submit) => SizedBox(
          height: lines == 1 ? 48 : 62,
          child: TextField(
            key: key,
            controller: c,
            autofocus: focus,
            focusNode: node,
            expands: true,
            maxLines: null,
            minLines: null,
            textAlignVertical: TextAlignVertical.center,
            style: css(16, FontWeight.w400, Colors.black),
            contextMenuBuilder: arabicMenu,
            decoration: InputDecoration(
              hintText: hint.isEmpty ? null : hint,
              hintStyle: css(16, FontWeight.w400, const Color(0xFF757575)),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              enabledBorder: b(wControl),
              focusedBorder: b(wNavy),
            ),
          ),
        ),
          optionsViewBuilder: (context, pick, options) => Align(
            alignment: Alignment.topRight,
            child: Material(
              elevation: 4,
              color: Colors.white,
              child: SizedBox(
                width: MediaQuery.sizeOf(context).width - 32,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final n in options) InkWell(onTap: () => pick(n), child: Padding(padding: const EdgeInsets.all(12), child: Text(n, maxLines: 1, style: css(16, FontWeight.w400, Colors.black)))),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, Key key) =>
        Expanded(child: Box(key: key, height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    const ghost = Color(0xFFEEF1F6);
    final d = DateTime.parse(_date);
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(
          title: widget.needCustomer ? 'بيانات الزبون (بيع آجل)' : 'بيانات الفاتورة',
          actions: widget.actions,
          onClose: () => Navigator.pop(context, false),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 22, 16, 14), children: [
            _field('إلى شركة', const Key('info-company'), _to, names: widget.names['to'] ?? const []),
            _field('اسم الزبون', const Key('info-customer'), _name, hint: widget.needCustomer ? 'مطلوب للبيع الآجل' : 'اختياري', focus: true, names: widget.names['customer'] ?? const []),
            _field('اسم الطبيب المعالج', const Key('info-doctor'), _doc, names: widget.names['doctor'] ?? const []),
            if (!widget.edit) ...[
            Text('التاريخ', style: css(13.12, FontWeight.w800, wLabel, 22.96)),
            const SizedBox(height: 4),
            GestureDetector(
              key: const Key('info-date'),
              onTap: _pickDate,
              child: Container(
              height: 48,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: wControl, width: 2)),
              child: Row(textDirection: TextDirection.ltr, children: [
                Text('${d.month}/${d.day}/${d.year}', textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, Colors.black)),
                const Spacer(),
                // the mark the browser draws in a date field
                SvgPicture.string(_calendarSvg, width: 16, height: 16),
              ]),
            )),
            ],
            _field('ملاحظات', const Key('info-notes'), _note, hint: '', lines: 2),
            if (_error != null) Text(_error!, textAlign: TextAlign.center, style: css(14, FontWeight.w700, wRed)),
          ]),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(14, 10, 14, 10 + MediaQuery.paddingOf(context).bottom),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: wLine))),
          child: Row(children: [
            action('متابعة', wPop, Colors.white, _confirm, const Key('info-ok')),
            const SizedBox(width: 8),
            if (!widget.needCustomer) ...[action('تخطي', ghost, wSec, () {
              Navigator.pop(context, true);
            }, const Key('info-skip')), const SizedBox(width: 8)],
            action('إلغاء', ghost, wSec, () => Navigator.pop(context, false), const Key('info-cancel')),
          ]),
        ),
      ]),
    );
  }
}

/// The two shadows (0 -12px 36px, a quarter of navy) thrown up by sheets that
/// wait just below the screen.
class _BottomShade extends CustomPainter {
  const _BottomShade();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final p = Paint()
      ..color = const Color(0x400A1428)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
    for (var i = 0; i < 2; i++) {
      canvas.drawRect(Rect.fromLTRB(-40, size.height - 12, size.width + 40, size.height + 80), p);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BottomShade old) => false;
}

const _calendarSvg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" fill="none" stroke="#000" stroke-width="1.6"><path d="M2 3h12v11.5H2z"/><path d="M2 6h12" stroke-width="2.4"/><path d="M5 1v3M11 1v3"/></svg>';

/// What the batch window decided.
class _Split {
  const _Split(this.unit, this.rows, this.price, {this.next = false, this.switchTo});
  final String unit;
  final List<({String e, num pr, num n})> rows;
  final num price;

  /// «إضافة ومسح التالي».
  final bool next;

  /// «يوجد بديل ينتهي أبكر» accepted: open the window for that item instead.
  final int? switchTo;
}

class _Row {
  _Row(this.e, this.pr, this.n);
  String e;
  num pr;
  int n;
}

/// sellpop.js: the count, the batches it comes from, the price.
class _BatchWindow extends StatefulWidget {
  const _BatchWindow({required this.cart, required this.p, required this.unit, required this.lines, this.add = false, this.opened});
  final Cart cart;
  final Json p;
  final String unit;
  final List<BillLine> lines;

  /// Adding an item with no price (web spOpen without edit).
  final bool add;

  /// Called once the window shows: its result closes it with another item.
  final Future<int?> Function()? opened;

  @override
  State<_BatchWindow> createState() => _BatchWindowState();
}

class _BatchWindowState extends State<_BatchWindow> {
  late String _unit = widget.unit;
  late List<_Row> _rows = [for (final l in widget.lines) _Row(l.exp, l.bpr, l.qty.round())];
  int _short = 0;
  late final _price = TextEditingController(text: _startPrice());
  String? _note;

  @override
  void initState() {
    super.initState();
    if (!widget.add) return;
    _auto(1);
    final opened = widget.opened;
    if (opened == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final other = await opened();
      if (other != null && mounted) Navigator.pop(context, _Split(_unit, const [], 0, switchTo: other));
    });
  }

  String _startPrice() {
    final base = widget.lines.where((l) => !(l.bpr > 0)).firstOrNull;
    return jsStr(base?.price ?? (_unit == 'part' ? subPriceOf(widget.p) : tidy(floatOf(widget.p['price']))));
  }

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  SaleEnv get _env => widget.cart.env;
  List<UnitBatch> get _sim => saleSim(widget.cart.bill, _env, widget.p, _unit, editing: true);
  int _avail(UnitBatch b) => _unit == 'part' ? b.u : b.u ~/ btSc(widget.p);
  int get _total => _rows.fold(0, (s, r) => s + r.n) + _short;
  num _rowPrice(_Row r) => r.pr > 0 ? (_unit == 'part' ? btPartPrice(widget.p, r.pr) : tidy(r.pr)) : floatOf(_price.text);

  /// The count spread over the batches, nearest first.
  void _auto(int qty) {
    final out = billAllocate(_sim, widget.p, _unit, max(1, qty), _env.today);
    _rows = [for (final a in out) if (!a.over) _Row(a.e, a.pr, a.n.round())];
    _short = out.where((a) => a.over).fold(0, (s, a) => s + a.n.round());
    _note = null;
    if (_short > 0 && sgBlock(widget.p, _env)) {
      beep(Beep.block);
      _note = 'المتوفر ${stockLabel(widget.p)} فقط، لا يمكن إضافة المزيد (نقص ${money(_short)})';
      _short = 0;
    }
  }

  void _setRow(_Row r, int n) {
    final b = _sim.where((x) => x.e == r.e && x.pr == r.pr).firstOrNull;
    r.n = max(0, min(n, b == null ? 0 : _avail(b)));
    _short = 0;
  }

  void _save([bool next = false]) {
    setState(_flush);
    final needs = _rows.any((r) => r.n > 0 && !billExpired(r.e, _env.today) && !(r.pr > 0)) || _short > 0;
    if (needs && !(floatOf(_price.text) > 0)) return setState(() => _note = 'أدخل سعر المادة أولاً');
    final rows = [for (final r in _rows) if (r.n > 0 && !billExpired(r.e, _env.today)) (e: r.e, pr: r.pr, n: r.n as num), if (_short > 0) (e: '', pr: 0 as num, n: _short as num)];
    if (rows.isEmpty) return setState(() => _note = 'حدد العدد أولاً');
    Navigator.pop(context, _Split(_unit, rows, floatOf(_price.text), next: next));
  }

  Widget _square(String t, String label, double w, VoidCallback onTap, {Key? key}) =>
      Box(key: key, width: w, height: 48, color: Colors.white, radius: 10, border: wSoftLine, label: label, onTap: onTap, child: Text(t, style: css(19.2, FontWeight.w800, Colors.black)));

  /// What was typed in a count field and not applied yet. The web applies it
  /// on leaving the field, so every action here applies it first.
  final _pending = <String, VoidCallback>{};
  void _flush() {
    if (_pending.isEmpty) return;
    final all = _pending.values.toList();
    _pending.clear();
    for (final f in all) {
      f();
    }
  }

  void _act(VoidCallback f) => setState(() {
        _flush();
        f();
      });

  Widget _input(TextEditingController? c, String value, double w, ValueChanged<String> onDone, {Key? key, double size = 16, Color line = wControl, bool focus = false}) {
    final id = '${key ?? w}';
    final field = TextFormField(
      key: c == null ? ValueKey('$id-$value') : key,
      controller: c,
      initialValue: c == null ? value : null,
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      keyboardType: TextInputType.number,
      autofocus: focus,
      style: css(size, FontWeight.w400, Colors.black),
      contextMenuBuilder: arabicMenu,
      onFieldSubmitted: c == null ? (_) => setState(_flush) : onDone,
      onChanged: c == null ? (v) => _pending[id] = () => onDone(v) : onDone,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: wNavy)),
      ),
    );
    return SizedBox(
      key: c == null ? key : null,
      width: w,
      height: 48,
      child: c != null
          ? field
          : Focus(
              onFocusChange: (on) {
                if (!on && mounted) setState(_flush);
              },
              child: field,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final sim = _sim;
    final retail = hasRetail(p);
    final unitName = _unit == 'part' ? subTypeOf(p) : 'علبة';
    final price = floatOf(_price.text);
    final total = _rows.fold<num>(0, (s, r) => s + r.n * _rowPrice(r)) + _short * price;
    final priced = _rows.where((r) => r.n > 0).toList();
    final byBatch = priced.isNotEmpty && _short == 0 && priced.every((r) => r.pr > 0);
    final gone = [for (final b in sim) if (billExpired(b.e, _env.today) && b.u > 0) b.e];
    final app = AppScope.of(context);
    final label = css(13.44, FontWeight.w800, wLabel, 20.16);
    Widget alert(String t) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFFDE68A))),
          child: Text(t, style: css(12.48, FontWeight.w800, const Color(0xFFB45309))),
        );
    Widget row(int i) {
      final r = _rows[i];
      final options = [for (final b in sim) if (!billExpired(b.e, _env.today) && (_avail(b) > 0 || (b.e == r.e && b.pr == r.pr))) b];
      String key(String e, num pr) => '$e|${tidy(pr)}';
      final days = r.e.isEmpty ? null : expiryDaysOf(r.e, _env.today);
      final tag = r.e.isEmpty ? ('بدون تاريخ', wSoftLine, wSec) : ((days ?? 999) <= 0 ? ('منتهية', wRedSoft, wRed) : ((days ?? 999) <= 30 ? ('تنتهي خلال $days يوم', wAmberSoft, wAmber) : null));
      return Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE5EAF2))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: wControl)),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: Key('batch-pick-$i'),
                    isExpanded: true,
                    value: options.any((b) => key(b.e, b.pr) == key(r.e, r.pr)) ? key(r.e, r.pr) : null,
                    icon: const WebIc('lu_chevron_down', size: 14, color: Colors.black),
                    items: [
                      for (final b in options)
                        DropdownMenuItem(value: key(b.e, b.pr), child: Text('${b.e.isEmpty ? 'بدون تاريخ' : b.e}${b.pr > 0 ? ' · ${money(b.pr)} د.ع' : ''} · ${_avail(b)}', textDirection: TextDirection.ltr, maxLines: 1, style: css(16, FontWeight.w400, Colors.black))),
                    ],
                    onChanged: (v) => _act(() {
                      final b = options.firstWhere((x) => key(x.e, x.pr) == v);
                      r
                        ..e = b.e
                        ..pr = b.pr
                        ..n = min(r.n, _avail(b));
                      _short = 0;
                    }),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            _square('−', 'إنقاص', 44, () => _act(() => _setRow(r, r.n - 1)), key: Key('row-$i-minus')),
            const SizedBox(width: 4),
            _input(null, '${r.n}', 48, (v) => _setRow(r, floatOf(v).round()), key: Key('row-$i-n')),
            const SizedBox(width: 4),
            _square('+', 'زيادة', 44, () => _act(() => _setRow(r, r.n + 1)), key: Key('row-$i-plus')),
            const SizedBox(width: 6),
            Box(width: 44, height: 48, color: const Color(0xFFFEF2F2), radius: 10, border: const Color(0xFFFECACA), label: 'حذف الدفعة', onTap: () => _act(() => _rows.removeAt(i)), child: const WebIc('lu_x', size: 16, color: wRed)),
          ]),
          if (tag != null) Padding(padding: const EdgeInsets.only(top: 6), child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: tag.$2, borderRadius: BorderRadius.circular(999)), child: Text(tag.$1, style: css(12, FontWeight.w800, tag.$3)))),
          if (r.pr > 0) Padding(padding: const EdgeInsets.only(top: 6), child: Text('سعر هذه الدفعة: ${money(_rowPrice(r))} د.ع', style: css(12, FontWeight.w800, const Color(0xFF0F766E)))),
        ]),
      );
    }

    Widget unitButton(String u, String t) => Expanded(
          child: Box(height: 44, color: _unit == u ? wNavy : Colors.white, radius: 12, border: _unit == u ? wNavy : wSoftLine, borderWidth: 1.5, onTap: () {
            if (_unit == u) return;
            setState(() {
              _unit = u;
              _price.text = jsStr(u == 'part' ? subPriceOf(p) : tidy(floatOf(p['price'])));
              _auto(1);
            });
          }, child: Text(t, maxLines: 1, style: css(13.44, FontWeight.w800, _unit == u ? Colors.white : wLabel))),
        );

    final parts = app.forms.dispName(p);
    final children = <Widget>[
      Row(children: [
        const Box(width: 54, height: 54, color: Color(0xFFF1F5F9), radius: 12, child: WebIc('lu_pill', size: 19.19, color: wText)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(parts, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(15.2, FontWeight.w700, wNavy, 22.8)),
            const SizedBox(height: 2),
            Text('المتوفر: ${stockLabel(p)}', maxLines: 1, style: css(12, FontWeight.w800, wGreen, 18)),
          ]),
        ),
        const SizedBox(width: 10),
        Box(width: 44, height: 44, color: Colors.white, radius: 12, border: wLine, label: 'إغلاق', onTap: () => Navigator.pop(context), child: const WebIc('lu_x', size: 19.19, color: Colors.black)),
      ]),
      if (retail && !sellLocked(p)) Row(children: [unitButton('pack', 'علب'), const SizedBox(width: 6), unitButton('part', '${subTypeOf(p)} (${subCountOf(p)} بالعبوة)')]),
      Row(children: [
        Expanded(child: Text('العدد ($unitName)', style: label)),
        _square('−', 'إنقاص', 46, () => _act(() => _auto(_total - 1)), key: const Key('batch-minus')),
        const SizedBox(width: 4),
        _input(null, '$_total', 76, (v) => _auto(floatOf(v).round()), size: 18.4, key: const Key('batch-count')),
        const SizedBox(width: 4),
        _square('+', 'زيادة', 46, () => _act(() => _auto(_total + 1)), key: const Key('batch-plus')),
      ]),
      Padding(padding: const EdgeInsets.only(top: 2), child: Text('الدفعات (تاريخ النفاذ)', style: css(12.16, FontWeight.w800, wMute, 18.24))),
      for (var i = 0; i < _rows.length; i++) row(i),
      if (_rows.isEmpty) Padding(padding: const EdgeInsets.all(10), child: Text('لا توجد دفعات متاحة', textAlign: TextAlign.center, style: css(12.8, FontWeight.w400, wMute))),
      if (_short > 0) alert('المطلوب أكبر من المتاح بـ $_short — تُضاف كمية بلا دفعة.'),
      if (gone.isNotEmpty) alert('دفعات منتهية لا تُباع: ${gone.join('، ')}'),
      GestureDetector(
        key: const Key('batch-add'),
        onTap: () => _act(() {
          final used = {for (final r in _rows) '${r.e}|${tidy(r.pr)}'};
          final b = sim.where((x) => !used.contains('${x.e}|${tidy(x.pr)}') && !billExpired(x.e, _env.today) && _avail(x) > 0).firstOrNull;
          if (b == null) {
            _note = 'لا توجد دفعة أخرى متاحة';
          } else {
            _rows.add(_Row(b.e, b.pr, 1));
          }
        }),
        child: CustomPaint(foregroundPainter: const _Dashed(color: Color(0xFFD97706)), child: SizedBox(height: 44, child: Center(child: Text('+ دفعة أخرى', style: css(13.3333, FontWeight.w400, const Color(0xFFB45309)))))),
      ),
      Row(children: [
        Expanded(child: Text('سعر $unitName', style: label)),
        byBatch
            ? Container(width: 130, height: 48, alignment: Alignment.center, decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: wSoftLine)), child: Text({for (final r in priced) _rowPrice(r)}.length == 1 ? money(_rowPrice(priced.first)) : 'حسب الدفعة', style: css(16, FontWeight.w400, Colors.black)))
            : _input(_price, '', 130, (_) => setState(() {}), key: const Key('batch-price'), line: wSoftLine, focus: widget.add && !(price > 0)),
      ]),
      Container(
        height: 41.19,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: const Color(0xFFFFF7E0), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Expanded(child: Text('المجموع', style: css(14.4, FontWeight.w800, wNavy, 21.6))),
          Text('${money(total)} د.ع', key: const Key('batch-total'), style: css(16.8, FontWeight.w800, wAmber, 25.2)),
        ]),
      ),
      if (_note != null) alert(_note!),
      Box(key: const Key('batch-save'), height: 48, color: wNavy, radius: 12, onTap: _save, child: Text(widget.add ? 'إضافة للفاتورة' : 'حفظ التعديل', style: css(13.3333, FontWeight.w400, Colors.white))),
      if (widget.add) Box(key: const Key('batch-next'), height: 48, color: const Color(0xFFB45309), radius: 12, onTap: () => _save(true), child: Text('إضافة ومسح التالي', style: css(13.3333, FontWeight.w400, Colors.white))),
    ];
    return BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 3, sigmaY: 3),
      child: Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(15, 15, 15, 15 + MediaQuery.viewInsetsOf(context).bottom),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var i = 0; i < children.length; i++) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 10), child: children[i]),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
