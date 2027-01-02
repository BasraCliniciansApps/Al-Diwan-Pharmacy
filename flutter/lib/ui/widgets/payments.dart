// Recording debt payments, and operations that need someone's decision.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/customers.dart';
import '../../core/js.dart';
import '../../core/new_item.dart';
import '../../data/outbox.dart';
import '../app_state.dart';
import '../../data/write_queue.dart';
import '../selling.dart';
import '../../core/print/document.dart';
import '../../core/reports.dart';
import '../web/css.dart';
import '../web/header.dart';
import '../theme.dart';
import 'common.dart';
import 'selling.dart';

String money(Object? n) => fmtNum(tidy(num0(n)));

/// The amount dialog, prefilled with all that is owed. Null: given up.
Future<double?> _askAmount(BuildContext context, {required String title, required double owed, required String note, required String confirm}) => showDialog<double>(
      context: context,
      barrierLabel: 'إغلاق',
      builder: (_) => _AmountDialog(title: title, owed: owed, note: note, confirm: confirm),
    );

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.title, required this.owed, required this.note, required this.confirm});
  final String title, note, confirm;
  final double owed;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final _c = TextEditingController(text: jsStr(tidy(widget.owed)));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _ok() {
    final v = parseAmount(_c.text);
    if (v > 0) Navigator.pop(context, v);
  }

  // the web's window: a navy head, the amount, the two buttons
  @override
  Widget build(BuildContext context) {
    OutlineInputBorder line(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c));
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 8),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            height: 68.8,
            color: wNavy,
            child: CustomPaint(
              painter: const WebOrnament(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Align(alignment: AlignmentDirectional.centerStart, child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: cssRuqaa(19.2, Colors.white, 30))),
              ),
            ),
          ),
          Container(height: 1.5, color: wGoldLine),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 25),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(widget.note, textAlign: TextAlign.center, style: css(14, FontWeight.w400, wSub, 24.5)),
              const SizedBox(height: 1),
              SizedBox(
                height: 46,
                child: TextField(
                  key: const Key('pay-amount'),
                  controller: _c,
                  autofocus: true,
                  expands: true,
                  maxLines: null,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.right,
                  textAlignVertical: TextAlignVertical.center,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: css(16, FontWeight.w400, wNavy),
                  decoration: InputDecoration(isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 12), enabledBorder: line(wSoftLine), focusedBorder: line(wNavy)),
                ),
              ),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(child: Box(key: const Key('pay-cancel'), height: 46, color: const Color(0xFFEEF1F6), radius: 12, onTap: () => Navigator.pop(context), child: Text('إلغاء', style: css(15.2, FontWeight.w800, wSec, 22.8)))),
                const SizedBox(width: 8),
                Expanded(child: Box(key: const Key('pay-ok'), height: 46, color: wPop, radius: 12, onTap: _ok, child: Text(widget.confirm, maxLines: 1, style: css(15.2, FontWeight.w800, Colors.white, 22.8)))),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

Future<void> _record(BuildContext context, String customer, List<PayPart> parts) async {
  final s = AppScope.read(context);
  try {
    final r = await s.busy(() => s.pay(customer, parts));
    if (!context.mounted) return;
    if (r.failed) {
      await appNotice(context, title: 'دفعة لم تُسجَّل كاملة', text: r.message);
    } else {
      appToast(context, r.message);
    }
  } on Refused catch (e) {
    if (context.mounted) await appNotice(context, title: 'لم تُسجَّل الدفعة', text: e.message);
  }
}

/// cuPay: one amount spread over the oldest invoices, then confirmed.
Future<void> payCustomer(BuildContext context, String key) async {
  final s = AppScope.read(context);
  final g = s.customers[key];
  if (g == null || !(g.owed > 0)) return;
  final input = await _askAmount(context,
      title: 'تسديد دفعة — ${g.name}', owed: g.owed, note: 'المتبقي على الزبون: ${money(g.owed)} د.ع\nتُوزَّع الدفعة على أقدم الفواتير أولاً.', confirm: 'متابعة');
  if (input == null || !context.mounted) return;
  // what is owed now, after anything that arrived while typing
  final now = s.customers[key];
  if (now == null) return;
  final plan = cuAllocate(now, input);
  if (!(plan.amount > 0) || plan.parts.isEmpty) return;
  final ok = await appConfirm(context,
      title: 'تأكيد تسجيل الدفعة',
      text: 'سيُسجَّل ${money(plan.amount)} د.ع موزَّعاً على:\n${[for (final p in plan.parts) '${str(p.invoice['no'])}  :  ${money(p.take)}'].join('\n')}',
      confirm: 'تسجيل الدفعة');
  if (!ok || !context.mounted) return;
  await _record(context, now.name, plan.parts);
}

/// payDebt: a payment on one invoice.
Future<void> payInvoice(BuildContext context, Json invoice) async {
  final rem = invRemaining(invoice);
  if (!(rem > 0)) return;
  final input = await _askAmount(context, title: 'تسديد دفعة — ${str(invoice['no'])}', owed: rem, note: 'المتبقي: ${money(rem)} د.ع', confirm: 'تسجيل الدفعة');
  if (input == null || !context.mounted) return;
  final amount = singlePay(invoice, input);
  if (!(amount > 0)) return;
  await _record(context, cuNameOf(invoice), [(invoice: invoice, take: amount)]);
}

/// What a stock change asked for, on one line.
String stockAsked(OutboxOp o) {
  final i = o.intent;
  if (i['type'] == 'new') {
    final item = i['item'] as Map;
    return 'سعر ${jsStr(item['price'])} د.ع';
  }
  if (i['type'] == 'receive') {
    final r = i['receive'] as Map;
    final parts = intOf(r['l']) > 0 ? ' + ${intOf(r['l'])} أجزاء' : '';
    return 'المستلم: ${intOf(r['q'])} عبوة$parts';
  }
  if (i['type'] == 'card') return 'مخزن المادة من بطاقة البيع';
  if (i['type'] == 'quick') {
    final d = intOf(i['dq']);
    return d > 0 ? 'زيادة $d عبوة' : 'إنقاص ${-d} عبوة';
  }
  if (i['type'] == 'count') return 'تصحيح الرصيد (${(i['rows'] as List).length} دفعة)';
  final e = i['edit'] as Map;
  return [
    if (e.containsKey('price')) 'السعر ${jsStr(e['price'])}',
    if (e.containsKey('part')) 'سعر الجزء',
    if (e.containsKey('barcode')) 'باركود',
    if (e.containsKey('minQty')) 'حد التنبيه',
  ].join('، ');
}

/// Stock changes still waiting: listed by item, next to the problems.
List<OutboxOp> waitingStock(AppState s) => [for (final o in s.outbox.ops) if (o.isStock && !o.failed && !s.outbox.isStale(o)) o];

/// Edits whose answer has not come yet.
List<OutboxOp> waitingEdits(AppState s) => [for (final o in s.outbox.ops) if (o.isEdit && !o.failed) o];

/// Operations the server refused, or waiting for more than a day.
List<OutboxOp> problemOps(AppState s) => [for (final o in s.outbox.ops) if (o.failed || s.outbox.isStale(o)) o];

class ProblemCard extends StatelessWidget {
  const ProblemCard(this.op, {super.key, this.web = false});
  final OutboxOp op;

  /// «لم تُزامن» of the invoices page draws a sale the web's way.
  final bool web;

  String get _stockName => switch (op.intent['type']) { 'new' => 'إضافة مادة', 'receive' => 'استلام كمية', 'count' || 'card' || 'quick' => 'تصحيح رصيد', _ => 'تعديل مادة' };

  String _title() => switch (op.kind) {
        'stock' => '$_stockName: ${str(op.data['name'])}',
        'cancel' => 'إلغاء فاتورة ${op.no}',
        'payment' => 'دفعة ${str(op.data['customer'])}',
        'edit' => 'تعديل فاتورة ${op.no}',
        'purchase' => 'قائمة شراء ${op.no}',
        _ => 'فاتورة ${op.no}',
      };

  String get _what => switch (op.kind) { 'stock' => _stockName, 'cancel' => 'عملية الإلغاء ${op.no}', 'payment' => 'الدفعة', _ => 'الفاتورة ${op.no}' };

  String _reason(bool stale) {
    if (op.isPayment) return paymentReport(op);
    if (op.isStock) return _stockReason(stale);
    if (!op.failed) return 'مرّ عليها أكثر من يوم دون إرسال';
    return op.error == 'permission-denied' ? 'رفض الخادم العملية: لا تملك الصلاحية' : (op.error == 'not-found' ? 'رفض الخادم العملية: مادة غير موجودة في المخزن' : 'رفض الخادم العملية (${op.error ?? ''})');
  }

  String _stockReason(bool stale) {
    if (op.isNew) {
      if (!op.failed) return stale ? 'مرّ عليها أكثر من يوم دون إرسال' : 'بانتظار الإرسال. لا تظهر المادة في المخزن ولا تُباع حتى تصل.';
      return switch (op.error) {
        'clash' => 'استُعمل رقم المادة من جهاز آخر، فلم تُضف. «إعادة المحاولة» تحفظها برقم جديد.',
        'barcode' => 'أصبح باركودها مسجَّلاً على مادة أخرى، فلم تُضف. احذف العملية.',
        'permission-denied' => 'رفض الخادم إضافة المادة: لا تملك الصلاحية',
        _ => 'رفض الخادم إضافة المادة (${op.error ?? ''})',
      };
    }
    if (op.failed) {
      return switch (op.error) {
        'changed' => 'تغيّر مخزون المادة أو بياناتها في السحابة قبل وصول التعديل، فلم يُحفظ. احذفه وأعده على الرصيد الحالي.',
        'permission-denied' => 'رفض الخادم التعديل: لا تملك الصلاحية',
        'not-found' => 'رفض الخادم التعديل: المادة غير موجودة في المخزن',
        _ => 'رفض الخادم التعديل (${op.error ?? ''})',
      };
    }
    if (!stale) return 'بانتظار الإرسال';
    if (op.intent['type'] == 'quick') return 'مرّ عليه أكثر من يوم دون إرسال. عند إرساله يُطبَّق التغيير على الرصيد الحالي.';
    return op.isReceive ? 'مرّ عليه أكثر من يوم دون إرسال. عند إرساله تُضاف الكمية على الرصيد الحالي.' : 'مرّ عليه أكثر من يوم دون إرسال، فلن يُرسل. احذفه وأعده على الرصيد الحالي.';
  }

  /// What each unsent part of a payment would be added to, as of now.
  Future<String> _nowOwed(AppState s) async {
    final lines = <String>[];
    for (var i = 0; i < op.chunks.length; i++) {
      if (op.done.contains(i)) continue;
      final id = str(op.chunks[i]['inv']), no = str(op.chunks[i]['no']);
      final amount = money((op.chunks[i]['pay'] as Map)['amount']);
      Json? inv;
      var saved = '';
      try {
        inv = await s.remote.getDoc('pharmacy_invoices', id).timeout(const Duration(seconds: 6));
      } catch (_) {
        inv = s.invoices.list.where((x) => x['id'] == id).firstOrNull;
        saved = ' (بحسب المحفوظ على الهاتف)';
      }
      lines.add(inv == null || inv['deleted'] == true
          ? 'الفاتورة $no غير موجودة$saved'
          : (inv['cancelled'] == true ? 'الفاتورة $no ملغاة$saved' : 'المتبقي حالياً على الفاتورة $no: ${money(invRemaining(inv))} د.ع، والدفعة $amount د.ع$saved'));
    }
    return lines.join('\n');
  }

  /// A new item sent a day or more late may meanwhile have been added by
  /// someone else: the items with a similar name are listed.
  String _alike(AppState s) {
    if (!op.isNew || s.clock().millisecondsSinceEpoch - op.createdMs <= staleAfter.inMilliseconds) return '';
    final names = [for (final p in similarNames(str(op.data['name']), s.products)) if (intOf(p['id']) != op.pid) str(p['name'])];
    return names.isEmpty ? '' : '\nمواد مشابهة موجودة، تأكد أنها ليست هي:\n${names.join('\n')}';
  }

  Future<void> _retry(BuildContext context) async {
    final s = AppScope.read(context);
    final owed = op.isPayment ? '\n${await s.busy(() => _nowOwed(s))}' : '';
    if (!context.mounted) return;
    if (!await appConfirm(context, title: 'إرسال العملية؟', text: 'ستُرسل $_what إلى السحابة.$owed${_alike(s)}', confirm: 'إرسال')) return;
    await s.busy(() => s.outbox.retry(op.seq).timeout(const Duration(seconds: 4), onTimeout: () {}));
  }

  String _warning(DiscardState state) {
    if (op.isNew) return 'لن تُضاف هذه المادة، ويضيع ما أُدخل فيها.';
    if (op.isStock) {
      return op.chunks.first['move'] == ''
          ? 'لن يُرسل هذا التعديل بعد الحذف. تأكد بعدها من بيانات المادة.'
          : 'لن يُرسل هذا التعديل أبداً، ولن يتغير المخزون في السحابة. أعده من بطاقة المادة إن لزم.';
    }
    if (op.isPayment) {
      return state == DiscardState.partial
          ? 'وصل جزء من الدفعة إلى السحابة. لن يُرسل الباقي أبداً:\n${paymentReport(op)}'
          : 'لن تُرسل هذه الدفعة أبداً، ولن يتغير دين الزبون في السحابة. راجِع المبلغ المستلم مع الزبون.';
    }
    return state == DiscardState.partial
        ? 'وصل جزء من ${op.no} إلى السحابة وتغيّر به المخزون. لن يُرسل الباقي أبداً، فصحّحه من التطبيق الحالي.'
        : 'لن تُرسل ${op.no} أبداً، ولن يتغير المخزون في السحابة. تأكد أنك سجّلتها بطريقة أخرى.';
  }

  Future<void> _discard(BuildContext context) async {
    final s = AppScope.read(context);
    final navigator = Navigator.of(context);
    final user = s.role?.uid ?? '', owner = s.isOwner;
    // first ask the server what really happened to it
    final state = await s.busy(() => s.outbox.probeDiscard(op.seq, user: user, owner: owner));
    if (!navigator.mounted) return;
    if (state != DiscardState.none && state != DiscardState.partial) return _explain(navigator.context, state);
    final ok = await appConfirm(navigator.context, title: 'حذف العملية من الانتظار؟', text: _warning(state), confirm: op.isStock ? 'حذف' : 'نعم، حُلّت');
    if (!ok) return;
    s.forgetQueue();
    final result = await s.busy(() => s.outbox.discard(op.seq, user: user, owner: owner, expected: state));
    await s.invoices.reload();
    if (navigator.mounted && result != state) await _explain(navigator.context, result);
  }

  Future<void> _explain(BuildContext context, DiscardState state) {
    unawaited(AppScope.read(context).invoices.reload());
    return appNotice(context,
        title: 'لم تُحذف العملية',
        text: switch (state) {
          DiscardState.arrived => 'تبيّن أنها وصلت إلى السحابة كاملة.',
          DiscardState.sending => 'العملية قيد الإرسال الآن، انتظر قليلاً.',
          DiscardState.offline => 'يلزم اتصال بالإنترنت للتأكد من أنها لم تصل.',
          DiscardState.forbidden => 'يحذفها المدير أو من أصدرها.',
          _ => 'تغيّرت حالتها، أعد المحاولة.',
        });
  }

  /// A refused list goes back to «وارد جديد», never over one being typed.
  Future<void> _restore(BuildContext context, AppState s) async {
    final draft = ((op.data['intent'] as Map)['draft'] as Map).cast<String, dynamic>();
    final typing = await s.purchases.readDraft();
    if (typing != null && (typing['items'] as List? ?? const []).isNotEmpty) {
      if (context.mounted) await appNotice(context, title: 'يوجد وارد قيد الإدخال', text: 'احفظه أو امسحه أولاً، ثم استرجع هذه القائمة.');
      return;
    }
    await s.purchases.writeDraft(draft);
    await s.outbox.dismissEdit(op.seq);
    if (context.mounted) await appNotice(context, title: 'استُرجعت القائمة', text: 'افتح «وارد جديد» وراجعها ثم احفظ.');
  }

  /// Nothing to send, or a list that waits to be sent.
  Widget _edit(BuildContext context, AppState s) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: op.failed ? const Color(0xFFFEF2F2) : goldSoft, borderRadius: BorderRadius.circular(14), border: Border.all(color: op.failed ? const Color(0xFFFCA5A5) : gold)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(_title(), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, FontWeight.w800, navy)),
          if (op.failed) ...[
            Text(op.isPurchase ? (op.data['intent'] == null ? 'لم تُحفظ القائمة. المسودة باقية.' : 'لم تُرفع القائمة: ${op.error}') : (op.data['move'] == null ? 'لم يتأكد حفظ التعديل. راجِع الفاتورة.' : 'لم يُحفظ التعديل. أعده إن لزم.'), style: ts(12.5, FontWeight.w700, const Color(0xFFB91C1C))),
            const SizedBox(height: 8),
            if (op.isPurchase && op.data['intent'] != null)
              AppButton('استرجاع القائمة', key: Key('edit-restore-${op.seq}'), color: Colors.white, textColor: navy, onTap: () => _restore(context, s))
            else
              AppButton('حسناً', key: Key('edit-seen-${op.seq}'), color: Colors.white, textColor: navy, onTap: () => s.outbox.dismissEdit(op.seq)),
          ] else
            Text(op.data['intent'] != null ? 'محفوظة على الهاتف وبانتظار الرفع' : 'بانتظار التأكد من حفظه في السحابة', style: ts(12.5, FontWeight.w700, goldDark)),
        ]),
      );

  /// invsync.js invSyncRender: the card of an invoice in «لم تُزامن».
  Widget _webCard(BuildContext context, AppState s, Json inv, {required bool mine, required bool mayDiscard, required bool problem, required bool maySend}) {
    final count = inv['items'] is List ? (inv['items'] as List).length : 0;
    final who = str(inv['customer']).isNotEmpty ? str(inv['customer']) : (str(inv['to']).isNotEmpty ? str(inv['to']) : 'بدون اسم');
    Widget button(String label, VoidCallback? onTap) => Opacity(
          opacity: onTap == null ? .5 : 1,
          child: Box(height: 48, color: Colors.white, border: wSoftLine, radius: 12, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: null, onTap: onTap, child: Center(widthFactor: 1, child: Text(label, maxLines: 1, style: css(13.6, FontWeight.w800, wNavy, 20)))),
        );
    final line = css(12, FontWeight.w400, wMute, 18);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(op.no, maxLines: 1, textDirection: TextDirection.ltr, style: css(14.72, FontWeight.w700, const Color(0xFF111111), 22)),
                const SizedBox(width: 8),
                Flexible(child: Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(14.4, FontWeight.w400, const Color(0xFF111111), 22))),
              ]),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(color: problem ? wRedSoft : const Color(0xFFFFEDD5), borderRadius: BorderRadius.circular(10)),
                child: Text(problem ? (inv['cancelled'] == true ? 'لم تتزامن' : 'لم تنخصم من مخزن السحابة') : 'لم تُرفع للسحابة', maxLines: 1, style: css(12, FontWeight.w800, problem ? wRed : const Color(0xFFC2410C), 22)),
              ),
              const SizedBox(height: 6),
              Text('${dateDMY(inv['date'])} • $count مادة${str(inv['by']).isEmpty ? '' : ' • ${str(inv['by'])}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: line),
              const SizedBox(height: 6),
              Text('السبب: ${_reason(s.outbox.isStale(op))}', style: line),
              if (!mine) Text('أصدرها مستخدم آخر على هذا الهاتف', style: line),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(fmtNum(invTotalOf(inv)), style: css(16.32, FontWeight.w900, wNavy, 24.5)),
            Text('د.ع', style: css(12, FontWeight.w700, wMute, 18)),
          ]),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          if (maySend) ...[button(op.failed ? 'إعادة المحاولة' : 'إرسال الآن', mine ? () => _retry(context) : null), const SizedBox(width: 8)],
          button('تم الحل يدوياً', mayDiscard ? () => _discard(context) : null),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final mine = op.uid == s.role?.uid;
    if (op.isEdit) return _edit(context, s);
    final mayDiscard = (mine || s.isOwner) && !s.outbox.isSending(op.seq);
    final problem = op.failed || s.outbox.isStale(op);
    // a refused or old count is never sent again: only removed
    final maySend = !op.isFinalOnce || !problem;
    if (web && (op.kind == 'sale' || op.kind == 'cancel')) {
      final inv = s.invoiceView.where((i) => i['id'] == op.inv).firstOrNull;
      if (inv != null) return _webCard(context, s, inv, mine: mine, mayDiscard: mayDiscard, problem: problem, maySend: maySend);
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: problem ? const Color(0xFFFEF2F2) : goldSoft, borderRadius: BorderRadius.circular(14), border: Border.all(color: problem ? const Color(0xFFFCA5A5) : gold)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_title(), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, FontWeight.w800, navy)),
        if (op.isStock) Text(stockAsked(op), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, FontWeight.w800, navy)),
        Text(_reason(s.outbox.isStale(op)), style: ts(12.5, FontWeight.w700, problem ? const Color(0xFFB91C1C) : goldDark)),
        if (!mine) Text('أصدرها مستخدم آخر على هذا الهاتف', style: ts(12.5, FontWeight.w700, textSub)),
        const SizedBox(height: 8),
        Row(children: [
          if (maySend) ...[
            Expanded(child: AppButton(op.failed ? 'إعادة المحاولة' : 'إرسال الآن', onTap: mine ? () => _retry(context) : null)),
            const SizedBox(width: 8),
          ],
          Expanded(child: AppButton(op.isStock ? 'حذف العملية' : 'تم حلها يدوياً', color: Colors.white, textColor: navy, onTap: mayDiscard ? () => _discard(context) : null)),
        ]),
      ]),
    );
  }
}

/// Shown while the list may be behind the server.
class StaleBar extends StatelessWidget {
  const StaleBar({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final repo = s.invoices;
    if (repo.loading || (repo.synced && !repo.offline)) return const SizedBox.shrink();
    return Container(
      key: const Key('stale'),
      width: double.infinity,
      height: 28,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      color: const Color(0xFFE2E8F0),
      child: FittedBox(fit: BoxFit.scaleDown, child: Text('لم يصل تحديث من السحابة: المعروض هو المحفوظ على الهاتف', maxLines: 1, style: ts(12.5, FontWeight.w800, navy))),
    );
  }
}

/// Shown while the history is still being downloaded.
class IncompleteBar extends StatelessWidget {
  const IncompleteBar({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (s.invoices.complete) return const SizedBox.shrink();
    return Container(
      key: const Key('incomplete'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      color: const Color(0xFFFEF3C7),
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(incompleteHistory, maxLines: 1, style: ts(13, FontWeight.w800, const Color(0xFF92400E)))),
    );
  }
}

/// «لم تتزامن»: everything that needs someone, and the stock changes on their
/// way. Also for staff without «الصادرة».
class UnsyncedScreen extends StatelessWidget {
  const UnsyncedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    // every problem, a refused sale too: the pending bar counts them all
    final ops = [...problemOps(s), ...waitingStock(s), ...waitingEdits(s)];
    return Scaffold(
      body: Column(children: [
        const AppHeader(title: 'لم تتزامن', icon: 'tile_stock'),
        Expanded(
          child: ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
            for (final o in ops) ProblemCard(o, key: ValueKey(o.seq)),
            for (final q in s.queued.waiting) _KeptCard(q, key: ValueKey(q['id'])),
            if (ops.isEmpty && s.queued.waiting.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text('لا توجد عمليات معلّقة', textAlign: TextAlign.center, style: ts(14, FontWeight.w700, textSub))),
          ]),
        ),
      ]),
    );
  }
}

/// A change kept on the phone (data/write_queue.dart).
class _KeptCard extends StatelessWidget {
  const _KeptCard(this.q, {super.key});
  final Json q;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final why = str(q['error']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: why.isEmpty ? goldSoft : const Color(0xFFFEE2E2), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(WriteQueue.label(q), style: ts(14, FontWeight.w800)),
            Text(why.isEmpty ? 'محفوظ على الهاتف وبانتظار الرفع' : 'لم يُرفع: $why', style: ts(12, FontWeight.w700, textSub)),
          ]),
        ),
        TextButton(
          key: Key('kept-drop-${q['id']}'),
          onPressed: () async {
            if (await appConfirm(context, title: 'حذف هذه العملية قبل رفعها؟', confirm: 'حذف')) await s.queued.discard(str(q['id']));
          },
          child: Text('حذف', style: ts(13, FontWeight.w800, const Color(0xFFB91C1C))),
        ),
      ]),
    );
  }
}
