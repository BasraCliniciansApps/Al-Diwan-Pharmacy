// «الصادرة»: issued invoices, what has not reached the server, and cancelling.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../data/outbox.dart';
import '../app_state.dart';
import '../selling.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';

String _money(Object? n) => fmtNum(tidy(num0(n)));
String _date(Object? iso) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(str(iso));
  return m == null ? str(iso) : '${m.group(3)}/${m.group(2)}/${m.group(1)}';
}

bool _credit(Json inv) => str(inv['paid']).isNotEmpty && num0(inv['paid']) < num0(inv['total']);

/// The synchronisation state of one invoice, as a label and a colour.
(String, Color) syncStateOf(AppState s, String id) {
  final ops = s.outbox.ops.where((o) => o.inv == id);
  if (ops.any((o) => o.failed || s.outbox.isStale(o))) return ('لم تتزامن', danger);
  if (ops.isNotEmpty) return ('بانتظار الإرسال', amber);
  return ('متزامنة', okGreen);
}

class IssuedScreen extends StatefulWidget {
  const IssuedScreen({super.key});
  @override
  State<IssuedScreen> createState() => _IssuedScreenState();
}

class _IssuedScreenState extends State<IssuedScreen> {
  bool _opened = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opened) return;
    _opened = true;
    final s = AppScope.read(context);
    // after the first frame: these notify listeners
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(s.invoices.reload().then((_) => s.invoices.refresh()));
      unawaited(s.outbox.pump());
    });
  }

  String _reason(OutboxOp o) => o.error == 'permission-denied' ? 'رفض الخادم العملية: لا تملك الصلاحية' : (o.error == 'not-found' ? 'رفض الخادم العملية: مادة غير موجودة في المخزن' : 'رفض الخادم العملية (${o.error ?? ''})');

  Widget _problem(AppState s, OutboxOp o) {
    final mine = o.uid == s.role?.uid;
    final mayDiscard = (mine || s.isOwner) && !s.outbox.isSending(o.seq);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFFCA5A5))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${o.kind == 'cancel' ? 'إلغاء فاتورة' : 'فاتورة'} ${o.no}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, FontWeight.w800, navy)),
        Text(o.failed ? _reason(o) : 'مرّ عليها أكثر من يوم دون إرسال', style: ts(12.5, FontWeight.w700, const Color(0xFFB91C1C))),
        if (!mine) Text('أصدرها مستخدم آخر على هذا الهاتف', style: ts(12.5, FontWeight.w700, textSub)),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: AppButton(o.failed ? 'إعادة المحاولة' : 'إرسال الآن', onTap: mine ? () => _retry(o) : null)),
          const SizedBox(width: 8),
          Expanded(child: AppButton('تم حلها يدوياً', color: Colors.white, textColor: navy, onTap: mayDiscard ? () => _discard(o) : null)),
        ]),
      ]),
    );
  }

  Future<void> _retry(OutboxOp o) async {
    final s = AppScope.read(context);
    if (!await appConfirm(context, title: 'إرسال العملية؟', text: 'ستُرسل ${o.kind == 'cancel' ? 'عملية الإلغاء' : 'الفاتورة'} ${o.no} إلى السحابة.', confirm: 'إرسال')) return;
    await s.busy(() => s.outbox.retry(o.seq).timeout(const Duration(seconds: 4), onTimeout: () {}));
  }

  Future<void> _discard(OutboxOp o) async {
    final s = AppScope.read(context);
    final user = s.role?.uid ?? '', owner = s.isOwner;
    // first ask the server what really happened to it
    final state = await s.busy(() => s.outbox.probeDiscard(o.seq, user: user, owner: owner));
    if (!mounted) return;
    if (state != DiscardState.none && state != DiscardState.partial) return _explain(state);
    final ok = await appConfirm(
      context,
      title: 'حذف العملية من الانتظار؟',
      text: state == DiscardState.partial
          ? 'وصل جزء من ${o.no} إلى السحابة وتغيّر به المخزون. لن يُرسل الباقي أبداً، فصحّحه من التطبيق الحالي.'
          : 'لن تُرسل ${o.no} أبداً، ولن يتغير المخزون في السحابة. تأكد أنك سجّلتها بطريقة أخرى.',
      confirm: 'نعم، حُلّت',
    );
    if (!ok || !mounted) return;
    final result = await s.busy(() => s.outbox.discard(o.seq, user: user, owner: owner, expected: state));
    await s.invoices.reload();
    if (mounted && result != state) await _explain(result);
  }

  Future<void> _explain(DiscardState state) {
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

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final problems = [for (final o in s.outbox.ops) if (o.failed || s.outbox.isStale(o)) o];
    final list = s.invoices.list;
    return Scaffold(
      body: Column(children: [
        const AppHeader(title: 'الصادرة', icon: 'tile_bill', brand: false),
        const PendingBar(),
        if (s.invoices.offline)
          Container(width: double.infinity, height: 28, alignment: Alignment.center, color: const Color(0xFFE2E8F0), child: Text('تعذّر الاتصال: المعروض هو المحفوظ على الهاتف', maxLines: 1, style: ts(12.5, FontWeight.w800, navy))),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 20 + MediaQuery.paddingOf(context).bottom),
            itemCount: list.length + problems.length + 1,
            itemBuilder: (c, i) {
              if (i < problems.length) return _problem(s, problems[i]);
              final j = i - problems.length;
              if (j == list.length) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(s.invoices.loading ? 'جاري التحميل' : (list.isEmpty ? 'لا توجد فواتير' : ''), textAlign: TextAlign.center, style: ts(14, FontWeight.w700, textSub)),
                );
              }
              return _InvoiceRow(list[j]);
            },
          ),
        ),
      ]),
    );
  }
}

class _InvoiceRow extends StatelessWidget {
  const _InvoiceRow(this.inv);
  final Json inv;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final id = str(inv['id']);
    final cancelled = inv['cancelled'] == true;
    final cancelling = s.outbox.cancelPending(id);
    final (label, color) = syncStateOf(s, id);
    final who = str(inv['customer']);
    return GestureDetector(
      key: Key('inv-$id'),
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => InvoiceScreen(id))),
      child: Container(
        height: 70,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: cancelled ? const Color(0xFFF1F5F9) : Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
        child: Row(children: [
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(str(inv['no']), maxLines: 1, textDirection: TextDirection.ltr, style: ts(14, FontWeight.w800, navy)),
              Text('${_date(inv['date'])}${who.isEmpty ? '' : '  $who'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, FontWeight.w700, textSub)),
            ]),
          ),
          if (cancelled) Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: Pill(cancelling ? 'قيد الإلغاء' : 'ملغاة', const Color(0xFFFEE2E2), const Color(0xFFB91C1C), size: 11)),
          if (!cancelled && _credit(inv)) const Padding(padding: EdgeInsetsDirectional.only(end: 6), child: Pill('آجل', goldSoft, goldDark, size: 11)),
          SizedBox(
            width: 92,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(_money(inv['total']), maxLines: 1, style: ts(15, FontWeight.w800, cancelled ? textSub : priceColor)),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                const SizedBox(width: 4),
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(10.5, FontWeight.w700, textSub))),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class InvoiceScreen extends StatelessWidget {
  const InvoiceScreen(this.id, {super.key});
  final String id;

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Text(k, maxLines: 1, style: ts(13, FontWeight.w700, textSub)),
          const SizedBox(width: 12),
          Expanded(child: Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: ts(13.5, FontWeight.w800, navy))),
        ]),
      );

  Widget _box(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Future<void> _cancel(BuildContext context, Json inv) async {
    final s = AppScope.read(context);
    final ok = await appConfirm(context, title: 'إلغاء الفاتورة ${str(inv['no'])}؟', text: inv['deducted'] == true ? 'ستُرجَع الكميات المخصومة إلى المخزن.' : 'لم تُخصم كميات بهذه الفاتورة.', confirm: 'نعم، ألغِ', cancel: 'رجوع');
    if (!ok) return;
    try {
      final message = await s.busy(() => s.cancelInvoice(id));
      await s.invoices.reload();
      if (context.mounted) appToast(context, message);
    } on Refused catch (e) {
      if (context.mounted) await appNotice(context, title: 'لم تُلغَ الفاتورة', text: e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final inv = s.invoices.list.where((i) => i['id'] == id).firstOrNull;
    final r = s.role;
    if (inv == null || r == null) {
      return const Scaffold(body: Column(children: [AppHeader(title: 'الفاتورة', icon: 'tile_bill', brand: false)]));
    }
    final items = [for (final x in (inv['items'] is List ? inv['items'] as List : const [])) if (x is Map) x];
    final cancelled = inv['cancelled'] == true;
    final (label, _) = syncStateOf(s, id);
    // cancelling exists only while selling is enabled on this phone
    final mayCancel = !cancelled && s.sellingOn && !s.outbox.hasOpFor(id) && (r.owner || (r.can('cancelOwn') && inv['byUid'] == r.uid));
    final discount = num0(inv['discount']);
    return Scaffold(
      body: Column(children: [
        const AppHeader(title: 'الفاتورة', icon: 'tile_bill', brand: false),
        const PendingBar(),
        Expanded(
          child: ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
            _box([
              _row('الرقم', str(inv['no'])),
              _row('التاريخ', _date(inv['date'])),
              if (str(inv['by']).isNotEmpty) _row('أصدرها', str(inv['by'])),
              if (str(inv['customer']).isNotEmpty) _row('الزبون', str(inv['customer'])),
              if (str(inv['doctor']).isNotEmpty) _row('الطبيب', str(inv['doctor'])),
              if (str(inv['notes']).isNotEmpty) _row('ملاحظات', str(inv['notes'])),
              _row('الحالة', cancelled ? (s.outbox.cancelPending(id) ? 'قيد الإلغاء' : 'ملغاة') : 'صادرة'),
              _row('المزامنة', label),
            ]),
            _box([
              for (final it in items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    Expanded(child: Text(str(it['name']), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: ts(13.5, FontWeight.w700, navy))),
                    const SizedBox(width: 8),
                    Text('${_money(it['qty'])} × ${_money(it['price'])}', style: ts(12.5, FontWeight.w700, textSub)),
                    SizedBox(width: 72, child: Text(_money(num0(it['qty']) * num0(it['price'])), textAlign: TextAlign.end, style: ts(14, FontWeight.w800, priceColor))),
                  ]),
                ),
            ]),
            _box([
              if (discount > 0) _row('الخصم', '${_money(discount)} د.ع'),
              _row('الصافي', '${_money(inv['total'])} د.ع'),
              if (_credit(inv)) ...[
                _row('المدفوع', '${_money(inv['paid'])} د.ع'),
                _row('المتبقي آجل', '${_money(num0(inv['total']) - num0(inv['paid']))} د.ع'),
              ],
            ]),
            if (mayCancel) AppButton('إلغاء الفاتورة', key: const Key('cancel-invoice'), color: danger, onTap: s.showProgress ? null : () => _cancel(context, inv)),
          ]),
        ),
      ]),
    );
  }
}
