// The sale screen (web pos2.js): search or scan, the bill, discount, credit,
// «إصدار». The rules live in core/sale; this file only shows and asks.
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/customers.dart';
import '../../core/js.dart';
import '../../core/sale/bill.dart';
import '../../core/sale/cart.dart';
import '../../core/sale/writes.dart';
import '../../core/stock.dart';
import '../app_state.dart';
import '../beep.dart';
import '../selling.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';
import 'scanner.dart';
import 'print.dart';

String money(num n) => fmtNum(tidy(n));
String expLabel(String e) {
  final m = RegExp(r'^(\d{4})-(\d{2})').firstMatch(e);
  return m != null ? '${m.group(2)}/${m.group(1)}' : (e.isEmpty ? 'بدون تاريخ' : e);
}

const _notes = [250, 500, 1000, 5000, 10000, 25000, 50000];

class SaleScreen extends StatefulWidget {
  const SaleScreen({super.key, this.editing});

  /// The issued invoice being edited (the server's copy); null: a new sale.
  final Json? editing;

  @override
  State<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends State<SaleScreen> {
  final _q = TextEditingController();
  final _discount = TextEditingController();
  final _percent = TextEditingController();
  final _paid = TextEditingController();
  final _received = TextEditingController();
  final _customer = TextEditingController();
  final _doctor = TextEditingController();
  final _notesField = TextEditingController();
  bool _info = false, _issuing = false, _restored = false;
  Json? _done;

  AppState get _app => AppScope.read(context);
  Json? get _edit => widget.editing;

  /// An edit has a bill of its own: the sale being built stays as it is.
  Cart? _editCart;
  String _opened = '';
  bool _leaving = false;

  Cart get _cart {
    final inv = _edit;
    if (inv == null) return _app.cart;
    final env = _app.saleEnv().copyWith(restore: deductedOf(inv));
    final c = _editCart;
    if (c != null) return c..env = env;
    final made = _editCart = Cart(billOfInvoice(inv), env);
    _opened = _state(made.bill);
    return made;
  }

  Bill get _bill => _cart.bill;

  String _state(Bill b) => jsonEncode([[for (final it in b.items) it.toJson()], b.discount, b.customer.trim(), b.doctor.trim(), b.notes.trim()]);

  /// Something was changed and not saved.
  bool get _dirty {
    if (_edit == null) return false;
    final b = _bill;
    return _state(Bill()
          ..items.addAll(b.items)
          ..discount = b.discount
          ..customer = _customer.text
          ..doctor = _doctor.text
          ..notes = _notesField.text) !=
        _opened;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // once: this runs again on every change of the app's state, and a field the
    // user has emptied must stay empty
    if (!_restored) {
      _restored = true;
      final b = _bill;
      _customer.text = b.customer;
      _doctor.text = b.doctor;
      _notesField.text = b.notes;
      _discount.text = b.discount;
      _paid.text = _cart.paidNow;
      _received.text = _cart.received;
    }
  }

  @override
  void dispose() {
    for (final c in [_q, _discount, _percent, _paid, _received, _customer, _doctor, _notesField]) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (_bill.isEmpty && _edit == null) _bill.discount = '';
    if (_discount.text != _bill.discount && floatOf(_discount.text) != floatOf(_bill.discount)) _discount.text = _bill.discount;
    setState(() {});
  }

  // ---- adding ----
  Future<void> _report(AddResult? r, int pid) async {
    if (r == null) return;
    final p = _app.product('$pid');
    if (r.expiredOnly) {
      beep(Beep.block);
      await appNotice(context, title: 'دفعة منتهية الصلاحية', text: 'جميع المتوفر من هذه المادة منتهي الصلاحية، فلا يمكن بيعها ولم تُضف للفاتورة.', button: 'موافق، انتبهت');
      return;
    }
    if (p == null) return;
    if (r.blocked > 0) {
      beep(Beep.block);
      appToast(context, 'المتوفر ${stockLabel(p)} فقط، لا يمكن إضافة المزيد (نقص ${money(r.blocked)})');
    } else if (r.over > 0) {
      beep(Beep.ok);
      appToast(context, 'المطلوب أكبر من المتوفر بـ ${money(r.over)}');
    } else if (r.added > 0) {
      if (expiredBatches(p, _app.today).isNotEmpty) {
        beep(Beep.low);
        await appNotice(context, title: 'دفعة منتهية الصلاحية', text: 'الدفعة المنتهية لا تُباع، وقد أُضيفت دفعة أخرى للفاتورة.', button: 'موافق، انتبهت');
      } else {
        _lowNote(p, pid);
      }
    }
    if (!mounted) return;
    if (r.companions.isNotEmpty) appToast(context, 'أُضيف المرافق: ${r.companions.join(' + ')}');
    if (r.companionsFailed.isNotEmpty) appToast(context, 'تعذّر إضافة المرافق: ${r.companionsFailed.join(' + ')}');
  }

  /// stockguard.js sgLowNote: two packs or fewer left after this bill.
  void _lowNote(Json p, int pid) {
    final env = _cart.env;
    // while editing, what the invoice already took is still off the shelf
    if (!sgGuarded(p) || setupSkip(p, env) || _edit != null) {
      beep(Beep.ok);
      return;
    }
    var q = intOf(p['qty']), lo = intOf(p['loose']);
    for (final it in _bill.items.where((i) => i.pid == pid)) {
      final a = stockAfterSale(p, q, lo, it.qty, unitOf(it, env));
      q = a.qty;
      lo = a.loose;
    }
    final rem = q + lo / max(1, subCountOf(p));
    if (rem > 2) {
      beep(Beep.ok);
      return;
    }
    beep(Beep.low);
    appToast(context, sgBlock(p, env) && rem <= 0 ? 'تنبيه: ستنفد هذه المادة بعد هذه الفاتورة' : 'تنبيه: يتبقى ${hasRetail(p) && lo != 0 ? '$q+$lo' : '$q'} فقط من هذه المادة');
  }

  Future<void> _add(String id) async {
    if (_issuing) return;
    final pid = intOf(id);
    final p = _app.product(id);
    if (p == null) return;
    var r = _cart.add(pid, sellDefUnit(p), 1);
    if (r.needPrice) {
      final price = await _askPrice(p);
      if (price == null || !mounted) return;
      r = _cart.add(pid, sellDefUnit(p), 1, price);
    }
    _q.clear();
    _changed();
    await _report(r, pid);
    if (mounted) _changed();
  }

  Future<num?> _askPrice(Json p) {
    final c = TextEditingController();
    return showDialog<num>(
      context: context,
      barrierLabel: 'إغلاق',
      builder: (d) => _FormDialog(
        title: 'أدخل سعر المادة أولاً',
        confirm: 'إضافة للفاتورة',
        fields: [Text(_app.forms.dispName(p), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, FontWeight.w700, navy)), AppField(controller: c, hint: 'السعر (د.ع)', keyboard: TextInputType.number, autofocus: true)],
        onConfirm: () {
          final v = floatOf(c.text);
          if (v <= 0) return false;
          Navigator.pop(d, tidy(v));
          return true;
        },
      ),
    );
  }

  Future<void> _scan() async {
    final id = await scanProduct(context);
    if (id != null && mounted) await _add(id);
  }

  Future<void> _enter(String text) async {
    final q = text.trim();
    if (q.isEmpty) return;
    final hit = RegExp(r'^\d{6,}$').hasMatch(q) ? _app.barcodes.find(q) : null;
    if (hit != null) return _add(jsStr(hit['id']));
    final found = _app.search(q);
    if (found.isEmpty) {
      beep(Beep.unknown);
      appToast(context, 'لا توجد مادة بهذا الاسم أو الباركود');
      return;
    }
    await _add(jsStr(found.first['id']));
  }

  // ---- discount ----
  void _setDiscount(num v, {bool percentToo = true}) {
    _cart.setDiscount(v);
    _discount.text = _bill.discount;
    if (percentToo) _syncPercent();
    setState(() {});
  }

  void _syncPercent() {
    final s = _bill.sub, d = _bill.disc;
    _percent.text = s > 0 && d > 0 ? '${tidy(jsRound(d / s * 1000) / 10)}' : '';
  }

  // ---- issuing ----
  Future<void> _issue() async {
    if (_issuing) return;
    // no typing or hardware scanner into a bill that is being issued
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _issuing = true);
    try {
      await _issueChecked();
    } finally {
      if (mounted) setState(() => _issuing = false);
    }
  }

  Future<void> _issueChecked() async {
    final app = _app, cart = _cart, bill = _bill, env = cart.env;
    if (bill.isEmpty) return appToast(context, 'أضف مادة أولاً');
    final expired = cart.expiredLines();
    if (expired.isNotEmpty) {
      beep(Beep.block);
      return appNotice(context, title: 'دفعة منتهية الصلاحية', text: 'لا يمكن بيع دفعة منتهية:\n${[for (final it in expired) '${it.name} (${expLabel(it.exp)})'].join('\n')}\nاحذف السطر أو غيّر الدفعة.');
    }
    // counted items beyond what is on the shelf
    final short = billPlan(bill, env).shortCounted;
    if (short.isNotEmpty) {
      String wanted(Json p) {
        final lines = bill.items.where((i) => i.pid == intOf(p['id']));
        final packs = lines.where((i) => unitOf(i, env) == 'pack').fold<num>(0, (s, i) => s + i.qty);
        final parts = lines.where((i) => unitOf(i, env) == 'part').fold<num>(0, (s, i) => s + i.qty);
        return [if (packs > 0) '${money(packs)} علبة', if (parts > 0) '${money(parts)} ${subTypeOf(p)}'].join(' + ');
      }

      final list = [for (final p in short) '${app.forms.dispName(p)}\nالمطلوب ${wanted(p)}، المتوفر ${stockLabel(p)}'].join('\n');
      if (!env.canOverSell) {
        beep(Beep.block);
        return appNotice(context, title: 'لا يمكن البيع فوق المتوفر', text: '$list\nخفّض الكمية إلى المتوفر، أو اطلب من المدير.');
      }
      if (!await appConfirm(context, title: 'تجاوز المخزون', text: 'الكميات التالية أكبر من المتوفر بعد الجرد:\n$list\nسيصبح رصيدها 0 ويُسجَّل التجاوز.', confirm: 'تجاوز وإصدار')) return;
    }
    if (!mounted) return;
    final limits = cart.limits();
    final d = bill.disc;
    if (!env.owner && d > limits.allow) {
      beep(Beep.block);
      return appNotice(context, title: limits.allow > 0 ? 'الخصم يتجاوز الحد المسموح' : 'لا يُسمح بخصم على هذه المواد', text: limits.allow > 0 ? 'أعلى خصم مسموح ${money(limits.allow)} د.ع' : null);
    }
    if (env.owner && d > 0 && !limits.unknown && d > limits.allow) {
      if (!await appConfirm(context, title: 'تحذير: بيع بخسارة', text: 'الخصم أعلى من الحد الآمن (${money(limits.allow)} د.ع).', confirm: 'نعم، إصدار بخسارة', cancel: 'رجوع')) return;
    }
    if (!mounted) return;
    final total = bill.total;
    bill.paid = '';
    if (cart.paymentMissing) return appToast(context, 'أدخل المبلغ المدفوع الآن');
    final credit = cart.creditState();
    if (credit.src.isNotEmpty) {
      bill.paid = jsStr(credit.paid);
      if (!await appConfirm(context, title: 'بيع آجل', text: 'المدفوع ${money(credit.paid)} د.ع، والمتبقي ${money(total - credit.paid)} د.ع.\nسيُسجَّل المتبقي ديناً على الزبون، ويلزم إدخال اسمه.', confirm: 'متابعة', cancel: 'رجوع')) return;
      if (!mounted || !await _customerDialog()) return;
    }
    if (!mounted) return;
    bill
      ..customer = _customer.text.trim()
      ..doctor = fmtDoctor(_doctor.text)
      ..notes = _notesField.text.trim();
    try {
      final inv = await app.busy(() => app.issue(bill));
      if (!mounted) return;
      beep(Beep.ok);
      _reset();
      setState(() => _done = inv);
    } on Refused catch (e) {
      if (!mounted) return;
      if (e is SaleNotSynced) {
        beep(Beep.block);
        setState(_reset);
      }
      await appNotice(context, title: e.title, text: e.message);
    }
  }

  // ---- saving an edit ----
  Future<void> _save() async {
    if (_issuing) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _issuing = true);
    try {
      await _saveChecked();
    } on Refused catch (e) {
      if (!mounted) return;
      beep(Beep.block);
      await appNotice(context, title: e.title, text: e.message);
      // what this screen shows is no longer the invoice
      if (mounted && e.message == invoiceChanged) _leave();
    } finally {
      if (mounted) setState(() => _issuing = false);
    }
  }

  void _leave() {
    setState(() => _leaving = true);
    Navigator.pop(context);
  }

  Future<void> _saveChecked() async {
    final app = _app, cart = _cart, bill = _bill, env = cart.env, opened = _edit!;
    bill
      ..customer = _customer.text.trim()
      ..doctor = _doctor.text.trim()
      ..notes = _notesField.text.trim();
    final change = app.previewEdit(opened, bill);
    final total = num0(change['total']), before = invTotalOf(opened);
    final paid = opened['paid'];
    final inFull = paid == null || paid == '';
    final back = (inFull ? before : floatOf(paid)) - total;
    final short = planEdit(opened, bill, env).shortCounted;
    final limits = cart.limits();
    final loss = env.owner && !limits.unknown && bill.disc > limits.allow && bill.disc != floatOf(opened['discount']);
    final text = [
      'الصافي: ${money(total)} د.ع',
      if (back > 0.004) 'أرجِع للزبون ${money(back)} د.ع (لا يُسجَّل تلقائياً)',
      if (inFull && total - before > 0.004) 'على الزبون مبلغ إضافي: ${money(total - before)} د.ع',
      opened['deducted'] == true ? 'سيُصحَّح المخزن بالفرق.' : 'هذه الفاتورة لم تُخصم من المخزن.',
      if (short.isNotEmpty) 'أكبر من المتوفر:\n${[for (final p in short) app.forms.dispName(p)].join('\n')}',
      if (loss) 'تحذير: الخصم أعلى من الحد الآمن',
    ].join('\n');
    if (!await appConfirm(context, title: 'حفظ تعديل الفاتورة؟', text: text, confirm: 'حفظ', cancel: 'رجوع') || !mounted) return;
    final saved = await app.busy(() => app.saveItemEdit(opened, bill));
    if (!mounted) return;
    if (saved) {
      beep(Beep.ok);
      appToast(context, 'حُفظ تعديل الفاتورة');
    } else {
      await appNotice(context, title: 'لم يصل ردّ الخادم', text: 'سيتأكد التطبيق من حفظ التعديل ويخبرك. لا تُعِده الآن.');
    }
    if (mounted) _leave();
  }

  Future<void> _abandon() async {
    if (!await appConfirm(context, title: 'إلغاء التعديل؟', text: 'ستضيع التغييرات غير المحفوظة.', confirm: 'إلغاء التعديل', cancel: 'رجوع') || !mounted) return;
    _leave();
  }

  Widget _labelled(String label, TextEditingController c) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, maxLines: 1, style: ts(13, FontWeight.w800, textSub)),
          const SizedBox(height: 4),
          AppField(controller: c, hint: label),
        ]),
      );

  /// Instead of the payment box: the paid amount is not changed here.
  Widget _editBox() {
    final inv = _edit!;
    final paid = inv['paid'];
    final credit = !(paid == null || paid == '');
    return _box([
      _labelled('اسم الزبون', _customer),
      _labelled('اسم الطبيب المعالج', _doctor),
      _labelled('ملاحظات', _notesField),
      if (credit) Text('المدفوع ${money(floatOf(paid))} • المتبقي ${money(max<num>(0, _bill.total - floatOf(paid)))} د.ع', maxLines: 1, style: ts(13, FontWeight.w800, goldDark)),
      Text('المدفوع يُغيَّر من «تعديل بيانات الفاتورة»', maxLines: 1, style: ts(12.5, FontWeight.w700, textSub)),
    ]);
  }

  /// A line typed by hand on the web: shown, kept as it is.
  Widget _fixedCard(Map line) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
        child: Row(children: [
          Expanded(child: Text(str(line['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, FontWeight.w800, navy))),
          const SizedBox(width: 8),
          Text('${money(num0(line['qty']))} × ${money(num0(line['price']))}', style: ts(12.5, FontWeight.w700, textSub)),
        ]),
      );

  Future<bool> _customerDialog() async {
    final r = await showDialog<bool>(
      context: context,
      barrierLabel: 'إغلاق',
      builder: (d) => _FormDialog(
        title: 'بيانات الزبون (بيع آجل)',
        confirm: 'إصدار',
        fields: [
          AppField(controller: _customer, hint: 'اسم الزبون', autofocus: true),
          AppField(controller: _doctor, hint: 'اسم الطبيب المعالج'),
          AppField(controller: _notesField, hint: 'ملاحظات'),
        ],
        onConfirm: () {
          if (_customer.text.trim().isEmpty) {
            appToast(d, 'اسم الزبون مطلوب للبيع الآجل');
            return false;
          }
          Navigator.pop(d, true);
          return true;
        },
      ),
    );
    return r == true;
  }

  void _reset() {
    for (final c in [_q, _discount, _percent, _paid, _received, _customer, _doctor, _notesField]) {
      c.clear();
    }
    _info = false;
  }

  Future<void> _clear() async {
    if (!await appConfirm(context, title: 'إلغاء هذه الفاتورة؟', text: 'ستُمسح كل المواد والخصم من الفاتورة الحالية.', confirm: 'نعم، امسح', cancel: 'رجوع')) return;
    if (!mounted) return;
    _cart.clear();
    _reset();
    setState(() {});
  }

  // ---- widgets ----
  Widget _results(AppState s) {
    final q = _q.text.trim();
    final found = s.search(q).take(8).toList();
    if (found.isEmpty) return Padding(padding: const EdgeInsets.all(14), child: Text('لا توجد نتائج', textAlign: TextAlign.center, style: ts(14, FontWeight.w700, textSub)));
    return Column(children: [
      for (final p in found) _result(s, p),
    ]);
  }

  Widget _result(AppState s, Json p) {
    final dates = [for (final b in getBatches(p)) if (truthy(b['e']) && !billExpired(b['e'], s.today)) str(b['e'])]..sort();
    final price = floatOf(p['price']);
    return InkWell(
      key: Key('result-${p['id']}'),
      onTap: () => _add(jsStr(p['id'])),
      child: Container(
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: border))),
        child: Row(children: [
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.forms.dispName(p), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: ts(14.5, FontWeight.w800, navy)),
              Text('${isInStock(p) ? 'المتوفر ${stockLabel(p)}' : 'غير متوفر'}${dates.isEmpty ? '' : '  ينتهي ${expLabel(dates.first)}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, FontWeight.w700, textSub)),
            ]),
          ),
          const SizedBox(width: 10),
          SizedBox(width: 72, child: Text(price > 0 ? money(price) : 'بلا سعر', textAlign: TextAlign.end, maxLines: 1, style: ts(14, FontWeight.w800, priceColor))),
        ]),
      ),
    );
  }

  Widget _card(AppState s, Group g) {
    final cart = _cart;
    final p = s.product('${g.pid}');
    final retail = p != null && hasRetail(p);
    final batches = p == null ? const <({String e, num pr, int av})>[] : cart.batchesFor(p, g.unit);
    final single = g.lines.length == 1;
    Future<void> act(AddResult? r) async {
      _changed();
      await _report(r, g.pid);
      if (mounted) _changed();
    }

    return Container(
      key: Key('line-${g.pid}-${g.unit}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(g.lines.first.name, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: ts(15, FontWeight.w800, navy))),
          const SizedBox(width: 8),
          RoundButton('lu_trash', label: 'حذف المادة', color: danger, size: 34, onTap: () async {
            if (!await appConfirm(context, title: 'حذف المادة من الفاتورة؟', text: g.lines.first.name, confirm: 'حذف')) return;
            cart.remove(g.pid, g.unit);
            _changed();
          }),
        ]),
        if (p != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text('بالمخزن: ${stockLabel(p)}${setupSkip(p, cart.env) ? ' (غير مجرودة)' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, FontWeight.w700, textSub)),
          ),
        for (var i = 0; i < g.lines.length; i++) _batchRow(s, g, i, batches),
        const SizedBox(height: 8),
        Row(children: [
          if (retail && !sellLocked(p)) ...[
            for (final u in const ['pack', 'part']) ...[
              ChoiceBox(u == 'pack' ? 'علبة' : subTypeOf(p), on: g.unit == u, onTap: g.unit == u ? () {} : () => act(cart.setUnit(g.pid, g.unit, u))),
              const SizedBox(width: 4),
            ],
          ],
          const Spacer(),
          RoundButton('lu_minus', label: 'إنقاص', size: 36, onTap: g.qty > 1 ? () => act(cart.step(g.pid, g.unit, -1)) : null),
          GestureDetector(
            onTap: () => _askQty(g, act),
            child: SizedBox(width: 44, child: Text(money(g.qty), key: Key('qty-${g.pid}'), textAlign: TextAlign.center, style: ts(17, FontWeight.w800, navy))),
          ),
          RoundButton('lu_plus', label: 'زيادة', size: 36, onTap: () => act(cart.step(g.pid, g.unit, 1))),
        ]),
        const SizedBox(height: 8),
        // the price keeps its place
        Row(children: [
          Text(single ? '${money(g.lines.first.price)} × ${money(g.qty)}' : '', style: ts(12.5, FontWeight.w700, textSub)),
          const Spacer(),
          Text('${money(g.total)} د.ع', style: ts(16, FontWeight.w800, priceColor)),
        ]),
      ]),
    );
  }

  Widget _batchRow(AppState s, Group g, int i, List<({String e, num pr, int av})> batches) {
    final it = g.lines[i];
    final at = batches.indexWhere((b) => b.e == it.exp && b.pr == it.bpr);
    if (batches.isEmpty || (batches.length == 1 && it.exp.isEmpty && it.bpr == 0 && g.lines.length == 1)) return const SizedBox.shrink();
    final days = it.exp.isEmpty ? null : expiryDaysOf(it.exp, s.today);
    final warn = days != null && days <= 90;
    void move(int d) {
      if (!_cart.batchStep(g.pid, g.unit, i, d)) appToast(context, 'لا يوجد متاح في هذه الدفعة');
      _changed();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        if (batches.length > 1) RoundButton('lu_chevron_right', label: 'الدفعة السابقة', size: 32, onTap: at > 0 ? () => move(-1) : null),
        const SizedBox(width: 4),
        Expanded(
          child: GestureDetector(
            key: Key('batch-${g.pid}-$i'),
            onTap: () => _split(g),
            child: Container(
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: warn ? const Color(0xFFFEF3C7) : soft, borderRadius: BorderRadius.circular(8), border: Border.all(color: warn ? amber : border)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${expLabel(it.exp)}   ${g.lines.length == 1 && at >= 0 ? 'متاح ${batches[at].av}' : '× ${money(it.qty)}'}${it.bpr > 0 ? '   ${money(it.price)} د.ع' : ''}',
                  maxLines: 1,
                  style: ts(13, FontWeight.w800, warn ? const Color(0xFF92400E) : navy),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        if (batches.length > 1) RoundButton('lu_chevron_left', label: 'الدفعة التالية', size: 32, onTap: at >= 0 && at < batches.length - 1 ? () => move(1) : null),
      ]),
    );
  }

  Future<void> _askQty(Group g, Future<void> Function(AddResult?) act) async {
    final c = TextEditingController(text: money(g.qty).replaceAll(',', ''));
    final v = await showDialog<String>(
      context: context,
      barrierLabel: 'إغلاق',
      builder: (d) => _FormDialog(
        title: 'العدد',
        confirm: 'حفظ',
        fields: [AppField(controller: c, hint: 'العدد', keyboard: TextInputType.number, autofocus: true)],
        onConfirm: () {
          Navigator.pop(d, c.text);
          return true;
        },
      ),
    );
    if (v != null && mounted) await act(_cart.setQty(g.pid, g.unit, v));
  }

  Future<void> _split(Group g) async {
    final s = _app, cart = _cart;
    final p = s.product('${g.pid}');
    if (p == null) return;
    final available = cart.batchesFor(p, g.unit);
    final rows = <({String e, num pr}), num>{for (final b in available) (e: b.e, pr: b.pr): 0};
    for (final l in g.lines) {
      rows[(e: l.exp, pr: l.bpr)] = (rows[(e: l.exp, pr: l.bpr)] ?? 0) + l.qty;
    }
    final avail = {for (final b in available) (e: b.e, pr: b.pr): b.av};
    final result = await showDialog<bool>(
      context: context,
      barrierLabel: 'إغلاق',
      builder: (d) => StatefulBuilder(
        builder: (d, set) => _FormDialog(
          title: 'الدفعات (تاريخ النفاذ)',
          confirm: 'حفظ التعديل',
          fields: [
            for (final k in rows.keys)
              Row(children: [
                Expanded(
                  child: Text(
                    '${expLabel(k.e)}${k.pr > 0 ? '  ${money(k.pr)} د.ع' : ''}  متاح ${avail[k] ?? 0}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts(13, FontWeight.w700, navy),
                  ),
                ),
                RoundButton('lu_minus', label: 'إنقاص', size: 32, onTap: rows[k]! > 0 ? () => set(() => rows[k] = tidy(max<num>(0, rows[k]! - 1))) : null),
                SizedBox(width: 34, child: Text(money(rows[k]!), textAlign: TextAlign.center, style: ts(15, FontWeight.w800, navy))),
                RoundButton('lu_plus', label: 'زيادة', size: 32, onTap: !sgBlock(p, cart.env) || rows[k]! < (avail[k] ?? 0) ? () => set(() => rows[k] = tidy(rows[k]! + 1)) : null),
              ]),
          ],
          onConfirm: () {
            if (rows.values.every((n) => n <= 0)) return false;
            Navigator.pop(d, true);
            return true;
          },
        ),
      ),
    );
    if (result != true || !mounted) return;
    cart.split(g.pid, g.unit, [for (final e in rows.entries) (e: e.key.e, pr: e.key.pr, n: e.value)]);
    _changed();
  }

  Widget _box(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _discountBox(AppState s) {
    final cart = _cart, bill = _bill;
    final sub = bill.sub, disc = bill.disc, limits = cart.limits();
    final owner = cart.env.owner;
    final chips = <(String, String, int)>[
      ('0', 'بلا خصم', 0),
      for (final k in [5, 10, 15, 20]) ('$k', '$k٪', cart.discForPct(sub, k)),
      if (cart.costChip) ('cost', 'برأس المال', cart.discForCost(sub)),
    ];
    final over = disc > limits.allow && !limits.unknown;
    final eligible = cart.roundEligible().isNotEmpty;
    return _box([
      Text('الخصم', style: ts(13, FontWeight.w800, textSub)),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (k, label, d) in chips)
          ChoiceBox(label, on: k == '0' ? disc == 0 : (d > 0 && disc == d), onTap: k == '0' || (d > 0 && (owner || d <= limits.allow)) ? () => _setDiscount(d) : null),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          flex: 3,
          child: AppField(controller: _discount, hint: 'مبلغ الخصم', keyboard: TextInputType.number, onChanged: (v) {
            cart.setDiscount(max<num>(0, floatOf(v)));
            _syncPercent();
            setState(() {});
          }),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: AppField(controller: _percent, hint: 'نسبة ٪', keyboard: TextInputType.number, onChanged: (v) => _setDiscount(cart.discForPct(bill.sub, floatOf(v)), percentToo: false)),
        ),
      ]),
      if (cart.discountShown) ...[
        const SizedBox(height: 8),
        ChoiceBox(
          limits.unknown
              ? 'أعلى خصم غير محسوب لبعض المواد (لا كلفة)'
              : 'أعلى خصم بدون خسارة: ${sub > 0 ? money(jsRound(cart.discForMax(sub, limits.allow) / sub * 1000) / 10) : 0}٪ (${money(cart.discForMax(sub, limits.allow))} د.ع)',
          onTap: limits.unknown ? null : () => _setDiscount(cart.discForMax(sub, limits.allow)),
        ),
      ],
      if (disc > 0 && !limits.unknown)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: over ? danger : okGreen)),
            const SizedBox(width: 6),
            Text(over ? (owner ? 'خسارة: الخصم أعلى من الحد الآمن' : 'يتجاوز الحد المسموح') : 'خصم آمن', style: ts(12.5, FontWeight.w800, over ? const Color(0xFFB91C1C) : const Color(0xFF15803D))),
          ]),
        ),
      if (_edit == null && (cart.roundActive || eligible)) ...[
        const SizedBox(height: 8),
        ChoiceBox(cart.roundActive ? 'إلغاء التسوية' : 'تسوية السعر', on: cart.roundActive, onTap: () {
          cart.roundToggle();
          _discount.text = bill.discount;
          _syncPercent();
          setState(() {});
        }),
      ],
    ]);
  }

  Widget _switchRow(String label, bool value, ValueChanged<bool> onChanged) => SizedBox(
        height: 40,
        child: Row(children: [
          Expanded(child: Text(label, maxLines: 1, style: ts(14, FontWeight.w800, navy))),
          Switch(value: value, onChanged: onChanged),
        ]),
      );

  Widget _payBox() {
    final total = _bill.total;
    final cart = _cart;
    final received = cart.received.trim().isEmpty ? null : floatOf(cart.received);
    final state = cart.creditState();
    void receive(String v) => setState(() => _received.text = cart.received = v);
    return _box([
      _switchRow('بيع آجل', cart.credit, (v) => setState(() {
            cart.credit = v;
            if (!v) {
              cart.zero = false;
              _paid.text = cart.paidNow = '';
            }
          })),
      if (cart.credit) ...[
        _switchRow('لم يُدفع شيء (كامل المبلغ آجل)', cart.zero, (v) => setState(() {
              cart.zero = v;
              if (v) _paid.text = cart.paidNow = '';
            })),
        if (!cart.zero) AppField(controller: _paid, hint: 'المدفوع الآن (د.ع)', keyboard: TextInputType.number, onChanged: (v) => setState(() => cart.paidNow = v)),
      ],
      if (state.src.isNotEmpty || (cart.credit && cart.paidNow.trim().isNotEmpty))
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            state.src.isNotEmpty ? 'المتبقي آجل: ${money(total - state.paid)} د.ع${state.src == 'calc' ? ' (من المبلغ المستلم في الحاسبة)' : ''}' : 'المبلغ المدفوع يغطي الصافي كاملاً، فلا يُعدّ البيع آجلاً',
            style: ts(12.5, FontWeight.w800, goldDark),
          ),
        ),
      _switchRow('حاسبة الباقي', cart.calc, (v) => setState(() {
            cart.calc = v;
            _received.text = cart.received = '';
          })),
      if (cart.calc) ...[
        AppField(controller: _received, hint: 'المبلغ المستلم', keyboard: TextInputType.number, onChanged: (v) => setState(() => cart.received = v)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final n in _notes) ChoiceBox(money(n), onTap: () => receive(jsStr(tidy(floatOf(cart.received) + n)))),
          ChoiceBox('مطابق', onTap: () => receive(jsStr(tidy(total)))),
          ChoiceBox('مسح', onTap: () => receive('')),
        ]),
        if (received != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              received >= total ? 'الباقي للزبون: ${money(received - total)} د.ع' : 'ناقص ${money(total - received)} د.ع، سيُسجَّل المتبقي آجلاً عند الإصدار.',
              style: ts(15, FontWeight.w800, received >= total ? const Color(0xFF15803D) : const Color(0xFFB91C1C)),
            ),
          ),
      ],
      _switchRow('بيانات الفاتورة', _info, (v) => setState(() => _info = v)),
      if (_info) ...[
        AppField(controller: _customer, hint: 'اسم الزبون'),
        const SizedBox(height: 6),
        AppField(controller: _doctor, hint: 'اسم الطبيب المعالج'),
        const SizedBox(height: 6),
        AppField(controller: _notesField, hint: 'ملاحظات'),
      ],
    ]);
  }

  Widget _doneView(Json inv) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Ic('lu_circle_check', size: 72, color: okGreen),
            const SizedBox(height: 12),
            Text('صدرت الفاتورة', style: ts(22, FontWeight.w800, navy)),
            const SizedBox(height: 6),
            Text(str(inv['no']), textDirection: TextDirection.ltr, style: ts(15, FontWeight.w800, textSub)),
            const SizedBox(height: 6),
            Text('${money(num0(inv['total']))} د.ع', style: ts(26, FontWeight.w800, priceColor)),
            const SizedBox(height: 22),
            Row(children: [
              Expanded(child: AppButton('طباعة', key: const Key('done-print'), color: soft, textColor: navy, onTap: () => printInvoice(context, inv))),
              const SizedBox(width: 10),
              Expanded(child: AppButton('مشاركة PDF', key: const Key('done-share'), color: okGreen, onTap: () => exportInvoice(context, inv, PrintAction.share))),
            ]),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: AppButton('فاتورة جديدة', onTap: () => setState(() => _done = null))),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final done = _done;
    final cart = _cart;
    final searching = _q.text.trim().isNotEmpty;
    final groups = groupsOf(cart.bill, cart.env);
    final edit = _edit;
    final fixed = edit == null ? const <(int, Map)>[] : fixedLines(edit);
    final filled = groups.isNotEmpty || fixed.isNotEmpty;
    return PopScope(
      // back is one step: close the search first; nothing while issuing; an
      // unsaved edit is asked about
      canPop: !searching && !_issuing && (_leaving || !_dirty),
      onPopInvokedWithResult: (popped, _) {
        if (popped || _issuing) return;
        if (searching) {
          setState(_q.clear);
        } else {
          _abandon();
        }
      },
      child: Scaffold(
        body: AbsorbPointer(
          absorbing: _issuing,
          child: Column(children: [
          AppHeader(
            title: edit == null ? 'شاشة البيع' : 'تعديل الفاتورة',
            icon: 'tile_pos',
            brand: false,
            trailing: edit != null
                ? GestureDetector(onTap: () => Navigator.maybePop(context), child: Text('رجوع', style: ts(13, FontWeight.w800, const Color(0xFFFCA5A5))))
                : (groups.isNotEmpty && done == null
                    ? GestureDetector(onTap: _clear, child: Text('إلغاء الفاتورة', style: ts(13, FontWeight.w800, const Color(0xFFFCA5A5))))
                    : null),
          ),
          const PendingBar(),
          if (!s.sellingOn)
            Container(
              width: double.infinity,
              height: 30,
              alignment: Alignment.center,
              color: const Color(0xFFE2E8F0),
              child: Text('البيع غير مفعّل على هذا الهاتف (للتجربة فقط)', maxLines: 1, style: ts(13, FontWeight.w800, navy)),
            ),
          if (done != null)
            Expanded(child: _doneView(done))
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(children: [
                Expanded(child: AppField(controller: _q, hint: 'باركود أو اسم', onChanged: (_) => setState(() {}), onSubmitted: _enter)),
                const SizedBox(width: 8),
                RoundButton('barcode_btn', label: 'مسح باركود', size: 48, onTap: _scan),
              ]),
            ),
            Expanded(
              child: !s.ready
                  ? Center(child: Text('بانتظار اكتمال المزامنة', style: ts(14, FontWeight.w700, textSub)))
                  : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), children: [
                      if (searching)
                        _results(s)
                      else if (!filled)
                        Padding(padding: const EdgeInsets.all(30), child: Text('امسح باركود أو اكتب اسم المادة للبدء', textAlign: TextAlign.center, style: ts(15, FontWeight.w700, textSub)))
                      else ...[
                        for (final g in groups) _card(s, g),
                        for (final f in fixed) _fixedCard(f.$2),
                        _discountBox(s),
                        if (edit == null) _payBox() else _editBox(),
                      ],
                    ]),
            ),
            if ((filled || edit != null) && !searching)
              Container(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 8 + MediaQuery.paddingOf(context).bottom),
                decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: border))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(cart.bill.disc > 0 ? 'الصافي (خصم ${money(cart.bill.disc)})' : 'المجموع', maxLines: 1, style: ts(12, FontWeight.w700, textSub)),
                      Text('${money(cart.bill.total)} د.ع', key: const Key('total'), maxLines: 1, style: ts(22, FontWeight.w800, priceColor)),
                    ]),
                  ),
                  if (edit == null)
                    SizedBox(width: 130, child: AppButton('إصدار', key: const Key('issue'), onTap: s.sellingOn && s.canSell && !_issuing ? _issue : null))
                  else
                    SizedBox(width: 150, child: AppButton('حفظ التعديل', key: const Key('save-edit'), onTap: s.ready && s.mayEdit(edit) && !_issuing ? _save : null)),
                ]),
              ),
          ],
        ]),
        ),
      ),
    );
  }
}

/// A small dialog with fields and two buttons.
class _FormDialog extends StatelessWidget {
  const _FormDialog({required this.title, required this.confirm, required this.fields, required this.onConfirm});
  final String title, confirm;
  final List<Widget> fields;
  final bool Function() onConfirm;

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, textAlign: TextAlign.center, style: ts(17, FontWeight.w800, navy)),
              for (final f in fields) Padding(padding: const EdgeInsets.only(top: 10), child: f),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: AppButton(confirm, onTap: onConfirm)),
                const SizedBox(width: 10),
                Expanded(child: AppButton('رجوع', color: soft, textColor: navy, onTap: () => Navigator.pop(context))),
              ]),
            ]),
          ),
        ),
      );
}
