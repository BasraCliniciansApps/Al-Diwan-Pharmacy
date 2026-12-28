// «تعديل بيانات الفاتورة» (web quickEditInvoice): names, date, notes, discount
// and the paid amount. No items, no stock.
import 'package:flutter/material.dart';

import '../../core/customers.dart';
import '../../core/js.dart';
import '../../core/sale/writes.dart';
import '../app_state.dart';
import '../beep.dart';
import '../selling.dart';
import '../theme.dart';
import '../web/header.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';

class EditDataScreen extends StatefulWidget {
  const EditDataScreen(this.invoice, {super.key});

  /// The server's copy the form was opened on.
  final Json invoice;

  @override
  State<EditDataScreen> createState() => _EditDataScreenState();
}

class _EditDataScreenState extends State<EditDataScreen> {
  late final DataForm _was = DataForm.of(widget.invoice);
  late final List<String> _date = () {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(_was.date);
    return m == null ? ['', '', ''] : [m[3]!, m[2]!, m[1]!];
  }();
  late final _to = TextEditingController(text: _was.to);
  late final _customer = TextEditingController(text: _was.customer);
  late final _doctor = TextEditingController(text: _was.doctor);
  late final _notes = TextEditingController(text: _was.notes);
  late final _discount = TextEditingController(text: _was.discount);
  late final _paid = TextEditingController(text: _was.paid);
  late final _day = TextEditingController(text: _date[0]);
  late final _month = TextEditingController(text: _date[1]);
  late final _year = TextEditingController(text: _date[2]);
  bool _saving = false, _leaving = false;

  List<TextEditingController> get _all => [_to, _customer, _doctor, _notes, _discount, _paid, _day, _month, _year];

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  DataForm get _form {
    final d = _day.text.trim(), m = _month.text.trim(), y = _year.text.trim();
    // untouched: the stored text, whatever its shape
    final date = [d, m, y].join('/') == _date.join('/') ? _was.date : '$y-${m.padLeft(2, '0')}-${d.padLeft(2, '0')}';
    return DataForm(to: _to.text, customer: _customer.text, doctor: _doctor.text, notes: _notes.text, date: date, discount: _discount.text, paid: _paid.text);
  }

  bool get _dirty => [_to, _customer, _doctor, _notes, _discount, _paid, _day, _month, _year].map((c) => c.text).join('\n') !=
      [_was.to, _was.customer, _was.doctor, _was.notes, _was.discount, _was.paid, ..._date].join('\n');

  void _leave() {
    setState(() => _leaving = true);
    Navigator.pop(context);
  }

  Future<void> _abandon() async {
    if (!await appConfirm(context, title: 'إلغاء التعديل؟', text: 'ستضيع التغييرات غير المحفوظة.', confirm: 'إلغاء التعديل', cancel: 'رجوع') || !mounted) return;
    _leave();
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    final s = AppScope.read(context);
    final inv = widget.invoice, form = _form;
    try {
      // the refusals first, then what the user should know
      final Json change;
      try {
        change = buildDataEdit(invoice: inv, form: form, env: s.saleEnv(), now: s.outbox.serverNow);
      } on SaleBlocked catch (e) {
        throw NotEdited(e.message);
      }
      final total = num0(change['total']);
      final typed = form.paid.trim().isEmpty ? null : floatOf(form.paid);
      final wasFull = inv['paid'] == null || inv['paid'] == '';
      final back = (typed ?? (wasFull ? invTotalOf(inv) : total)) - total;
      final text = [
        'الصافي: ${fmtNum(tidy(total))} د.ع',
        if (back > 0.004) 'أرجِع للزبون ${fmtNum(tidy(back))} د.ع (لا يُسجَّل تلقائياً)',
        if (change['paid'] != '') 'المتبقي آجل: ${fmtNum(tidy(total - num0(change['paid'])))} د.ع',
      ].join('\n');
      if (!await appConfirm(context, title: 'حفظ بيانات الفاتورة؟', text: text, confirm: 'حفظ', cancel: 'رجوع') || !mounted) return;
      final saved = await s.busy(() => s.saveDataEdit(inv, form));
      if (!mounted) return;
      if (saved) {
        beep(Beep.ok);
        appToast(context, 'حُفظت بيانات الفاتورة');
      } else {
        await appNotice(context, title: 'لم يصل ردّ الخادم', text: 'سيتأكد التطبيق من حفظ التعديل ويخبرك. لا تُعِده الآن.');
      }
      if (mounted) _leave();
    } on Refused catch (e) {
      if (!mounted) return;
      beep(Beep.block);
      await appNotice(context, title: e.title, text: e.message);
      if (mounted && e.message == invoiceChanged) _leave();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _label(String text) => Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: Text(text, maxLines: 1, style: ts(13, FontWeight.w800, textSub)));

  List<Widget> _field(String label, TextEditingController c, {Key? key, TextInputType? keyboard, String? hint}) => [
        _label(label),
        AppField(key: key, controller: c, hint: hint ?? label, keyboard: keyboard, onChanged: (_) => setState(() {})),
      ];

  Widget _datePart(String hint, TextEditingController c, int flex) => Expanded(
        flex: flex,
        child: AppField(key: Key('date-$hint'), controller: c, hint: hint, keyboard: TextInputType.number, align: TextAlign.center, onChanged: (_) => setState(() {})),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return PopScope(
      canPop: !_saving && (_leaving || !_dirty),
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_saving) _abandon();
      },
      child: Scaffold(
        body: AbsorbPointer(
          absorbing: _saving,
          child: Column(children: [
            const AppHeader(title: 'بيانات الفاتورة', icon: 'tile_bill', close: HeaderClose.x),
            const PendingBar(),
            Expanded(
              child: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
                ..._field('إلى شركة', _to, key: const Key('edit-to')),
                ..._field('اسم الزبون', _customer, key: const Key('edit-customer')),
                ..._field('اسم الطبيب المعالج', _doctor, key: const Key('edit-doctor')),
                _label('تاريخ الفاتورة (يوم، شهر، سنة)'),
                Row(children: [_datePart('يوم', _day, 1), const SizedBox(width: 8), _datePart('شهر', _month, 1), const SizedBox(width: 8), _datePart('سنة', _year, 2)]),
                ..._field('ملاحظات', _notes, key: const Key('edit-notes')),
                ..._field('الخصم (د.ع)', _discount, key: const Key('edit-discount'), keyboard: TextInputType.number),
                ..._field('المبلغ المدفوع (د.ع)', _paid, key: const Key('edit-paid'), keyboard: TextInputType.number, hint: 'فارغ: مدفوعة كاملة'),
                const SizedBox(height: 8),
                Text('لا يؤثر هذا على المواد ولا على المخزن', textAlign: TextAlign.center, maxLines: 1, style: ts(12.5, FontWeight.w700, textSub)),
                const SizedBox(height: 10),
                AppButton('حفظ', key: const Key('save-data'), onTap: s.ready && s.mayEdit(widget.invoice) && !_saving ? _save : null),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
