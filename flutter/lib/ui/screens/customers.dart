// «الزبائن» (customers.js): balances by customer name, and one account.
import 'package:flutter/material.dart';

import '../../core/customers.dart';
import '../../core/js.dart';
import '../app_state.dart';
import '../selling.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/payments.dart';
import 'print.dart';
import '../widgets/selling.dart';
import 'issued.dart';

String _date(Object? iso) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(str(iso));
  return m == null ? str(iso) : '${m.group(3)}/${m.group(2)}/${m.group(1)}';
}

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});
  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _q = TextEditingController();
  bool _all = false, _opened = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opened) return;
    _opened = true;
    final s = AppScope.read(context);
    // after the first frame: these notify listeners
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await s.invoices.reload();
      await s.invoices.refresh();
      await s.outbox.pump();
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Widget _row(CustomerGroup g) => GestureDetector(
        key: Key('cu-${g.key}'),
        onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CustomerScreen(g.key))),
        child: Container(
          height: 66,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
          child: Row(children: [
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, FontWeight.w800, navy)),
                Text('${g.invs.length} فاتورة • آخر فاتورة ${_date(g.last)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, FontWeight.w700, textSub)),
              ]),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 96,
              child: Text(g.owed > 0 ? money(g.owed) : 'مسدَّد', maxLines: 1, textAlign: TextAlign.end, style: ts(15, FontWeight.w800, g.owed > 0 ? const Color(0xFFB91C1C) : const Color(0xFF15803D))),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!s.canPay) return const Scaffold(body: Column(children: [AppHeader(title: 'الزبائن', icon: 'tile_cus', brand: false)]));
    final groups = s.customers;
    final list = cuList(groups, all: _all, query: _q.text);
    final owing = groups.values.where((g) => g.owed > 0).length;
    final problems = [for (final o in problemOps(s)) if (o.isPayment || o.kind == 'cancel') o];
    return Scaffold(
      body: Column(children: [
        const AppHeader(title: 'الزبائن', icon: 'tile_cus', brand: false),
        const PendingBar(),
        const IncompleteBar(),
        const StaleBar(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppField(controller: _q, hint: 'ابحث باسم الزبون', onChanged: (_) => setState(() {})),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: ChoiceBox('عليهم آجل', on: !_all, onTap: () => setState(() => _all = false))),
              const SizedBox(width: 8),
              Expanded(child: ChoiceBox('كل الزبائن', on: _all, onTap: () => setState(() => _all = true))),
            ]),
          ]),
        ),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 20 + MediaQuery.paddingOf(context).bottom),
            itemCount: problems.length + list.length + 2,
            itemBuilder: (c, i) {
              if (i < problems.length) return ProblemCard(problems[i]);
              final j = i - problems.length;
              if (j == 0) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: navy, borderRadius: BorderRadius.circular(16)),
                  child: Column(children: [
                    Text('إجمالي الآجل على الزبائن', maxLines: 1, style: ts(12.5, FontWeight.w700, titleGrey)),
                    Text('${money(cuOwedAll(groups))} د.ع', key: const Key('owed-all'), maxLines: 1, style: ts(24, FontWeight.w800, gold)),
                    Text('$owing زبون عليهم آجل', maxLines: 1, style: ts(12, FontWeight.w700, titleGrey)),
                  ]),
                );
              }
              if (j <= list.length) return _row(list[j - 1]);
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Text(s.invoices.loading ? 'جاري التحميل' : (list.isEmpty ? (_all ? 'لا يوجد زبائن بعد.' : 'لا يوجد زبائن عليهم آجل.') : ''), textAlign: TextAlign.center, style: ts(14, FontWeight.w700, textSub)),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class CustomerScreen extends StatelessWidget {
  const CustomerScreen(this.customer, {super.key});

  /// The group key: the name, lower case.
  final String customer;

  Widget _heading(String t) => Padding(padding: const EdgeInsets.only(top: 8, bottom: 8), child: Text(t, maxLines: 1, style: ts(13.5, FontWeight.w800, textSub)));

  Widget _caption(String t) => Padding(padding: const EdgeInsets.only(top: 4), child: FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1, style: ts(12, FontWeight.w700, textSub))));

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final g = s.customers[customer];
    if (!s.canPay) return const Scaffold(body: Column(children: [AppHeader(title: 'الزبون', icon: 'tile_cus', brand: false)]));
    // payments and cancels of this customer that need a decision
    final ids = {for (final b in g?.invs ?? const <Json>[]) str(b['id'])};
    final problems = [
      for (final o in problemOps(s))
        if ((o.isPayment && cuNorm(o.data['customer']).toLowerCase() == customer) || ((o.isPayment || o.kind == 'cancel') && o.invoiceIds.any(ids.contains))) o
    ];
    if (g == null) {
      return Scaffold(
        body: Column(children: [
          const AppHeader(title: 'الزبون', icon: 'tile_cus', brand: false),
          Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [for (final o in problems) ProblemCard(o)])),
        ]),
      );
    }
    final block = s.payBlock;
    final excess = g.invs.fold<double>(0, (sum, b) => sum + invExcess(b));
    final payments = cuPayments(g.invs);
    final unsent = {for (final b in g.invs) for (final p in s.outbox.pendingPays(str(b['id']))) p['pid']};
    final behind = s.saleWait([for (final id in ids) if (s.outbox.pendingPays(id).isNotEmpty) id]);
    return Scaffold(
      body: Column(children: [
        AppHeader(title: g.name, icon: 'tile_cus', brand: false),
        const PendingBar(),
        const IncompleteBar(),
        const StaleBar(),
        Expanded(
          child: ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
            for (final o in problems) ProblemCard(o),
            if (behind != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(behind, textAlign: TextAlign.center, style: ts(12.5, FontWeight.w800, goldDark))),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
              child: Column(children: [
                Text('المتبقي على الزبون', maxLines: 1, style: ts(12.5, FontWeight.w700, textSub)),
                Text(g.owed > 0 ? '${money(g.owed)} د.ع' : 'لا يوجد آجل', key: const Key('owed'), maxLines: 1, style: ts(26, FontWeight.w800, g.owed > 0 ? const Color(0xFFB91C1C) : const Color(0xFF15803D))),
                FittedBox(fit: BoxFit.scaleDown, child: Text('إجمالي المشتريات ${money(g.total)} د.ع • ${g.invs.length} فاتورة', maxLines: 1, style: ts(12, FontWeight.w700, textSub))),
                if (excess > 0) _caption('المدفوع يتجاوز قيمة الفاتورة بمبلغ ${money(excess)} د.ع'),
              ]),
            ),
            const SizedBox(height: 10),
            AppButton('تسديد دفعة', key: const Key('pay-customer'), onTap: g.owed > 0 && block == null && !s.showProgress ? () => payCustomer(context, customer) : null),
            if (g.owed > 0 && block != null) _caption(block),
            const SizedBox(height: 8),
            AppButton('طباعة كشف الحساب', key: const Key('print-statement'), color: soft, textColor: navy, onTap: s.showProgress ? null : () => statementFor(context, customer)),
            _heading('الفواتير (الأحدث أولاً)'),
            for (final b in g.invs.reversed) _invoice(context, b),
            if (payments.isNotEmpty) _heading('الدفعات المسجَّلة'),
            for (final p in payments)
              Container(
                height: 58,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
                child: Row(children: [
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${_date(p.at)} • فاتورة ${p.no}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, FontWeight.w800, navy)),
                      Text([if (p.by.isNotEmpty) 'استلمها: ${p.by}', if (unsent.contains(p.pid)) 'لم تُرسل بعد'].join(' • '), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, FontWeight.w700, unsent.contains(p.pid) ? goldDark : textSub)),
                    ]),
                  ),
                  SizedBox(width: 90, child: Text(money(p.amount), maxLines: 1, textAlign: TextAlign.end, style: ts(15, FontWeight.w800, const Color(0xFF15803D)))),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _invoice(BuildContext context, Json b) {
    final r = invRemaining(b);
    return GestureDetector(
      key: Key('cu-inv-${str(b['id'])}'),
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => InvoiceScreen(str(b['id'])))),
      child: Container(
        height: 62,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
        child: Row(children: [
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(str(b['no']), maxLines: 1, textDirection: TextDirection.ltr, style: ts(13.5, FontWeight.w800, navy)),
              Text('${_date(b['date'])} • ${(b['items'] is List ? b['items'] as List : const []).length} مادة', maxLines: 1, style: ts(12, FontWeight.w700, textSub)),
            ]),
          ),
          SizedBox(
            width: 112,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(money(invTotalOf(b)), maxLines: 1, style: ts(15, FontWeight.w800, priceColor)),
              FittedBox(fit: BoxFit.scaleDown, child: Text(r > 0 ? 'متبقٍ ${money(r)}' : 'مسدَّدة', maxLines: 1, style: ts(12, FontWeight.w700, r > 0 ? const Color(0xFFB91C1C) : const Color(0xFF15803D)))),
            ]),
          ),
        ]),
      ),
    );
  }
}
