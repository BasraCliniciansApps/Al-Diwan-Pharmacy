// «الاستبدال»: an item given to a rep to be changed, or lent to someone (the
// web's «مادة مأخوذة»). What leaves the stock comes back with a return.
part of 'followups.dart';

String _eventId() => 'e${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${Random().nextInt(1679616).toRadixString(36).padLeft(4, '0')}';

Json _stamped(AppState s, Json r) {
  final now = _stamp(s);
  return {...r, 'upd': now, '_u': now};
}

/// fuStockQty: [q] packs and [l] parts of the record's item, out (-1) or back
/// (1). False: the stock did not change, and why was said.
Future<bool> _moveStock(BuildContext context, AppState s, Json r, int q, int l, int sign) async {
  final pid = intOf(r['pid']);
  if (pid == 0 || (q == 0 && l == 0)) return true;
  try {
    await s.saveStock(pid: pid, type: 'quick', body: {'dq': q * sign, 'dl': l * sign, 'win': true});
    return true;
  } on StockRefused catch (e) {
    if (context.mounted) webAlert(context, e.title, text: e.message);
    return false;
  }
}

class _LoanList extends StatefulWidget {
  const _LoanList({required this.all, required this.today});
  final List<Json> all;
  final DateTime today;
  @override
  State<_LoanList> createState() => _LoanListState();
}

class _LoanListState extends State<_LoanList> {
  final _q = TextEditingController();
  String _seg = 'open';

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Widget _row(Json r) {
    final late = fuLate(r, widget.today, fuDays.value), ago = daysAgo(fuSince(r), widget.today);
    final color = late ? _bad : (fuOpen(r) ? _wait : _good);
    final swap = fuIsSwap(r), m = fuRem(r);
    final who = swap ? [str(r['rep']), str(r['company']), fuWhy[r['why']] ?? ''] : ['إعارة: ${r['person']}', str(r['rep'])];
    final qty = fuAmountOnly(r) ? (num0(r['amount']) > 0 ? '${fmtNum(num0(r['amount']))} د.ع' : '') : (fuEvents(r).isNotEmpty && fuOpen(r) ? 'المتبقي: ${fuQtyWords(m.qty, m.loose)}' : fuQtyWords(intOf(r['qty']), intOf(r['loose'])));
    return GestureDetector(
      key: Key('fu-${r['id']}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _LoanPage(id: str(r['id'])))),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: _card(late ? _bad : _line),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(str(r['item']).isEmpty ? 'تعويض بمبلغ' : str(r['item']), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14, FontWeight.w800, navy, 20)),
              _small([...who, qty].where((v) => v.isNotEmpty).join(' • ')),
              _small('${_dmy(str(r['date']))}${fuOpen(r) && ago > 0 ? ' • منذ ${fmtNum(ago)} يوم' : ''}'),
            ]),
          ),
          const SizedBox(width: 8),
          Text(late ? 'متأخرة' : fuLoanState(r), style: css(12, FontWeight.w800, color, 18)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = widget.today;
    final loans = widget.all.where((r) => r['type'] == 'loan').toList();
    final late = loans.where((r) => fuLate(r, today, fuDays.value)).length;
    final query = missedNorm(_q.text);
    final list = [
      for (final r in loans)
        if (!(_seg == 'open' && !fuOpen(r)) &&
            !(_seg == 'late' && !fuLate(r, today, fuDays.value)) &&
            !(_seg == 'done' && fuOpen(r)) &&
            (query.isEmpty || missedNorm([r['rep'], r['company'], r['person'], r['item'], r['note']].map(str).join(' ')).contains(query)))
          r,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _button('fu-new-loan', '+ استبدال أو إعارة', () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _LoanForm())), on: true),
      const SizedBox(height: 8),
      _Segments(on: _seg, late: late, onTap: (v) => setState(() => _seg = v)),
      const SizedBox(height: 8),
      TextField(key: const Key('fu-loan-search'), controller: _q, onChanged: (_) => setState(() {}), style: css(15, FontWeight.w700, navy), decoration: _field('بحث بالمندوب أو الشخص أو المادة')),
      const SizedBox(height: 10),
      for (final r in list) _row(r),
      if (list.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 36), child: Text('لا توجد عناصر.', textAlign: TextAlign.center, style: css(14, FontWeight.w700, _mute, 22))),
    ]);
  }
}

class _LoanPage extends StatefulWidget {
  const _LoanPage({required this.id});
  final String id;
  @override
  State<_LoanPage> createState() => _LoanPageState();
}

class _LoanPageState extends State<_LoanPage> {
  bool _busy = false;

  Future<void> _once(Future<void> Function() work) async {
    if (_busy) return;
    _busy = true;
    try {
      await work();
    } finally {
      _busy = false;
    }
  }

  Future<bool> _sure(String title, String text, String confirm, {SheetKind kind = SheetKind.question}) async => await webSheet(context, kind: kind, title: title, text: text, confirm: confirm, cancel: 'إلغاء') == 'ok' && mounted;

  /// A return or a cash settlement of all or part of what is out.
  Future<void> _event(AppState s, Json r, {required bool cash}) async {
    final got = await showDialog<({int qty, int loose, num amount, String note})>(context: context, builder: (_) => _EventDialog(r: r, cash: cash));
    if (got == null || !mounted) return;
    final ev = <String, dynamic>{'id': _eventId(), 'kind': cash ? 'cash' : 'return', 'at': isoDay(s.today), 'qty': got.qty, 'loose': got.loose, 'amount': got.amount, 'note': got.note, 'by': s.role!.name.isEmpty ? 'المدير' : s.role!.name};
    if (!cash && r['stockOut'] == true && !await _moveStock(context, s, r, got.qty, got.loose, 1)) return;
    if (!mounted) return;
    await _save(context, () => s.follow.put(_stamped(s, fuFinish(r, [...fuEvents(r), ev], isoDay(s.today))), create: false));
  }

  /// «استلمت البديل»: what arrived is a cash list of the incoming goods
  /// (fuSettleOpen), recorded here once it is saved.
  Future<void> _received(AppState s, Json r) async {
    final m = fuRem(r);
    var q = 0, l = 0;
    if (!fuAmountOnly(r)) {
      final got = await showDialog<({int qty, int loose, num amount, String note})>(context: context, builder: (_) => _EventDialog(r: r, cash: false, items: true));
      if (got == null || !mounted) return;
      q = got.qty;
      l = got.loose;
    }
    final sup = [str(r['company']), str(r['rep']), str(r['person'])].firstWhere((v) => v.trim().isNotEmpty, orElse: () => 'تسوية استبدال');
    final stamp = '${s.clock().millisecondsSinceEpoch}';
    final draft = <String, dynamic>{
      'supplier': sup,
      'no': 'AMN-${isoDay(s.today).replaceAll('-', '')}-${stamp.substring(stamp.length - 4)}',
      'notes': ['تسوية استبدال', str(r['person']), str(r['item'])].where((v) => v.isNotEmpty).join(' — '),
      'cash': true,
      'items': const <Json>[],
    };
    final by = s.role!.name.isEmpty ? 'المدير' : s.role!.name, at = isoDay(s.today);
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: _bg,
          body: Column(children: [
            const WebHeader(title: 'وارد البديل', icon: WebIc('lu_arrow_left_right', size: 20, color: titleGrey)),
            Expanded(
              child: PurchaseEntryScreen(
                embedded: true,
                swap: draft,
                onSwapSaved: (id, no, net) {
                  final now = s.follow.records.where((x) => x['id'] == r['id']).firstOrNull ?? r;
                  if (fuEvents(now).any((e) => e['puId'] == id)) return;
                  final ev = <String, dynamic>{'id': _eventId(), 'kind': 'items', 'at': at, 'qty': q > m.qty ? m.qty : q, 'loose': l > m.loose ? m.loose : l, 'amount': net > 0 ? net : 0, 'puId': id, 'puNo': no, 'note': '', 'by': by};
                  unawaited(s.follow.put(_stamped(s, fuFinish(now, [...fuEvents(now), ev], at)), create: false));
                },
              ),
            ),
          ]),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _undo(AppState s, Json r) async {
    final events = fuEvents(r), last = events.last;
    if (last['kind'] == 'items') {
      webAlert(context, 'لا يمكن التراجع من هنا', text: 'هذه التسوية أدخلت مواد للمخزن بالفاتورة ${str(last['puNo'])}. احذف الفاتورة من سجل الوارد.');
      return;
    }
    final back = last['kind'] == 'return' && r['stockOut'] == true;
    if (!await _sure('التراجع عن آخر عملية؟', back ? 'ستُخصم الكمية من المخزن مرة أخرى.' : 'يعود السجل كما كان قبلها.', 'تراجع')) return;
    if (back && !await _moveStock(context, s, r, intOf(last['qty']), intOf(last['loose']), -1)) return;
    if (!mounted) return;
    await _save(context, () => s.follow.put(_stamped(s, fuFinish(r, events.sublist(0, events.length - 1), isoDay(s.today))), create: false));
  }

  Future<void> _delete(AppState s, Json r) async {
    final out = r['stockOut'] == true && fuOpen(r), m = fuRem(r);
    final got = await webSheet(context,
        kind: SheetKind.danger,
        title: 'حذف هذا السجل؟',
        text: out ? 'المادة ما زالت مخصومة من المخزن. اختر ما تريد.' : 'لا يمكن التراجع عن الحذف.',
        confirm: out ? 'حذف وإعادة الكمية' : 'نعم، احذف',
        deny: out ? 'حذف دون إعادة' : null,
        cancel: 'إلغاء');
    if ((got != 'ok' && got != 'deny') || !mounted) return;
    if (out && got == 'ok' && !await _moveStock(context, s, r, m.qty, m.loose, 1)) return;
    if (!mounted) return;
    final nav = Navigator.of(context);
    if (await _save(context, () => s.follow.delete(widget.id))) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.follow.records.where((x) => x['id'] == widget.id).firstOrNull;
    if (r == null) return const Scaffold(backgroundColor: _bg);
    final late = fuLate(r, s.today, fuDays.value), swap = fuIsSwap(r), m = fuRem(r), events = fuEvents(r);
    final rows = [
      if (swap) ('المندوب', str(r['rep'])) else ('الشخص', str(r['person'])),
      if (!swap) ('المندوب', str(r['rep'])),
      ('الشركة', str(r['company'])),
      ('الهاتف', str(r['phone']).isEmpty ? '' : '\u2066${r['phone']}\u2069'),
      ('المادة', str(r['item'])),
      ('السبب', fuWhy[r['why']] ?? ''),
      ('الكمية', fuQtyWords(intOf(r['qty']), intOf(r['loose']))),
      ('المتبقي', events.isNotEmpty && fuOpen(r) ? fuQtyWords(m.qty, m.loose) : ''),
      ('المبلغ المتفق عليه', num0(r['amount']) > 0 ? '${fmtNum(num0(r['amount']))} د.ع' : ''),
      ('خُصمت من المخزن', r['stockOut'] == true ? 'نعم' : 'لا'),
      ('التاريخ', _dmy(str(r['date']))),
      ('تاريخ الإنهاء', _dmy(str(r['doneAt']))),
      ('التسوية', str(r['settle'])),
      ('ملاحظة', str(r['note'])),
    ];
    // what came out of the stock goes back only by who may change the stock
    final may = r['stockOut'] != true || s.canEditStock;
    final acts = <Widget>[
      if (fuOpen(r) && swap && s.role!.can('purchases')) _button('fu-received-swap', 'استلمت البديل', () => unawaited(_once(() => _received(s, r))), color: _good, on: true),
      if (fuOpen(r) && may && !fuAmountOnly(r)) _button('fu-return', swap ? 'أرجع المادة نفسها' : 'أُعيدت المادة', () => unawaited(_once(() => _event(s, r, cash: false))), color: _good, on: !swap),
      if (fuOpen(r)) _button('fu-cash', 'تسوية بمبلغ', () => unawaited(_once(() => _event(s, r, cash: true))), color: _good),
      if (events.isNotEmpty && may) _button('fu-undo', 'التراجع عن آخر عملية', () => unawaited(_once(() => _undo(s, r)))),
      _button('fu-edit', 'تعديل', () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _LoanForm(old: r)))),
      if (may) _button('fu-del', 'حذف', () => unawaited(_once(() => _delete(s, r))), color: _bad),
    ];
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        WebHeader(title: swap ? 'استبدال' : 'إعارة', icon: const WebIc('lu_arrow_left_right', size: 20, color: titleGrey)),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(14), children: [
            Text('${late ? 'متأخرة — ' : ''}${fuLoanState(r)}', textAlign: TextAlign.center, style: css(16, FontWeight.w800, late ? _bad : (fuOpen(r) ? _wait : _good), 24)),
            const SizedBox(height: 10),
            _Facts(rows),
            for (final e in events)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _small('${_dmy(str(e['at']))} — ${e['kind'] == 'return' ? 'إرجاع' : (e['kind'] == 'cash' ? 'مبلغ ${fmtNum(num0(e['amount']))} د.ع' : 'مواد')} ${fuQtyWords(intOf(e['qty']), intOf(e['loose']))}${str(e['note']).isEmpty ? '' : ' • ${e['note']}'}'),
              ),
            const SizedBox(height: 14),
            if (swap && fuOpen(r)) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('«استلمت البديل» تفتح قائمة وارد نقدية بالمواد المستلمة، فتدخل المخزن والحسابات.', textAlign: TextAlign.center, style: css(12, FontWeight.w400, _mute, 18))),
            for (final a in acts) Padding(padding: const EdgeInsets.only(bottom: 8), child: a),
          ]),
        ),
      ]),
    );
  }
}

class _EventDialog extends StatefulWidget {
  const _EventDialog({required this.r, required this.cash, this.items = false});
  final Json r;

  /// [items]: how much of what is out the replacement settles.
  final bool cash, items;
  @override
  State<_EventDialog> createState() => _EventDialogState();
}

class _EventDialogState extends State<_EventDialog> {
  late final _m = fuRem(widget.r);
  late final bool _amountOnly = fuAmountOnly(widget.r);
  late final _q = TextEditingController(text: '${_m.qty}'), _l = TextEditingController(text: '${_m.loose}');
  // the agreed amount spread over the packs
  late final _a = TextEditingController(text: _default());
  final _note = TextEditingController();
  String _bad2 = '';

  String _default() {
    final amount = num0(widget.r['amount']), q = intOf(widget.r['qty']);
    if (amount <= 0) return '';
    if (q > 0 && intOf(widget.r['loose']) == 0) return '${(amount / q * _m.qty).round()}';
    return '${amount.round()}';
  }

  @override
  void dispose() {
    for (final c in [_q, _l, _a, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _num(String key, String label, TextEditingController c) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: css(12, FontWeight.w800, _mute, 18)),
          const SizedBox(height: 4),
          TextField(key: Key(key), controller: c, keyboardType: TextInputType.number, textAlign: TextAlign.center, style: css(16, FontWeight.w800, navy), decoration: _field('')),
        ]),
      );

  void _done() {
    final q = _amountOnly ? 0 : (int.tryParse(_q.text) ?? 0), l = _amountOnly ? 0 : (int.tryParse(_l.text) ?? 0);
    final amount = widget.cash ? (num.tryParse(_a.text.replaceAll(',', '')) ?? 0) : 0;
    String why = '';
    if (q < 0 || l < 0 || q > _m.qty || l > _m.loose) why = 'الكمية أكبر من المتبقي';
    if (why.isEmpty && !_amountOnly && q == 0 && l == 0) why = 'أدخل عدد العبوات أو الأجزاء';
    if (why.isEmpty && widget.cash && amount <= 0) why = 'أدخل المبلغ';
    if (why.isNotEmpty) return setState(() => _bad2 = why);
    Navigator.pop(context, (qty: q, loose: l, amount: amount, note: _note.text.trim()));
  }

  @override
  Widget build(BuildContext context) => webDialogFrame(
        context,
        SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.items ? 'كم تسوّي من المأخوذ؟' : (widget.cash ? 'تسوية بمبلغ' : 'إرجاع المادة'), textAlign: TextAlign.center, style: css(18, FontWeight.w800, navy, 28)),
            if (_m.qty > 0) _num('fu-ev-q', 'العبوات (المتبقي ${_m.qty})', _q),
            if (_m.loose > 0) _num('fu-ev-l', 'الأجزاء (المتبقي ${_m.loose})', _l),
            if (widget.cash) _num('fu-ev-a', 'المبلغ (د.ع)', _a),
            const SizedBox(height: 10),
            TextField(key: const Key('fu-ev-note'), controller: _note, style: css(14, FontWeight.w400, navy), decoration: _field('ملاحظة (اختياري)')),
            if (_bad2.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_bad2, textAlign: TextAlign.center, style: css(12, FontWeight.w700, _bad, 18))),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: webDialogButton('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context))),
              const SizedBox(width: 8),
              Expanded(child: webDialogButton('تأكيد', wPop, Colors.white, _done, key: const Key('fu-ev-ok'))),
            ]),
          ]),
        ),
      );
}

class _LoanForm extends StatefulWidget {
  const _LoanForm({this.old});
  final Json? old;
  @override
  State<_LoanForm> createState() => _LoanFormState();
}

class _LoanFormState extends State<_LoanForm> {
  late final Json? _old = widget.old;
  late bool _swap = _old == null || fuIsSwap(_old);
  late String _why = str(_old?['why']);
  late final _c = {for (final k in ['person', 'rep', 'company', 'phone', 'item', 'note']) k: TextEditingController(text: str(_old?[k]))};
  late final _qty = TextEditingController(text: intOf(_old?['qty']) > 0 ? '${intOf(_old?['qty'])}' : ''),
      _loose = TextEditingController(text: intOf(_old?['loose']) > 0 ? '${intOf(_old?['loose'])}' : ''),
      _amount = TextEditingController(text: num0(_old?['amount']) > 0 ? '${num0(_old?['amount']).round()}' : '');
  late int _pid = intOf(_old?['pid']);
  late String _date = str(_old?['date']);
  bool _deduct = true, _saving = false;

  /// What left the stock is not changed: delete the record and make another.
  bool get _locked => _old?['stockOut'] == true;

  @override
  void dispose() {
    for (final c in [..._c.values, _qty, _loose, _amount]) {
      c.dispose();
    }
    super.dispose();
  }

  String _v(String k) => _c[k]!.text.trim();

  Widget _label(String t, Widget child) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text(t, style: css(12, FontWeight.w800, _mute, 18)), const SizedBox(height: 4), child]));

  Widget _text(String k, String hint, {TextInputType? type, ValueChanged<String>? onChanged}) =>
      TextField(key: Key('fu-f-$k'), controller: _c[k], keyboardType: type, onChanged: onChanged, style: css(14, FontWeight.w700, navy), decoration: _field(hint));

  Widget _number(String key, TextEditingController c, {bool on = true}) =>
      TextField(key: Key(key), controller: c, enabled: on, keyboardType: TextInputType.number, textAlign: TextAlign.center, style: css(15, FontWeight.w800, on ? navy : _mute), decoration: _field(''));

  Future<void> _submit(AppState s) async {
    if (_saving) return;
    final person = _swap ? _v('rep') : _v('person');
    final p = _pid == 0 ? null : s.products.where((x) => intOf(x['id']) == _pid).firstOrNull;
    final q = int.tryParse(_qty.text) ?? 0, l = p != null && !hasRetail(p) ? 0 : int.tryParse(_loose.text) ?? 0, amount = num.tryParse(_amount.text.replaceAll(',', '')) ?? 0;
    String miss = '';
    if (person.isEmpty) miss = _swap ? 'اكتب اسم المندوب' : 'اكتب اسم من أخذ المادة';
    if (miss.isEmpty && _v('item').isEmpty) miss = 'اختر المادة المأخوذة';
    if (miss.isEmpty && q == 0 && l == 0 && amount == 0) miss = 'أدخل عدد العبوات أو الأجزاء أو المبلغ';
    final move = _old == null && p != null && _deduct && s.canEditStock && (q > 0 || l > 0);
    if (miss.isEmpty && move && (q > intOf(p['qty']) || l > intOf(p['loose']))) miss = 'الكمية أكبر من المتوفر: ${stockLabel(p)}';
    if (miss.isNotEmpty) {
      webAlert(context, miss);
      return;
    }
    if (_old == null && p == null && (q > 0 || l > 0)) {
      final got = await webSheet(context, kind: SheetKind.warning, title: 'المادة غير مربوطة بالمخزن', text: 'لن تُخصم كميتها من المخزن. ارجع واخترها من نتائج البحث لتُخصم.', confirm: 'متابعة بدون ربط', cancel: 'رجوع');
      if (got != 'ok' || !mounted) return;
    }
    final now = _stamp(s), r = Random();
    final rec = <String, dynamic>{
      ...?_old,
      'id': _old == null ? 'fu${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${r.nextInt(1679616).toRadixString(36).padLeft(4, '0')}' : _old['id'],
      'type': 'loan',
      'kind': _swap ? 'swap' : 'lend',
      'why': _swap ? _why : '',
      'person': person,
      'rep': _v('rep'),
      'company': _v('company'),
      'phone': _v('phone'),
      'mode': _old?['mode'] ?? 'item',
      'pid': _pid == 0 ? null : _pid,
      'item': _v('item'),
      'qty': q,
      'loose': l,
      'amount': amount,
      'date': _date.isEmpty ? isoDay(s.today) : _date,
      'note': _v('note'),
      'upd': now,
      '_u': now,
    };
    if (_old == null) rec.addAll({'status': 'open', 'ts': now, 'by': s.role!.name.isEmpty ? 'المدير' : s.role!.name, if (move) 'stockOut': true, if (move) 'cyc': 0});
    setState(() => _saving = true);
    final nav = Navigator.of(context);
    // the record first: a break in between leaves no deduction without a record
    var ok = await _save(context, () => s.follow.put(rec, create: _old == null));
    if (ok && move && mounted && !await _moveStock(context, s, rec, q, l, -1)) {
      await s.follow.delete(str(rec['id']));
      ok = false;
    }
    if (ok) {
      nav.pop();
    } else if (mounted) {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final query = normSearch(_v('item'));
    var found = const <({Json p, int score})>[];
    if (query.isNotEmpty && _pid == 0 && !_locked) {
      final tokens = query.split(' ');
      found = [for (final p in s.products) if (!truthy(p['arch'])) (p: p, score: searchScore(s.indexOf(p), query, tokens))].where((x) => x.score > 0).toList()..sort((a, b) => b.score - a.score);
    }
    final p = _pid == 0 ? null : s.products.where((x) => intOf(x['id']) == _pid).firstOrNull;
    final today = s.today;
    Widget choice(String key, String label, bool on, VoidCallback tap) => Expanded(child: _button(key, label, tap, on: on));
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        WebHeader(title: _old == null ? 'استبدال أو إعارة' : 'تعديل', icon: const WebIc('lu_arrow_left_right', size: 20, color: titleGrey)),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(14), children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(children: [
                choice('fu-kind-swap', 'استبدال مع مندوب', _swap, () => setState(() => _swap = true)),
                const SizedBox(width: 8),
                choice('fu-kind-lend', 'إعارة', !_swap, () => setState(() => _swap = false)),
              ]),
            ),
            if (!_swap) _label('اسم الشخص أو الصيدلية', _text('person', 'من أخذ المادة؟')),
            _label(_swap ? 'المندوب' : 'اسم المندوب (اختياري)', _text('rep', 'اسم المندوب')),
            _label('الشركة (اختياري)', _text('company', 'الشركة')),
            _label('رقم الهاتف (اختياري)', _text('phone', '', type: TextInputType.phone)),
            if (_swap)
              _label(
                'سبب الاستبدال',
                Row(children: [
                  choice('fu-why-stopped', fuWhy['stopped']!, _why == 'stopped', () => setState(() => _why = 'stopped')),
                  const SizedBox(width: 8),
                  choice('fu-why-expiring', fuWhy['expiring']!, _why == 'expiring', () => setState(() => _why = 'expiring')),
                ]),
              ),
            _label('المادة المأخوذة', _locked ? Container(padding: const EdgeInsets.all(12), decoration: _card(), child: Text(_v('item'), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14, FontWeight.w800, _mute, 20))) : _text('item', 'ابحث عن المادة بالاسم', onChanged: (_) => setState(() => _pid = 0))),
            for (final x in found.take(6))
              GestureDetector(
                key: Key('fu-res-${x.p['id']}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _pid = intOf(x.p['id']);
                  _c['item']!.text = s.forms.dispName(x.p);
                  FocusManager.instance.primaryFocus?.unfocus();
                }),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(10),
                  decoration: _card(),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(s.forms.dispName(x.p), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(13, FontWeight.w800, navy, 20)),
                    _small('المتوفر: ${stockLabel(x.p)}'),
                  ]),
                ),
              ),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _label('العبوات', _number('fu-f-qty', _qty, on: !_locked))),
              const SizedBox(width: 8),
              Expanded(child: _label('الأجزاء', _number('fu-f-loose', _loose, on: !_locked && (p == null || hasRetail(p))))),
            ]),
            if (_locked) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('الكمية والمادة مقفلتان لأنها خُصمت من المخزن. احذف السجل لإعادة الكمية ثم أنشئ غيره.', style: css(12, FontWeight.w400, _mute, 18))),
            _label('مبلغ المادة المتفق عليه (اختياري، د.ع)', _number('fu-f-amount', _amount)),
            _label(
              'التاريخ',
              GestureDetector(
                key: const Key('fu-f-date'),
                onTap: () async {
                  final got = await regPickDate(context, initial: DateTime.tryParse(_date) ?? today, first: DateTime(today.year - 3), last: today);
                  if (got != null && mounted) setState(() => _date = isoDay(got));
                },
                child: Container(height: 46, alignment: Alignment.center, decoration: _card(), child: Text(_dmy(_date.isEmpty ? isoDay(today) : _date), style: css(14, FontWeight.w800, navy, 22))),
              ),
            ),
            if (_old == null && s.canEditStock)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  Expanded(child: Text('خصم الكمية من المخزن الآن', style: css(13, FontWeight.w800, navy, 20))),
                  WebSwitch(key: const Key('fu-f-deduct'), on: _deduct, onTap: () => setState(() => _deduct = !_deduct)),
                ]),
              ),
            _label('ملاحظة (اختياري)', _text('note', '')),
            _button('fu-save', 'حفظ', () => unawaited(_submit(s)), on: true),
          ]),
        ),
      ]),
    );
  }
}
