// «الصادرة»: issued invoices, what has not reached the server, and cancelling.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/customers.dart';
import '../../core/js.dart';
import '../../core/roles.dart';
import '../../core/sale/writes.dart';
import '../../data/invoice_repo.dart';
import '../app_state.dart';
import '../selling.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/payments.dart';
import '../widgets/selling.dart';
import 'edit_data.dart';
import 'print.dart';
import 'sale.dart';

String _money(Object? n) => fmtNum(tidy(num0(n)));
String _date(Object? iso) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(str(iso));
  return m == null ? str(iso) : '${m.group(3)}/${m.group(2)}/${m.group(1)}';
}

bool _credit(Json inv) => invRemaining(inv) > 0;

/// The synchronisation state of one invoice, as a label and a colour.
(String, Color) syncStateOf(AppState s, String id) {
  final ops = s.outbox.ops.where((o) => o.touches(id));
  if (ops.any((o) => o.failed || s.outbox.isStale(o))) return ('لم تتزامن', danger);
  if (ops.any((o) => o.isEdit)) return ('قيد التأكد', amber);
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

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    // problems first, then stock changes still on their way
    final problems = [...problemOps(s), ...waitingStock(s), ...waitingEdits(s)];
    final list = s.invoiceView;
    return Scaffold(
      body: Column(children: [
        const AppHeader(title: 'الصادرة', icon: 'tile_bill', brand: false),
        const PendingBar(),
        if (InvoiceRepo.fullHistory(s.role ?? Role.provisional(''))) const IncompleteBar(),
        if (s.invoices.offline)
          Container(width: double.infinity, height: 28, alignment: Alignment.center, color: const Color(0xFFE2E8F0), child: Text('تعذّر الاتصال: المعروض هو المحفوظ على الهاتف', maxLines: 1, style: ts(12.5, FontWeight.w800, navy))),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 20 + MediaQuery.paddingOf(context).bottom),
            itemCount: list.length + problems.length + 1,
            itemBuilder: (c, i) {
              if (i < problems.length) return ProblemCard(problems[i]);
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

  Future<void> _edit(BuildContext context, {required bool items}) async {
    final s = AppScope.read(context);
    final navigator = Navigator.of(context);
    try {
      final opened = await s.busy(() => s.openEdit(id));
      if (!navigator.mounted) return;
      await navigator.push(MaterialPageRoute<void>(builder: (_) => items ? SaleScreen(editing: opened) : EditDataScreen(opened)));
    } on Refused catch (e) {
      if (context.mounted) await appNotice(context, title: e.title, text: e.message);
    }
  }

  /// [sayWhy] is false where the same reason is already under «إلغاء».
  List<Widget> _editButtons(BuildContext context, AppState s, Json inv, {required bool sayWhy}) {
    final block = s.editBlock(id, editItemIds(inv));
    final on = block == null && !s.showProgress;
    return [
      AppButton('تعديل الفاتورة', key: const Key('edit-items'), onTap: on ? () => _edit(context, items: true) : null),
      const SizedBox(height: 8),
      AppButton('تعديل بيانات الفاتورة', key: const Key('edit-data'), color: soft, textColor: navy, onTap: on ? () => _edit(context, items: false) : null),
      if (block != null && sayWhy) Padding(padding: const EdgeInsets.only(top: 4), child: FittedBox(fit: BoxFit.scaleDown, child: Text(block, maxLines: 1, style: ts(12, FontWeight.w700, textSub)))),
      const SizedBox(height: 10),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final inv = s.invoiceView.where((i) => i['id'] == id).firstOrNull;
    final r = s.role;
    if (inv == null || r == null) {
      return const Scaffold(body: Column(children: [AppHeader(title: 'الفاتورة', icon: 'tile_bill', brand: false)]));
    }
    final items = [for (final x in (inv['items'] is List ? inv['items'] as List : const [])) if (x is Map) x];
    final cancelled = inv['cancelled'] == true;
    final (label, _) = syncStateOf(s, id);
    // cancelling exists only while selling is enabled on this phone
    final allowed = !cancelled && s.sellingOn && (r.owner || (r.can('cancelOwn') && inv['byUid'] == r.uid));
    final paymentHolds = s.outbox.ops.any((o) => o.isPayment && o.touches(id));
    final mayCancel = allowed && !s.outbox.hasOpFor(id);
    // a refused edit no longer blocks the invoice, but is still told here
    final problems = [for (final o in problemOps(s)) if (o.touches(id) || (o.isEdit && o.inv == id)) o];
    final unsent = {for (final p in s.outbox.pendingPays(id)) p['pid']};
    final behind = unsent.isEmpty ? null : s.saleWait([id]);
    final discount = num0(inv['discount']);
    final remaining = invRemaining(inv), excess = invExcess(inv);
    final block = s.payBlock;
    final payments = cuPayments([inv]);
    return Scaffold(
      body: Column(children: [
        const AppHeader(title: 'الفاتورة', icon: 'tile_bill', brand: false),
        const PendingBar(),
        Expanded(
          child: ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
            for (final o in problems) ProblemCard(o),
            for (final o in waitingEdits(s)) if (o.inv == id) ProblemCard(o),
            if (behind != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(behind, textAlign: TextAlign.center, style: ts(12.5, FontWeight.w800, goldDark))),
            _box([
              _row('الرقم', str(inv['no'])),
              _row('التاريخ', _date(inv['date'])),
              if (str(inv['by']).isNotEmpty) _row('أصدرها', str(inv['by'])),
              if (str(inv['customer']).isNotEmpty) _row('الزبون', str(inv['customer'])),
              if (str(inv['doctor']).isNotEmpty) _row('الطبيب', str(inv['doctor'])),
              if (str(inv['notes']).isNotEmpty) _row('ملاحظات', str(inv['notes'])),
              // a refused cancel leaves the invoice as issued
              _row('الحالة', cancelled ? (s.outbox.cancelPending(id) ? 'قيد الإلغاء' : 'ملغاة') : 'صادرة'),
              if (str(inv['editedAt']).isNotEmpty) _row('عُدّلت', _date(inv['editedAt'])),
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
              // a number since v1273: 0 is a sale fully on credit, '' is paid in full
              if ((inv['paid'] != null && inv['paid'] != '') || payments.isNotEmpty) ...[
                _row('المدفوع', '${_money(inv['paid'])} د.ع'),
                _row('المتبقي آجل', '${_money(remaining)} د.ع'),
              ],
              if (excess > 0) _row('المدفوع يتجاوز قيمة الفاتورة', '${_money(excess)} د.ع'),
            ]),
            if (payments.isNotEmpty)
              _box([
                for (final p in payments) _row('${_date(p.at)}${p.by.isEmpty ? '' : ' • ${p.by}'}${unsent.contains(p.pid) ? ' • لم تُرسل بعد' : ''}', '${_money(p.amount)} د.ع'),
              ]),
            if (inv['issued'] == true) ...[
              if (!cancelled)
                Row(children: [
                  Expanded(child: AppButton('معاينة', key: const Key('print-preview'), color: soft, textColor: navy, onTap: s.showProgress ? null : () => previewInvoice(context, inv))),
                  const SizedBox(width: 10),
                  Expanded(child: AppButton('طباعة', key: const Key('print'), color: soft, textColor: navy, onTap: s.showProgress ? null : () => printInvoice(context, inv))),
                ]),
              if (!cancelled) const SizedBox(height: 8),
              Row(children: [
                if (cancelled) ...[
                  Expanded(child: AppButton('حفظ PDF', key: const Key('print-save'), color: soft, textColor: navy, onTap: s.showProgress ? null : () => exportInvoice(context, inv, PrintAction.save))),
                  const SizedBox(width: 10),
                ],
                Expanded(child: AppButton('مشاركة واتساب', key: const Key('print-share'), color: okGreen, onTap: s.showProgress ? null : () => exportInvoice(context, inv, PrintAction.share))),
              ]),
              const SizedBox(height: 10),
            ],
            if (s.canPay && remaining > 0) ...[
              AppButton('تسديد دفعة', key: const Key('pay-invoice'), onTap: block == null && !s.showProgress ? () => payInvoice(context, inv) : null),
              if (block != null) Padding(padding: const EdgeInsets.only(top: 4), child: FittedBox(fit: BoxFit.scaleDown, child: Text(block, maxLines: 1, style: ts(12, FontWeight.w700, textSub)))),
              const SizedBox(height: 10),
            ],
            if (s.mayEdit(inv)) ..._editButtons(context, s, inv, sayWhy: !(allowed && paymentHolds)),
            if (mayCancel) AppButton('إلغاء الفاتورة', key: const Key('cancel-invoice'), color: danger, onTap: s.showProgress ? null : () => _cancel(context, inv)),
            if (allowed && paymentHolds) ...[
              const AppButton('إلغاء الفاتورة', key: Key('cancel-invoice'), color: danger),
              Padding(padding: const EdgeInsets.only(top: 4), child: FittedBox(fit: BoxFit.scaleDown, child: Text(s.cancelBlock(id) ?? '', maxLines: 1, style: ts(12, FontWeight.w700, textSub)))),
            ],
          ]),
        ),
      ]),
    );
  }
}
