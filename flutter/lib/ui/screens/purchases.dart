// «الوارد»: the suppliers' two balances, the purchase lists and one list, read
// only; cost prices stay inside this screen. Written from here: a new
// «مسدَّد للمذاخر» record (supplier_pay.dart), «تسديد» on lists (list_pay.dart)
// and a new list (purchase_entry.dart).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/js.dart';
import '../../core/list_pay.dart';
import '../../core/purchases.dart';
import '../../data/list_pay.dart';
import '../../data/pay_queue.dart';
import '../../data/supplier_pay.dart';
import '../app_state.dart';
import '../theme.dart';
import '../web/bottom_bar.dart';
import '../web/header.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';
import 'list_pay_form.dart';
import 'purchase_pull.dart';
import 'purchase_sup.dart';
import 'purchase_entry.dart';
import 'purchase_hub.dart';
import 'purchase_import.dart' show ImportShare;
import 'purchase_log.dart';
import 'supplier_pay_form.dart';

const _red = Color(0xFFB91C1C);

/// An amount as shown. A negative one is kept left to right, or the minus sign
/// lands on the wrong side of the digits in Arabic text.
String money(Object? v) {
  final n = fmtNum(v);
  return n.startsWith('-') ? '\u2066$n\u2069' : n;
}

String _date(Object? iso) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(str(iso));
  return m == null ? str(iso) : '${m.group(3)}/${m.group(2)}/${m.group(1)}';
}

String _month(String m) {
  final p = m.split('-');
  return p.length == 2 ? '${p[1]}/${p[0]}' : m;
}

String _stamp(DateTime d) {
  String two(int n) => '$n'.padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

BoxDecoration _card([Color color = Colors.white]) => BoxDecoration(color: color, borderRadius: BorderRadius.circular(14), border: Border.all(color: border));

/// A label on one side, its value in a fixed column on the other.
Widget pair(String label, String value, {Color color = navy, Color labelColor = textSub, Key? key, double size = 13.5, bool ltr = false}) => SizedBox(
      height: 24,
      child: Row(children: [
        Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, FontWeight.w700, labelColor))),
        const SizedBox(width: 8),
        SizedBox(
          width: 140,
          child: Text(value, key: key, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, textDirection: ltr ? TextDirection.ltr : null, style: ts(size, FontWeight.w800, color)),
        ),
      ]),
    );

/// A list to pick one value from, under a field-like box.
class PickField extends StatelessWidget {
  const PickField({super.key, required this.label, required this.options, required this.value, required this.onPicked});
  final String label;
  final List<(String?, String)> options;
  final String? value;
  final ValueChanged<String?> onPicked;

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<(String?,)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .7),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 12, 20, 12), children: [
            for (final (v, text) in options)
              InkWell(
                onTap: () => Navigator.pop(c, (v,)),
                child: SizedBox(
                  height: 46,
                  child: Row(children: [
                    Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, FontWeight.w700, navy))),
                    if (v == value) const Ic('lu_check', color: okGreen),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
    if (picked != null && context.mounted) onPicked(picked.$1);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _open(context),
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: border)),
          child: Row(children: [
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, FontWeight.w700, navy))),
            const Ic('lu_chevron_down', size: 16, color: textSub),
          ]),
        ),
      );
}

/// admin.html #puTabs, at the bottom of the phone (Saad, 29/12).
enum PuTab { add, log, hub, debt, sup, pull }

const _puTabs = [
  (PuTab.add, 'pu-new', 'bar_new', 'وارد جديد'),
  (PuTab.log, 'pu-tab-lists', 'lu_receipt_text', 'الفواتير'),
  (PuTab.hub, 'pu-tab-hub', 'lu_archive', 'السجلات'),
  (PuTab.debt, 'pu-tab-suppliers', 'bar_due', 'المستحقات'),
  (PuTab.sup, 'pu-tab-sup', 'bar_store', 'المذاخر'),
  (PuTab.pull, 'pu-tab-pull', 'bar_pull', 'حركات المواد'),
];

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key, this.tab});

  /// The tab it opens on (a shared invoice: «وارد جديد»); null: the usual one.
  final PuTab? tab;
  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  final _q = TextEditingController();
  bool _opened = false;
  PuTab? _tab;

  /// The register «السجلات» opens on (a gift list saved: «البونص»).
  String? _hubReg;
  /// Counts the taps on «السجلات»: each one starts at the list of registers.
  int _hubVisit = 0;
  String _monthPick = '';
  String? _supplier;

  @override
  void initState() {
    super.initState();
    _tab = widget.tab;
    ImportShare.screens++;
    ImportShare.onScreen = () => mounted && (ModalRoute.of(context)?.isCurrent ?? false);
    ImportShare.file.addListener(_shared);
  }

  /// A picture or PDF shared to the app: to «وارد جديد», which imports it.
  void _shared() {
    if (mounted && ImportShare.file.value != null && _tab != PuTab.add) setState(() => _tab = PuTab.add);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opened) return;
    _opened = true;
    final s = AppScope.read(context);
    // after the first frame: these notify listeners
    unawaited(s.loadPurchaseView());
    WidgetsBinding.instance.addPostFrameCallback((_) => s.busy(() async {
          await s.purchases.open();
          await s.supplierPay.check();
          await s.listPay.check();
        }));
  }

  @override
  void dispose() {
    ImportShare.file.removeListener(_shared);
    ImportShare.screens--;
    ImportShare.onScreen = null;
    _q.dispose();
    super.dispose();
  }

  Future<void> _reload(AppState s) => s.busy(() => s.purchases.refresh(full: true));

  Future<void> _pay(AppState s) async {
    final sent = await Navigator.push(context, MaterialPageRoute<PaySent>(builder: (_) => const SupplierPayScreen()));
    if (sent == null || !mounted) return;
    await showPayOutcome(context, sent);
    if (sent == PaySent.saved) await s.busy(() => s.purchases.refresh(soon: true));
  }

  Future<void> _check(AppState s) async {
    final found = await s.busy(s.supplierPay.check);
    if (!mounted) return;
    if (found == PayCheck.saved) {
      appToast(context, 'التسديد محفوظ في الخادم');
      await s.busy(() => s.purchases.refresh(soon: true));
    } else if (found == PayCheck.unknown) {
      appToast(context, 'تعذّر الفحص. حاول لاحقاً.');
    }
  }

  Future<void> _resend(AppState s) async {
    if (!await appConfirm(context, title: 'إعادة إرسال التسديد؟', text: 'يُرسل السجل نفسه، فلا يتكرر.', confirm: 'إرسال') || !mounted) return;
    final sent = await s.busy(s.supplierPay.resend);
    if (!mounted) return;
    await showPayOutcome(context, sent);
    if (sent == PaySent.saved) await s.busy(() => s.purchases.refresh(soon: true));
  }

  Future<void> _discard(AppState s) async {
    if (!await appConfirm(context, title: 'حذف التسديد المعلّق؟', text: 'راجع تسديدات المذخر في التطبيق الحالي\nقبل تسجيله من جديد.', confirm: 'حذف') || !mounted) return;
    await s.busy(s.supplierPay.discard);
  }

  /// The record button, or the unanswered payment that comes first.
  Widget _payBox(AppState s) {
    final p = s.supplierPay, pay = p.pending;
    if (pay != null) {
      return Container(
        key: const Key('pay-pending'),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: _card(const Color(0xFFFFF7E6)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(p.missing ? 'لم يصل هذا التسديد إلى الخادم.' : 'تسديد لم يتأكد وصوله.', maxLines: 1, style: ts(14, FontWeight.w800, _red)),
          pair(str(pay['supplier']), '${money(pay['gross'])} د.ع'),
          pair('التاريخ', _date(pay['date']), ltr: true),
          const SizedBox(height: 6),
          if (!p.missing)
            AppButton('تحقّق الآن', key: const Key('pay-check'), onTap: () => _check(s))
          else
            Row(children: [
              Expanded(child: AppButton('إعادة الإرسال', key: const Key('pay-resend'), onTap: p.blocked == null ? () => _resend(s) : null)),
              const SizedBox(width: 8),
              Expanded(child: AppButton('حذف', key: const Key('pay-discard'), color: soft, textColor: navy, onTap: () => _discard(s))),
            ]),
        ]),
      );
    }
    final why = p.blocked;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AppButton('تسجيل تسديد لمذخر', key: const Key('pay-supplier'), onTap: why == null ? () => _pay(s) : null),
        if (why != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(why, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(12.5, FontWeight.w700, textSub))),
      ]),
    );
  }

  Future<void> _checkList(AppState s) async {
    final found = await s.busy(s.listPay.check);
    if (!mounted) return;
    if (found == PayCheck.saved) {
      appToast(context, 'التسديد محفوظ في الخادم');
      await s.busy(() => s.purchases.refresh(soon: true));
    } else if (found == PayCheck.unknown) {
      appToast(context, 'تعذّر الفحص. حاول لاحقاً.');
    }
  }

  Future<void> _resendList(AppState s) async {
    if (!await appConfirm(context, title: 'إعادة إرسال التسديد؟', text: 'يُرسل التسديد نفسه، فلا يتكرر.', confirm: 'إرسال') || !mounted) return;
    final sent = await s.busy(s.listPay.resend);
    if (!mounted) return;
    await showListPayOutcome(context, sent);
    if (sent != ListSent.unclear) await s.busy(() => s.purchases.refresh(soon: true));
  }

  Future<void> _discardList(AppState s) async {
    if (!await appConfirm(context, title: 'حذف التسديد المعلّق؟', text: 'راجع قوائم المذخر في التطبيق الحالي\nقبل تسجيله من جديد.', confirm: 'حذف') || !mounted) return;
    await s.busy(s.listPay.discard);
  }

  Future<void> _forget(AppState s, Json m) async {
    if (!await appConfirm(context, title: 'إخفاء التنبيه؟', text: 'لن يظهر هذا التنبيه مرة أخرى.', confirm: 'إخفاء') || !mounted) return;
    await s.busy(() => s.listPay.forget(m));
  }

  Widget _notice(Key key, String title, List<Widget> children) => Container(
        key: key,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: _card(const Color(0xFFFFF7E6)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, FontWeight.w800, _red)),
          ...children,
        ]),
      );

  Widget _queued(AppState s, String kind, PayQueue queue, Json pay, String error) {
    final id = jsStr(pay['pid'] ?? pay['id']);
    final sum = kind == 'lp' ? listPayParts(pay).fold<double>(0, (t, p) => t + puNum(p['amount'])) : puNum(pay['net']);
    return _notice(Key('$kind-queued-$id'), error.isEmpty ? 'تسديد بانتظار الرفع' : 'لم يُرفع التسديد: $error', [
      pair(str(pay['supplier']), '${money(sum)} د.ع'),
      const SizedBox(height: 6),
      AppButton('حذف', key: Key('$kind-unqueue-$id'), color: soft, textColor: navy, onTap: () async {
        if (!await appConfirm(context, title: 'حذف التسديد المنتظر؟', text: 'لم يُرسل إلى السحابة ولن يُسجَّل.', confirm: 'حذف') || !mounted) return;
        await queue.remove(pay);
      }),
    ]);
  }

  /// What needs the manager first: an unanswered list payment, and payments
  /// that are no longer on their list.
  /// The date the payment was recorded with (older records: when it was sent).
  String _payDate(Json m) {
    final at = DateTime.tryParse(str(m['at'])) ?? DateTime.fromMillisecondsSinceEpoch(intOf(m['ms']));
    return '${at.day}/${at.month}/${at.year}';
  }

  List<Widget> _listAlerts(AppState s, PurData d) {
    final pay = s.listPay.pending;
    return [
      // saved with no connection: on their way, or refused and waiting for him
      for (final (kind, queue) in [('lp', s.listPay.queue), ('pay', s.supplierPay.queue)])
        for (final w in queue.waiting) _queued(s, kind, queue, (w['pay'] as Map).cast<String, dynamic>(), str(w['error'])),
      for (final m in s.listPay.lost(d, s.purchases.updated))
        _notice(Key('lost-${m['id']}'), 'دفعة اختفت من القائمة', [
          pair(str(m['supplier']), '${money(m['amount'])} د.ع'),
          pair('رقم القائمة', str(m['no']).isEmpty ? '—' : str(m['no']), ltr: true),
          pair('تاريخ الدفعة', _payDate(m), ltr: true),
          FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text('راجع القائمة في التطبيق الحالي', maxLines: 1, style: ts(13.5, FontWeight.w800, goldDark, 1.7))),
          const SizedBox(height: 6),
          AppButton('تم الاطلاع', key: Key('lost-ok-${m['id']}'), color: soft, textColor: navy, onTap: () => _forget(s, m)),
        ]),
      if (pay != null)
        _notice(const Key('lp-pending'), s.listPay.missing ? 'لم يصل هذا التسديد إلى الخادم.' : 'تسديد لم يتأكد وصوله.', [
          pair(str(pay['supplier']), '${money(listPayParts(pay).fold<double>(0, (t, p) => t + puNum(p['amount'])))} د.ع'),
          const SizedBox(height: 6),
          if (!s.listPay.missing)
            AppButton('تحقّق الآن', key: const Key('lp-check'), onTap: () => _checkList(s))
          else
            Row(children: [
              Expanded(child: AppButton('إعادة الإرسال', key: const Key('lp-resend'), onTap: s.listPay.blocked == null ? () => _resendList(s) : null)),
              const SizedBox(width: 8),
              Expanded(child: AppButton('حذف', key: const Key('lp-discard'), color: soft, textColor: navy, onTap: () => _discardList(s))),
            ]),
        ]),
    ];
  }

  Widget _message(String text, [Widget? action]) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text, textAlign: TextAlign.center, style: ts(15, FontWeight.w700, textSub)),
            if (action != null) ...[const SizedBox(height: 14), action],
          ]),
        ),
      );

  Widget _status(AppState s) {
    final p = s.purchases;
    final note = p.offline ? 'لا يوجد اتصال. هذه نسخة محفوظة.' : (p.failed ? 'تعذّر التحديث. المجاميع مخفية.' : null);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 40,
          child: Row(children: [
            Expanded(child: Text(p.updated == null ? '' : 'آخر تحديث: ${_stamp(p.updated!)}', key: const Key('pu-updated'), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, FontWeight.w700, textSub))),
            const SizedBox(width: 8),
            SizedBox(width: 96, height: 40, child: ChoiceBox('تحديث', key: const Key('pu-reload'), on: false, onTap: () => _reload(s))),
          ]),
        ),
        if (note != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(note, key: const Key('pu-note'), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, FontWeight.w800, _red))),
      ]),
    );
  }

  Widget _totals(PurData d) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: navy, borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          pair('المستحقات', '${money(d.owedTotal)} د.ع', color: gold, labelColor: titleGrey, key: const Key('pu-owed-all'), size: 17),
          pair('الرصيد التقديري', '${money(d.estimateTotal)} د.ع', color: titleGrey, labelColor: titleGrey, key: const Key('pu-est-all'), size: 12.5),
        ]),
      );

  Widget _supplierCard(SupplierRow r, AppState s) => Container(
        key: Key('sup-${r.key}'),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: _card(),
        child: Column(children: [
          SizedBox(
            height: 28,
            child: Row(children: [
              Expanded(child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, FontWeight.w800, navy))),
              if (r.closed) const Pill('مغلق', soft, textSub),
              if (r.phone.isNotEmpty) ...[
                const SizedBox(width: 8),
                GestureDetector(
                  key: Key('phone-${r.key}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: r.phone));
                    appToast(context, 'نُسخ رقم الهاتف');
                  },
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 140), child: Text(r.phone, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: ts(13.5, FontWeight.w700, goldDark))),
                ),
              ],
            ]),
          ),
          pair('المستحقات', money(r.owed), color: r.owed > 0 ? _red : okGreen, key: Key('owed-${r.key}'), size: 15),
          pair('الرصيد التقديري', money(r.estimate), color: textSub, key: Key('est-${r.key}'), size: 12),
          if (s.isOwner && r.owed > 0 && !s.purchases.failed) ...[
            const SizedBox(height: 6),
            ChoiceBox('تسديد القوائم', key: Key('lp-sup-${r.key}'), onTap: s.listPay.blocked == null && s.listPay.pending == null ? () => openListPay(context, supplier: r.key) : null),
          ],
        ]),
      );

  Widget _listCard(PurData d, Json r) {
    final cancelled = truthy(r['cancelled']);
    return GestureDetector(
      key: Key('list-${jsStr(r['id'])}'),
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PurchaseScreen(jsStr(r['id'])))),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: _card(cancelled ? soft : Colors.white),
        child: Column(children: [
          SizedBox(
            height: 26,
            child: Row(children: [
              Expanded(child: Text(str(r['supplier']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14.5, FontWeight.w800, navy))),
              if (cancelled) const Pill('ملغاة', Color(0xFFFEE2E2), _red),
            ]),
          ),
          pair('رقم ${str(r['no']).isEmpty ? '—' : str(r['no'])}', _date(r['date']), color: textSub, ltr: true),
          pair('الصافي', money(d.netOf(r))),
          pair('المتبقي', money(d.remaining(r)), color: d.remaining(r) > 0 ? _red : okGreen),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.purchases;
    const header = AppHeader(title: 'الوارد من المذاخر', icon: 'tile_purch');
    if (!s.can('purchases')) return Scaffold(body: Column(children: [header, Expanded(child: _message('لا تملك صلاحية عرض الوارد.'))]));
    final d = p.data;
    // the web opens on «وارد جديد», which only the manager can enter here
    final tab = _tab ?? (s.isOwner ? PuTab.add : PuTab.debt);
    // lgTabBadge: «السجلات (n)», the returns waiting for their credit note
    final pend = d == null ? 0 : d.returns.where((e) => !truthy(e['cnNo'])).length;
    final tabs = [for (final t in _puTabs) t.$1 == PuTab.hub && pend > 0 ? (t.$1, t.$2, t.$3, '${t.$4} ($pend)') : t];
    final bar = BottomTabBar<PuTab>(tabs: tabs, on: tab, onTap: (t) => setState(() {
          _tab = t;
          _hubReg = null;
          if (t == PuTab.hub) _hubVisit++;
        }));
    if (tab == PuTab.add) {
      return Scaffold(backgroundColor: const Color(0xFFF2F4F8), bottomNavigationBar: bar, body: Column(children: [header, Expanded(child: PurchaseEntryScreen(embedded: true, onEdited: () => setState(() => _tab = PuTab.log), onGift: () => setState(() {
                  _tab = PuTab.hub;
                  _hubReg = 'bonus';
                })))]));
    }
    if (tab == PuTab.hub) {
      return Scaffold(backgroundColor: const Color(0xFFF2F4F8), bottomNavigationBar: bar, body: Column(children: [header, Expanded(child: PurchaseHub(key: ValueKey(_hubVisit), initial: _hubReg, onEdit: () => setState(() => _tab = PuTab.add)))]));
    }
    if (tab == PuTab.sup && d != null) {
      return Scaffold(backgroundColor: const Color(0xFFF2F4F8), bottomNavigationBar: bar, body: Column(children: [header, const Expanded(child: PurchaseSuppliers())]));
    }
    if (tab == PuTab.pull && d != null) {
      return Scaffold(backgroundColor: const Color(0xFFF2F4F8), bottomNavigationBar: bar, body: Column(children: [header, const Expanded(child: PurchasePulls())]));
    }
    if (tab == PuTab.pull && d == null && !p.loading) {
      final name = _puTabs.firstWhere((t) => t.$1 == tab).$4;
      return Scaffold(bottomNavigationBar: bar, body: Column(children: [header, Expanded(child: _message('«$name» لم تُبنَ بعد في التطبيق الجديد.'))]));
    }
    if (tab == PuTab.debt && d != null) {
      // the app's own: a payment not yet answered, or gone from its list, first
      final alerts = [
        if (s.isOwner) ..._listAlerts(s, d),
        if (s.isOwner && s.supplierPay.pending != null) _payBox(s),
        // the app's own: amounts from a saved copy are said to be so
        if (p.offline || p.failed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(p.offline ? 'لا يوجد اتصال. هذه نسخة محفوظة.' : 'تعذّر التحديث. قد لا تكون المبالغ الأخيرة.', key: const Key('pu-note'), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, FontWeight.w800, _red)),
          ),
      ];
      return Scaffold(backgroundColor: const Color(0xFFF2F4F8), bottomNavigationBar: bar, body: Column(children: [header, Expanded(child: PurchaseDebt(alerts: alerts, onEdit: () => setState(() => _tab = PuTab.add)))]));
    }
    if (tab == PuTab.log) {
      return Scaffold(backgroundColor: const Color(0xFFF2F4F8), bottomNavigationBar: bar, body: Column(children: [header, Expanded(child: PurchaseLog(onEdit: () => setState(() => _tab = PuTab.add)))]));
    }
    final lists = tab == PuTab.log;
    Widget body;
    if (d == null) {
      final text = p.loading ? 'جاري التحميل' : (p.denied ? 'رفض الخادم القراءة.' : (p.offline ? 'لا يوجد اتصال بالإنترنت.' : (p.failed ? 'تعذّرت القراءة.' : 'جاري التحميل')));
      final retry = p.offline || p.failed || p.denied;
      body = Expanded(child: _message(text, retry ? AppButton('إعادة المحاولة', onTap: () => _reload(s)) : null));
    } else if (!lists) {
      final rows = d.supplierRows;
      // a read that failed for another reason than no network: no totals
      final head = [if (s.isOwner) ..._listAlerts(s, d), if (!p.failed) _totals(d), if (s.isOwner) _payBox(s)];
      body = Expanded(
        child: ListView.builder(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 20 + MediaQuery.paddingOf(context).bottom),
          itemCount: rows.length + head.length + (rows.isEmpty ? 1 : 0),
          itemBuilder: (c, i) {
            if (i < head.length) return head[i];
            if (rows.isEmpty) return _message('لا توجد مذاخر بعد.');
            return _supplierCard(rows[i - head.length], s);
          },
        ),
      );
    } else {
      final months = d.months();
      final suppliers = d.names.entries.where((e) => e.value.trim().isNotEmpty).toList()..sort((a, b) => a.value.compareTo(b.value));
      final month = months.contains(_monthPick) ? _monthPick : '';
      final supplier = d.names.containsKey(_supplier) ? _supplier : null;
      final list = d.search(month: month, supplier: supplier, query: _q.text);
      body = Expanded(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(children: [
              Row(children: [
                Expanded(child: PickField(key: const Key('pu-month'), label: month.isEmpty ? 'كل الأشهر' : _month(month), options: [('', 'كل الأشهر'), for (final m in months) (m, _month(m))], value: month, onPicked: (v) => setState(() => _monthPick = v ?? ''))),
                const SizedBox(width: 8),
                Expanded(child: PickField(key: const Key('pu-supplier'), label: supplier == null ? 'كل المذاخر' : d.names[supplier]!, options: [(null, 'كل المذاخر'), for (final e in suppliers) (e.key, e.value)], value: supplier, onPicked: (v) => setState(() => _supplier = v))),
              ]),
              const SizedBox(height: 8),
              AppField(key: const Key('pu-search'), controller: _q, hint: 'المذخر أو الرقم أو المادة', onChanged: (_) => setState(() {})),
            ]),
          ),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 20 + MediaQuery.paddingOf(context).bottom),
              itemCount: list.isEmpty ? 1 : list.length,
              itemBuilder: (c, i) => list.isEmpty ? _message('لا توجد قوائم.') : _listCard(d, list[i]),
            ),
          ),
        ]),
      );
    }
    return Scaffold(
      bottomNavigationBar: bar,
      body: Column(children: [
        header,
        _status(s),
        body,
      ]),
    );
  }
}

/// One list, as puOpen shows it.
class PurchaseScreen extends StatelessWidget {
  const PurchaseScreen(this.id, {super.key});
  final String id;

  Widget _heading(String t) => Padding(padding: const EdgeInsets.only(top: 8, bottom: 8), child: Text(t, maxLines: 1, style: ts(13.5, FontWeight.w800, textSub)));

  Widget _box(List<Widget> children, {Key? key}) => Container(
        key: key,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: _card(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _line(int i, Json it) {
    final extra = puExtraBatches(it);
    String text(Object? v) => str(v).isEmpty ? '—' : str(v);
    return _box(key: Key('line-$i'), [
      Text(str(it['name']), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: ts(14, FontWeight.w800, navy)),
      pair('الكمية', money(it['qty'])),
      if (truthy(it['bonus'])) pair('البونص', money(it['bonus'])),
      pair('الكلفة', money(it['cost'])),
      pair('المجموع', money(puNum(it['qty']) * puNum(it['cost']))),
      pair('الانتهاء', text(it['expiry']), ltr: true),
      pair('الدفعة', text(it['batch']), ltr: true),
      for (final b in extra) ...[
        pair('دفعة إضافية (${money(b['q'])})', text(b['expiry']), ltr: true),
        if (str(b['batch']).isNotEmpty) pair('رقم دفعتها', str(b['batch']), ltr: true),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.can('purchases') ? s.purchases.data : null;
    final r = d?.list(id);
    if (d == null || r == null) {
      return const Scaffold(body: Column(children: [AppHeader(title: 'القائمة', icon: 'tile_purch')]));
    }
    final lines = puLines(r), pays = puPayments(r), linked = d.linkedReturns(r);
    final cancelled = truthy(r['cancelled']), notes = str(r['notes']).trim();
    return Scaffold(
      body: Column(children: [
        AppHeader(title: str(r['supplier']).isEmpty ? 'القائمة' : str(r['supplier']), icon: 'tile_purch', close: HeaderClose.x),
        Expanded(
          child: ListView(padding: EdgeInsets.fromLTRB(16, 10, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
            _box([
              pair('رقم القائمة', str(r['no']).isEmpty ? '—' : str(r['no']), ltr: true),
              pair('التاريخ', _date(r['date']), ltr: true),
              if (cancelled) pair('الحالة', 'ملغاة', color: _red),
              if (s.purchases.updated != null) pair('آخر تحديث', _stamp(s.purchases.updated!), color: textSub, ltr: true),
            ]),
            _heading('المواد'),
            for (var i = 0; i < lines.length; i++) _line(i, lines[i]),
            _box([
              pair('المجموع', money(puTotalOf(r)), key: const Key('pu-total')),
              pair('المردود', money(d.returnsOf(r)), key: const Key('pu-returns')),
              pair('الصافي', money(d.netOf(r)), key: const Key('pu-net')),
              pair('المدفوع', money(r['paid']), key: const Key('pu-paid')),
              pair('المتبقي', money(d.remaining(r)), color: d.remaining(r) > 0 ? _red : okGreen, key: const Key('pu-remaining')),
            ]),
            if (s.isOwner && d.remaining(r) > 0) ...[
              AppButton('تسديد', key: const Key('lp-list'), onTap: s.listPay.blocked == null && s.listPay.pending == null ? () => openListPay(context, supplier: puKey(r['supplier']), listId: id) : null),
              if (s.listPay.blocked != null || s.listPay.pending != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(s.listPay.pending != null ? 'يوجد تسديد معلّق. تحقّق منه أولاً.' : s.listPay.blocked!, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(12.5, FontWeight.w700, textSub)),
                ),
              const SizedBox(height: 8),
            ],
            _heading('الدفعات'),
            _box([
              if (pays.isEmpty) Text('لا توجد دفعات.', maxLines: 1, style: ts(12.5, FontWeight.w700, textSub)),
              for (final x in pays) pair(_date(x['at']), money(x['amount'])),
            ]),
            if (linked.isNotEmpty) ...[
              _heading('مردود مرتبط بهذه القائمة'),
              for (final e in linked)
                _box([
                  pair(_date(e['date']), money(e['amount'])),
                  if (str(e['reason']).isNotEmpty) pair('السبب', str(e['reason'])),
                  if (e['mode'] == 'unrec') pair('النوع', 'غير مقطوع', color: goldDark),
                  pair('فاتورة المردود', str(e['cnNo']).isEmpty ? 'بانتظارها' : str(e['cnNo'])),
                ]),
            ],
            if (notes.isNotEmpty) ...[
              _heading('ملاحظات'),
              _box([Text(notes, style: ts(13.5, FontWeight.w700, navy))]),
            ],
          ]),
        ),
      ]),
    );
  }
}
