// «تسديد» on one purchase list, or over a supplier's lists oldest first
// (puPay / puPaySupplier). Manager only.
import 'package:flutter/material.dart';

import '../../core/customers.dart' show parseAmount;
import '../../core/js.dart';
import '../../core/list_pay.dart';
import '../../core/purchases.dart';
import '../../data/list_pay.dart';
import '../app_state.dart';
import '../theme.dart';
import '../web/header.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';
import 'purchases.dart';

const _tooMany = 'سدّد مبلغاً أصغر (بحدود $maxPayLists قائمة في المرة).';

Future<void> showListPayOutcome(BuildContext context, ListSent sent) async {
  Future<void> nothing(String title, String text) => appNotice(context, title: title, text: text);
  switch (sent) {
    case ListSent.saved:
      appToast(context, 'سُجّل التسديد');
    case ListSent.queued:
      appToast(context, 'محفوظ على الهاتف وبانتظار الرفع');
    case ListSent.notSent:
      await nothing('لم يُرسل التسديد', 'لا يوجد اتصال بالإنترنت.');
    case ListSent.unclear:
      await nothing('لم يتأكد وصول التسديد', 'لا تسجّله مرة ثانية.\nتحقّق منه من تبويب المستحقات.');
    case ListSent.denied:
      await nothing('رفض الخادم التسديد', 'لم يُحفظ شيء.');
    case ListSent.missing:
      await nothing('القائمة لم تعد موجودة', 'لم يُحفظ شيء.');
    case ListSent.cancelled:
      await nothing('القائمة ملغاة', 'لم يُحفظ شيء.');
    case ListSent.tooMuch:
      await nothing('المتبقي تغيّر', 'لم يُحفظ شيء.\nراجع المتبقي ثم سجّل من جديد.');
    case ListSent.tooMany:
      await nothing('المبلغ يشمل قوائم كثيرة', 'لم يُرسل شيء.\n$_tooMany');
  }
}

/// Opens the form, tells what happened and reads again.
Future<void> openListPay(BuildContext context, {required String supplier, String? listId}) async {
  final s = AppScope.read(context);
  final sent = await Navigator.push(context, MaterialPageRoute<ListSent>(builder: (_) => ListPayScreen(supplier: supplier, listId: listId)));
  if (sent == null || !context.mounted) return;
  await showListPayOutcome(context, sent);
  if (sent != ListSent.unclear) await s.busy(() => s.purchases.refresh(soon: true));
}

class ListPayScreen extends StatefulWidget {
  const ListPayScreen({super.key, required this.supplier, this.listId});

  /// The supplier's key; [listId] null: over all that supplier's lists.
  final String supplier;
  final String? listId;
  @override
  State<ListPayScreen> createState() => _ListPayScreenState();
}

class _ListPayScreenState extends State<ListPayScreen> {
  final _amount = TextEditingController();

  /// Fixed now: every try of this form is the same payment.
  late final String _pid;
  bool _saving = false, _done = false;

  List<Json> _lists(PurData d) {
    if (widget.listId == null) return owingLists(d, widget.supplier);
    final r = d.list(widget.listId!);
    return r != null && d.remaining(r) > 0 ? [r] : const [];
  }

  double _owed(PurData d) => _lists(d).fold(0.0, (s, r) => s + d.remaining(r));

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    _pid = newPayPid(s.outbox.serverNow);
    final d = s.purchases.data;
    if (d != null) _amount.text = jsStr(tidy(_owed(d)));
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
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
      final why = s.listPay.blocked;
      if (why != null) return await _refuse(why);
      final amount = parseAmount(_amount.text);
      if (!(amount > 0)) return await _refuse('أدخل المبلغ.');
      // on what the server holds now, or the phone's copy
      await s.busy(() => s.purchases.refresh(soon: true));
      if (!mounted) return;
      final d = s.purchases.data;
      if (d == null) return await _refuse('لم تُحمَّل المشتريات على هذا الهاتف بعد. اتصل بالإنترنت مرة واحدة.');
      // the remaining amounts do not count what still waits on the phone
      if (s.listPay.queue.waiting.any((w) => puKey((w['pay'] as Map)['supplier']) == widget.supplier)) return await _refuse('لهذا المذخر تسديد بانتظار الرفع. يُسجَّل التالي بعده.');
      final lists = _lists(d);
      if (lists.isEmpty) return await _refuse('لا يوجد مبلغ متبقٍ.');
      if (amount > _owed(d) + 1e-6) return await _refuse('المبلغ أكبر من المتبقي.');
      final shares = spreadPayment(d, lists, amount);
      if (shares.length > maxPayLists) return await _refuse(_tooMany);
      final name = d.names[widget.supplier] ?? str(lists.first['supplier']);
      final on = shares.length == 1 ? 'على القائمة ${shares.first.no}' : 'موزّعاً على ${shares.length} قوائم';
      if (!await appConfirm(context, title: 'تأكيد التسديد', text: '$name\nالتاريخ: ${s.today.day}/${s.today.month}/${s.today.year}\nالمبلغ: ${fmtNum(amount)} د.ع\n$on', confirm: 'حفظ', cancel: 'رجوع') || !mounted) return;
      final sent = await s.busy(() => s.listPay.send(buildListPay(pid: _pid, today: s.today, supplier: name, shares: shares)));
      if (!mounted) return;
      // nothing went: the form stays as it is
      if (sent == ListSent.notSent) return await showListPayOutcome(context, sent);
      setState(() => _done = true);
      Navigator.pop(context, sent);
    } on StateError catch (e) {
      if (mounted) await _refuse(e.message == 'an unconfirmed payment comes first' ? 'يوجد تسديد معلّق. تحقّق منه أولاً.' : e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _box(List<Widget> children, [Color color = Colors.white]) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    const header = AppHeader(title: 'تسديد على القوائم', icon: 'tile_purch', close: HeaderClose.x);
    final d = s.isOwner ? s.purchases.data : null;
    if (d == null) return const Scaffold(body: Column(children: [header]));
    final lists = _lists(d);
    final typed = parseAmount(_amount.text);
    final shares = typed > 0 ? spreadPayment(d, lists, typed) : const <ListShare>[];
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
            child: ListView(padding: EdgeInsets.fromLTRB(16, 10, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
              _box([
                pair('المذخر', d.names[widget.supplier] ?? ''),
                pair('المتبقي', '${money(_owed(d))} د.ع', key: const Key('lp-owed')),
              ]),
              AppField(key: const Key('lp-amount'), controller: _amount, hint: 'المبلغ (د.ع)', ltr: true, keyboard: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {})),
              const SizedBox(height: 10),
              if (shares.isNotEmpty) _box([for (final x in shares) pair('القائمة ${x.no.isEmpty ? '—' : x.no}', money(x.amount))]),
              _box([
                for (final line in const ['ينقص «المستحقات» و«الرصيد التقديري».', 'حدّث التطبيق على بقية الأجهزة أولاً.', 'لا تسجّل المبلغ نفسه للمذخر أيضاً.'])
                  FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(line, maxLines: 1, style: ts(13.5, FontWeight.w800, goldDark, 1.7))),
              ], const Color(0xFFFFF7E6)),
              Row(children: [
                Expanded(child: AppButton('حفظ', key: const Key('lp-save'), onTap: _saving ? null : _save)),
                const SizedBox(width: 10),
                Expanded(child: AppButton('إلغاء', key: const Key('lp-cancel'), color: soft, textColor: navy, onTap: _saving ? null : _cancel)),
              ]),
            ]),
          ),
        ]),
      ),
    ));
  }
}
