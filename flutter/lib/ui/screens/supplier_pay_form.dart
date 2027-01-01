// lgPayForm on the phone: one new «مسدَّد للمذاخر» record, manager only. The
// supplier is chosen, not typed; no edit and no delete here.
import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/supplier_pay.dart';
import '../../data/supplier_pay.dart';
import '../app_state.dart';
import '../theme.dart';
import '../web/header.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';
import 'purchases.dart';

/// What the sending ended in, when the manager must know more than a toast.
Future<void> showPayOutcome(BuildContext context, PaySent sent) async {
  switch (sent) {
    case PaySent.saved:
      appToast(context, 'سُجّل التسديد');
    case PaySent.queued:
      appToast(context, 'محفوظ على الهاتف وبانتظار الرفع');
    case PaySent.notSent:
      await appNotice(context, title: 'لم يُرسل التسديد', text: 'لا يوجد اتصال بالإنترنت.');
    case PaySent.unclear:
      await appNotice(context, title: 'لم يتأكد وصول التسديد', text: 'لا تسجّله مرة ثانية.\nتحقّق منه من تبويب المستحقات.');
    case PaySent.denied:
      await appNotice(context, title: 'رفض الخادم التسديد', text: 'لم يُحفظ شيء.');
  }
}

class SupplierPayScreen extends StatefulWidget {
  const SupplierPayScreen({super.key});
  @override
  State<SupplierPayScreen> createState() => _SupplierPayScreenState();
}

class _SupplierPayScreenState extends State<SupplierPayScreen> {
  final _net = TextEditingController(), _pct = TextEditingController(), _disc = TextEditingController(), _no = TextEditingController(), _note = TextEditingController();

  /// Fixed now: every try of this form is the same record.
  late final String _id;
  late DateTime _date;
  String? _supplier;
  String _by = 'accounts';
  bool _stmt = false, _manual = false, _saving = false, _done = false;

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    _id = newLedgerId(s.outbox.serverNow);
    final now = s.today;
    _date = DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    for (final c in [_net, _pct, _disc, _no, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  PayMath? get _math => supplierPayMath(net: _net.text, pct: _pct.text, disc: _disc.text, manual: _manual);

  /// lgPayCalc: the discount field follows the percent until typed by hand.
  void _calc() {
    if (!_manual) {
      final m = _math;
      _disc.text = m != null && m.disc > 0 ? jsStr(tidy(m.disc)) : '';
    }
    setState(() {});
  }

  String get _iso => '${_date.year}-${'${_date.month}'.padLeft(2, '0')}-${'${_date.day}'.padLeft(2, '0')}';

  void _setDate({int? y, int? m, int? d}) {
    final year = y ?? _date.year, month = m ?? _date.month;
    final last = DateTime(year, month + 1, 0).day;
    final day = d ?? _date.day;
    setState(() => _date = DateTime(year, month, day > last ? last : day));
  }

  Future<void> _cancel() async {
    // Back while the payment is being sent must not look like a cancel
    if (_saving) return;
    if (!await appConfirm(context, title: 'إلغاء التسديد؟', text: 'لم يُحفظ شيء بعد.', confirm: 'نعم، إلغاء', cancel: 'رجوع')) return;
    if (!mounted) return;
    setState(() => _done = true);
    Navigator.pop(context);
  }

  Future<void> _refuse(String text) => appNotice(context, title: 'لم يُحفظ التسديد', text: text);

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final s = AppScope.read(context);
      final why = s.supplierPay.blocked;
      if (why != null) return await _refuse(why);
      final supplier = _supplier;
      if (supplier == null) return await _refuse('اختر المذخر.');
      final math = _math;
      if (math == null) return await _refuse('أدخل المبلغ المسدَّد.');
      // the duplicate warning needs what the server has now, or the phone's copy
      await s.busy(() => s.purchases.refresh(soon: true));
      if (!mounted) return;
      final data = s.purchases.data;
      if (data == null) return await _refuse('لم تُحمَّل المشتريات على هذا الهاتف بعد. اتصل بالإنترنت مرة واحدة.');
      final pay = buildSupplierPay(id: _id, now: s.outbox.serverNow, supplier: supplier, date: _iso, math: math, by: _by, no: _no.text, note: _note.text, stmt: _stmt);
      final waits = s.supplierPay.queue.waiting.any((w) {
        final x = w['pay'] as Map;
        return x['supplier'] == pay['supplier'] && x['date'] == pay['date'] && x['net'] == pay['net'];
      });
      if (waits || samePaymentExists(data, pay)) {
        if (!await appConfirm(context, title: 'تسديد مشابه موجود', text: 'يوجد تسديد للمذخر والتاريخ\nوالمبلغ نفسه. هل تسجّل تسديداً آخر؟', confirm: 'تسجيل آخر', cancel: 'رجوع') || !mounted) return;
      }
      if (!await appConfirm(context, title: 'تأكيد التسديد', text: '$supplier\nالتاريخ: ${_date.day}/${_date.month}/${_date.year}\nالمدفوع: ${fmtNum(pay['net'])} د.ع\nالخصم: ${fmtNum(pay['disc'])} د.ع\nقبل الخصم: ${fmtNum(pay['gross'])} د.ع\nينقص «الرصيد التقديري» فقط.', confirm: 'حفظ', cancel: 'رجوع') || !mounted) return;
      final sent = await s.busy(() => s.supplierPay.send(pay));
      if (!mounted) return;
      // nothing went: the form stays as it is
      if (sent == PaySent.notSent) return await showPayOutcome(context, sent);
      setState(() => _done = true);
      Navigator.pop(context, sent);
    } on StateError catch (e) {
      if (mounted) await _refuse(e.message == 'an unconfirmed payment comes first' ? 'يوجد تسديد معلّق. تحقّق منه أولاً.' : e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: Text(t, maxLines: 1, style: ts(12.5, FontWeight.w800, textSub)));

  Widget _column(String label, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_label(label), field]);

  Widget _field(String key, TextEditingController c, String hint, {bool number = false, ValueChanged<String>? onChanged}) =>
      AppField(key: Key(key), controller: c, hint: hint, ltr: number, keyboard: number ? const TextInputType.numberWithOptions(decimal: true) : null, onChanged: onChanged ?? (_) => setState(() {}));

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    const header = AppHeader(title: 'تسديد لمذخر', icon: 'tile_purch', close: HeaderClose.x);
    final d = s.isOwner ? s.purchases.data : null;
    if (d == null) return const Scaffold(body: Column(children: [header]));
    final names = [for (final n in d.names.values) if (n.trim().isNotEmpty) n]..sort();
    final math = _math;
    final years = [for (var y = s.today.year; y >= s.today.year - 2; y--) y];
    // nothing on the page answers while the save is in flight, the header too
    return AbsorbPointer(absorbing: _saving, child: PopScope(
      canPop: _done,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _cancel();
      },
      child: Scaffold(
        body: Column(children: [
          header,
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 2, 16, 24 + MediaQuery.paddingOf(context).bottom),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _label('المذخر'),
                PickField(key: const Key('pay-who'), label: _supplier ?? 'اختر المذخر', options: [for (final n in names) (n, n)], value: _supplier, onPicked: (v) => setState(() => _supplier = v)),
                _label('التاريخ (يوم / شهر / سنة)'),
                Row(children: [
                  Expanded(child: PickField(key: const Key('pay-day'), label: '${_date.day}', options: [for (var i = 1; i <= DateTime(_date.year, _date.month + 1, 0).day; i++) ('$i', '$i')], value: '${_date.day}', onPicked: (v) => _setDate(d: int.parse(v!)))),
                  const SizedBox(width: 8),
                  Expanded(child: PickField(key: const Key('pay-month'), label: '${_date.month}', options: [for (var i = 1; i <= 12; i++) ('$i', '$i')], value: '${_date.month}', onPicked: (v) => _setDate(m: int.parse(v!)))),
                  const SizedBox(width: 8),
                  Expanded(child: PickField(key: const Key('pay-year'), label: '${_date.year}', options: [for (final y in years) ('$y', '$y')], value: '${_date.year}', onPicked: (v) => _setDate(y: int.parse(v!)))),
                ]),
                _label('المبلغ المسدَّد (الصافي بعد الخصم)'),
                _field('pay-net', _net, 'د.ع', number: true, onChanged: (_) => _calc()),
                Row(children: [
                  Expanded(
                    child: _column('نسبة الخصم %', _field('pay-pct', _pct, '%', number: true, onChanged: (_) {
                      _manual = false;
                      _calc();
                    })),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _column('مبلغ الخصم', _field('pay-disc', _disc, 'د.ع', number: true, onChanged: (_) {
                      _manual = true;
                      _calc();
                    })),
                  ),
                ]),
                const SizedBox(height: 8),
                Text('المبلغ قبل الخصم: ${fmtNum(math?.gross ?? 0)} د.ع', key: const Key('pay-gross'), maxLines: 1, style: ts(14, FontWeight.w800, navy)),
                _label('من سدّد'),
                Row(children: [
                  Expanded(child: ChoiceBox('الحسابات', key: const Key('pay-by-accounts'), on: _by == 'accounts', onTap: () => setState(() => _by = 'accounts'))),
                  const SizedBox(width: 8),
                  Expanded(child: ChoiceBox('أنا', key: const Key('pay-by-me'), on: _by == 'me', onTap: () => setState(() => _by = 'me'))),
                ]),
                _label('رقم الوصل / القيد (اختياري)'),
                _field('pay-no', _no, 'رقم الوصل'),
                _label('ملاحظات'),
                _field('pay-note', _note, 'ملاحظات'),
                const SizedBox(height: 6),
                SizedBox(
                  height: 44,
                  child: Row(children: [
                    Expanded(child: Text('استلمتُ كشف المذخر', maxLines: 1, style: ts(14, FontWeight.w800, navy))),
                    Switch(key: const Key('pay-stmt'), value: _stmt, onChanged: (v) => setState(() => _stmt = v)),
                  ]),
                ),
                Container(
                  key: const Key('pay-warning'),
                  margin: const EdgeInsets.only(top: 6, bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFFF7E6), borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final line in const ['ينقص هذا التسديد «الرصيد التقديري».', 'ولا ينقص «المستحقات».', 'لا تسجّل المبلغ نفسه على قائمة أيضاً.'])
                      FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(line, maxLines: 1, style: ts(13.5, FontWeight.w800, goldDark, 1.7))),
                  ]),
                ),
                Row(children: [
                  Expanded(child: AppButton('حفظ', key: const Key('pay-save'), onTap: _saving ? null : _save)),
                  const SizedBox(width: 10),
                  Expanded(child: AppButton('إلغاء', key: const Key('pay-cancel'), color: soft, textColor: navy, onTap: _saving ? null : _cancel)),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    ));
  }
}
