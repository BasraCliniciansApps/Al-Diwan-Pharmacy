// «الفواتير» (admin.html #billView): معاينة الفاتورة · الصادرة · لم تُزامن ·
// الآجل · التقارير · الإعدادات.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/customers.dart';
import '../../core/js.dart';
import '../../core/print/document.dart';
import '../../core/reports.dart';
import '../../core/roles.dart';
import '../../core/search.dart';
import '../../core/sale/writes.dart';
import '../../core/sale/writes.dart';
import '../../data/invoice_repo.dart';
import '../app_state.dart';
import '../selling.dart';
import '../web/css.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../web/tools.dart';
import '../widgets/payments.dart';
import '../widgets/selling.dart';
import 'edit_data.dart';
import 'print.dart';
import 'sale.dart';
import 'scanner.dart';

/// The synchronisation state of one invoice, as a label and a colour.
(String, Color) syncStateOf(AppState s, String id) {
  final ops = s.outbox.ops.where((o) => o.touches(id));
  if (ops.any((o) => o.failed || s.outbox.isStale(o))) return ('لم تتزامن', wRed);
  if (ops.any((o) => o.isEdit)) return ('قيد التأكد', const Color(0xFFC2410C));
  if (ops.isNotEmpty) return ('بانتظار الإرسال', const Color(0xFFC2410C));
  return ('متزامنة', wGreen);
}

enum BillTab { prev, issued, sync, debt, reports, settings }

const _tabs = [
  (BillTab.prev, 'lu_receipt_text', 'معاينة الفاتورة'),
  (BillTab.issued, 'lu_library', 'الصادرة'),
  (BillTab.sync, 'lu_triangle_alert', 'لم تُزامن'),
  (BillTab.debt, 'lu_credit_card', 'الآجل'),
  (BillTab.reports, 'lu_chart_column', 'التقارير'),
  (BillTab.settings, 'lu_settings', 'الإعدادات'),
];

/// The web shows the newest 300; older ones come by date.
const _listed = 300;

const _ink = Color(0xFF111111);

String _iso(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// invoice.js invTimeOf: the phone's own time, 24 hours.
String _time(Object? ts) {
  final d = DateTime.tryParse(str(ts))?.toLocal();
  return d == null ? '' : '${'${d.hour}'.padLeft(2, '0')}:${'${d.minute}'.padLeft(2, '0')}';
}

String _hay(Json b) => normSearch([b['no'], b['to'], b['customer'], b['doctor'], b['by'], b['date'], b['total'], for (final l in (b['items'] is List ? b['items'] as List : const [])) if (l is Map) l['name']].where((x) => x != null && x != '').map(jsStr).join(' '));

class IssuedScreen extends StatefulWidget {
  const IssuedScreen({super.key, this.open});

  /// An invoice to show in «معاينة الفاتورة».
  final String? open;

  @override
  State<IssuedScreen> createState() => _IssuedScreenState();
}

/// One invoice: the web opens it on the preview tab of this page.
class InvoiceScreen extends StatelessWidget {
  const InvoiceScreen(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) => IssuedScreen(open: id);
}

class _IssuedScreenState extends State<IssuedScreen> {
  late BillTab _tab = widget.open == null ? BillTab.issued : BillTab.prev;
  late String? _open = widget.open;
  final _q = TextEditingController();
  String _query = '';
  Timer? _wait;
  String? _picked, _from;
  ReportRange _range = ReportRange.today;
  final _openSections = <String>{};
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final s = AppScope.read(context);
    // after the first frame: these notify listeners
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(s.invoices.reload().then((_) => s.invoices.refresh()));
      unawaited(s.outbox.pump());
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _go(BillTab tab) => setState(() => _tab = tab);

  void _view(String id) => setState(() {
        _open = id;
        _tab = BillTab.prev;
      });

  void _toast(String text, [SheetKind kind = SheetKind.info]) => webToast(context, text, kind: kind);

  Future<void> _refuse(String title, String text) => webSheet(context, kind: SheetKind.info, title: title, text: text, confirm: 'حسناً');

  List<Json> _shown(AppState s) {
    final all = s.invoiceView;
    if (all.length <= _listed) return all;
    final from = _from;
    return [...all.take(_listed), if (from != null) ...all.skip(_listed).where((b) => str(b['date']).compareTo(from) >= 0)];
  }

  Json? _byNo(AppState s, String code) {
    final c = code.trim().toUpperCase();
    if (c.isEmpty) return null;
    return s.invoiceView.where((b) => str(b['no']).trim().toUpperCase() == c).firstOrNull;
  }

  void _openByNo(AppState s, String code) {
    final b = _byNo(s, code);
    if (b != null) return _view(str(b['id']));
    _toast('لم يُعثر على فاتورة بهذا الرقم');
  }

  Future<void> _scan() async {
    final s = AppScope.read(context);
    final code = await scanCode(context);
    if (code != null && mounted) _openByNo(s, code);
  }

  Future<void> _edit(Json inv, {required bool items}) async {
    final s = AppScope.read(context);
    final id = str(inv['id']);
    if (!s.sellingOn) return _refuse('لا يمكن التعديل', 'البيع غير مفعّل على هذا الهاتف');
    if (!s.mayEdit(inv)) return _refuse('لا يمكن تعديل هذه الفاتورة', 'يعدّلها صاحبها أو المدير.');
    final block = s.editBlock(id, editItemIds(inv));
    if (block != null) return _refuse('لا يمكن تعديل هذه الفاتورة', block);
    final navigator = Navigator.of(context);
    try {
      final opened = await s.busy(() => s.openEdit(id));
      if (!navigator.mounted) return;
      await navigator.push(MaterialPageRoute<void>(builder: (_) => items ? SaleScreen(editing: opened) : EditDataScreen(opened)));
    } on Refused catch (e) {
      if (mounted) await _refuse(e.title, e.message);
    }
  }

  Future<void> _delete(Json inv) async {
    final s = AppScope.read(context);
    if (await webSheet(context,
            kind: SheetKind.danger,
            title: 'حذف الفاتورة ${str(inv['no'])} نهائياً؟',
            text: 'ستُحذف من هذا الجهاز ومن السحابة ولا يمكن استرجاعها.\nلا يتأثر المخزون ولا حسابات المبيعات (فهي ملغاة أصلاً).',
            confirm: 'احذف نهائياً',
            cancel: 'تراجع') !=
        'ok') {
      return;
    }
    if (!mounted) return;
    try {
      await s.busy(() => s.deleteInvoice(inv));
      if (!mounted) return;
      setState(() {
        if (_open == inv['id']) _open = null;
      });
      _toast('حُذفت الفاتورة نهائياً');
    } on Refused catch (e) {
      if (mounted) await _refuse('تعذر الحذف', e.message);
    }
  }

  Future<void> _pickFrom() async {
    final s = AppScope.read(context);
    final today = s.today.toLocal();
    final d = await showDatePicker(context: context, initialDate: _picked == null ? today : DateTime.parse(_picked!), firstDate: DateTime(2020), lastDate: today, cancelText: 'إلغاء', confirmText: 'تعيين');
    if (d != null && mounted) setState(() => _picked = _iso(d));
  }

  Future<void> _loadOlder() async {
    final s = AppScope.read(context);
    final from = _picked;
    if (from == null) return _toast('اختر التاريخ أولاً');
    final ok = await s.busy(() => s.invoices.loadSince(from));
    if (!mounted) return;
    setState(() => _from = from);
    _toast(ok ? 'تم التحميل' : 'تعذر التحميل', ok ? SheetKind.info : SheetKind.danger);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final owner = s.isOwner;
    final tabs = [for (final t in _tabs) if (owner || const [BillTab.prev, BillTab.issued, BillTab.sync].contains(t.$1)) t];
    final problems = problemOps(s).length;
    return Scaffold(
      backgroundColor: wBarBg,
      body: Column(children: [
        WebHeader(title: 'الفواتير', icon: const WebIc('lu_receipt_text', size: 20.16, color: wTitle), actions: headerTools(context)),
        Container(
          height: 63,
          width: double.infinity,
          color: Colors.white,
          foregroundDecoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFD5DBE6)))),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(11, 8, 11, 11),
            child: Row(children: [
              for (final (i, t) in tabs.indexed) ...[
                if (i > 0) const SizedBox(width: 3),
                _Tab(t.$1, t.$2, t.$3, on: _tab == t.$1, badge: t.$1 == BillTab.sync ? problems : 0, onTap: () => _go(t.$1)),
              ],
            ]),
          ),
        ),
        // only while something needs saying; the web has no such lines
        // the web has no such line; on «لم تُزامن» it would only repeat the cards
        if (_tab != BillTab.sync) const PendingBar(),
        if (InvoiceRepo.fullHistory(s.role ?? Role.provisional(''))) const IncompleteBar(),
        if (s.invoices.offline)
          Container(width: double.infinity, height: 28, alignment: Alignment.center, color: wLine, child: Text('تعذّر الاتصال: المعروض هو المحفوظ على الهاتف', maxLines: 1, style: css(12.5, FontWeight.w800, wNavy))),
        Expanded(
          child: switch (_tab) {
            BillTab.prev => _preview(s),
            BillTab.issued => _list(s),
            BillTab.sync => _sync(s),
            BillTab.debt => _debt(s),
            BillTab.reports => _reports(s),
            BillTab.settings => _settings(s),
          },
        ),
      ]),
    );
  }

  EdgeInsets _pad() => EdgeInsets.fromLTRB(10, 10, 10, 30 + MediaQuery.paddingOf(context).bottom);

  Widget _none(String text) => Padding(padding: const EdgeInsets.all(30), child: Text(text, textAlign: TextAlign.center, style: css(16, FontWeight.w700, wMute, 24)));

  // ---- معاينة الفاتورة ----
  Widget _preview(AppState s) {
    final inv = s.invoiceView.where((i) => i['id'] == _open).firstOrNull;
    if (inv != null) return InvoicePreview(inv, key: ValueKey('preview-${inv['id']}'));
    return ListView(padding: _pad(), children: [
      const SizedBox(height: 32),
      Text('لا توجد مواد في الفاتورة', textAlign: TextAlign.center, style: css(16, FontWeight.w700, wMute, 24)),
      const SizedBox(height: 12),
      Text('افتح فاتورة من «الصادرة» أو أصدر فاتورة من شاشة البيع.', textAlign: TextAlign.center, style: css(13.33, FontWeight.w400, wMute, 20)),
      const SizedBox(height: 12),
      Center(
        child: Box(
          key: const Key('preview-pos'),
          width: 130.27,
          height: 48,
          color: wNavy,
          radius: 12,
          onTap: s.role?.canSell == true ? () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SaleScreen())) : null,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const WebIc('lu_shopping_cart', size: 20, color: Colors.white),
            const SizedBox(width: 8),
            Text('شاشة البيع', style: css(14, FontWeight.w700, Colors.white, 17)),
          ]),
        ),
      ),
    ]);
  }

  // ---- الصادرة ----
  Widget _list(AppState s) {
    final shown = _shown(s);
    final toks = normSearch(_query.trim()).split(' ').where((t) => t.isNotEmpty).toList();
    final list = toks.isEmpty
        ? shown
        : shown.where((b) {
            final h = _hay(b);
            return toks.every(h.contains);
          }).toList();
    OutlineInputBorder line(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: 1));
    final search = SizedBox(
      height: 48,
      child: Row(children: [
        Expanded(
          child: TextField(
            key: const Key('bill-search'),
            controller: _q,
            expands: true,
            maxLines: null,
            textInputAction: TextInputAction.search,
            textAlignVertical: TextAlignVertical.center,
            style: css(16, FontWeight.w400, _ink),
            onChanged: (v) {
              _wait?.cancel();
              _wait = Timer(const Duration(milliseconds: 150), () => setState(() => _query = v));
            },
            // an outside reader types the number and Enter
            onSubmitted: (v) {
              if (_byNo(s, v) != null) _openByNo(s, v);
            },
            decoration: InputDecoration(filled: true, fillColor: Colors.white, isDense: true, hintText: 'ابحث برقم الفاتورة أو الاسم أو المادة...', hintMaxLines: 1, hintStyle: css(16, FontWeight.w400, const Color(0xFF757575)), contentPadding: const EdgeInsets.symmetric(horizontal: 14), enabledBorder: line(wSoftLine), focusedBorder: line(wNavy)),
          ),
        ),
        const SizedBox(width: 8),
        Box(key: const Key('bill-scan'), width: 54.16, height: 48, color: Colors.white, border: wSoftLine, radius: 12, label: 'مسح باركود فاتورة', onTap: _scan, child: const WebIc('lu_scan_barcode', size: 22)),
      ]),
    );
    final note = 'المعروض ${list.length} فاتورة${shown.length >= _listed ? ' — القائمة الافتراضية آخر 300 فاتورة، ولعرض الأقدم اختر تاريخاً.' : '.'}';
    final older = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 14),
      Text(note, style: css(13.33, FontWeight.w700, wMute, 20)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          flex: 175,
          child: Box(
            key: const Key('bill-older-from'),
            height: 48,
            color: Colors.white,
            border: wControl,
            borderWidth: 2,
            radius: 12,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            onTap: _pickFrom,
            child: Row(textDirection: TextDirection.ltr, children: [
              Text(_picked == null ? 'mm/dd/yyyy' : '${_picked!.substring(5, 7)}/${_picked!.substring(8, 10)}/${_picked!.substring(0, 4)}', textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, _ink)),
              const Spacer(),
              const WebIc('lu_calendar_days', size: 16, color: _ink),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(flex: 208, child: Box(key: const Key('bill-older-load'), height: 48, color: Colors.white, border: wSoftLine, radius: 12, onTap: _loadOlder, child: Text('تحميل الفواتير من هذا التاريخ', maxLines: 1, style: css(13.6, FontWeight.w800, wNavy, 20)))),
      ]),
    ]);
    final empty = list.isEmpty ? (s.invoices.loading ? 'جاري التحميل' : 'لا توجد فواتير صادرة بعد.') : null;
    return ListView.builder(
      padding: _pad(),
      itemCount: list.length + 3,
      itemBuilder: (c, i) {
        if (i == 0) return Padding(padding: const EdgeInsets.only(bottom: 10), child: search);
        if (i == list.length + 1) return empty == null ? const SizedBox.shrink() : _none(empty);
        if (i == list.length + 2) return older;
        return _card(s, list[i - 1]);
      },
    );
  }

  /// invoice.js billCardHtml.
  Widget _card(AppState s, Json inv, {List<Widget>? actions}) {
    final id = str(inv['id']);
    final r = s.role;
    final cancelled = inv['cancelled'] == true;
    final rest = invRemaining(inv);
    final (state, color) = syncStateOf(s, id);
    final unsent = state != 'متزامنة';
    final count = inv['items'] is List ? (inv['items'] as List).length : 0;
    final time = _time(inv['issuedTs']);
    final mayDelete = cancelled && r != null && (r.owner || (r.can('deleteOwn') && inv['byUid'] == r.uid));
    Widget act(String key, String icon, String label, VoidCallback onTap, {bool danger = false}) => Expanded(
          child: Box(key: Key('$key-$id'), height: 44, color: Colors.white, border: danger ? wRed : wNavy, radius: 12, label: label, onTap: onTap, child: WebIc(icon, size: 18, color: danger ? wRed : wNavy)),
        );
    Widget tag(String text, Color bg, Color fg) => Padding(
          padding: const EdgeInsetsDirectional.only(start: 8),
          child: Container(padding: const EdgeInsets.symmetric(horizontal: 8), decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)), child: Text(text, maxLines: 1, style: css(12, FontWeight.w800, fg, 22))),
        );
    final buttons = actions ??
        [
          act('card-view', 'lu_eye', 'معاينة', () => _view(id)),
          if (inv['issued'] == true && !cancelled) ...[
            act('card-edit', 'lu_pencil', 'تعديل', () => _edit(inv, items: true)),
            act('card-data', 'lu_file_pen', 'تعديل بيانات', () => _edit(inv, items: false)),
          ],
          if (unsent) Expanded(child: Box(key: Key('card-sync-$id'), height: 44, color: Colors.white, border: wNavy, radius: 12, onTap: () => _go(BillTab.sync), child: Text('معالجة', style: css(13.6, FontWeight.w800, wNavy, 20)))),
          if (mayDelete) act('card-delete', 'lu_trash', 'حذف نهائي', () => _delete(inv), danger: true),
        ];
    return Opacity(
      opacity: cancelled ? .85 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(const Color(0x140F1C38), 0, 1, 3)]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GestureDetector(
            key: Key('inv-$id'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _view(id),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                height: 24.47,
                child: Row(children: [
                  Text(str(inv['no']), maxLines: 1, textDirection: TextDirection.ltr, style: css(16, FontWeight.w700, _ink, 24)),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (cancelled) tag(s.outbox.cancelPending(id) ? 'قيد الإلغاء' : 'ملغاة', wRedSoft, wRed),
                        if (rest > 0) tag('آجل ${fmtNum(rest)}', const Color(0xFFFFEDD5), const Color(0xFFC2410C)),
                        if (unsent) tag(state, color == wRed ? wRedSoft : const Color(0xFFFFEDD5), color),
                      ]),
                    ),
                  ),
                  Row(textDirection: TextDirection.rtl, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                    Text(fmtNum(invTotalOf(inv)), style: css(16.32, FontWeight.w900, wNavy, 24.47)),
                    const SizedBox(width: 3),
                    Text('د.ع', style: css(12, FontWeight.w700, wMute, 18)),
                  ]),
                ]),
              ),
              const SizedBox(height: 4),
              SizedBox(height: 21.61, child: Text(str(inv['customer']).isEmpty ? 'بدون اسم' : str(inv['customer']), maxLines: 1, overflow: TextOverflow.ellipsis, style: css(14.4, FontWeight.w700, _ink, 21.6))),
              const SizedBox(height: 4),
              SizedBox(height: 18, child: Text('${dateDMY(inv['date'])}${time.isEmpty ? '' : ' \u2066$time\u2069'} • $count مادة${str(inv['by']).isEmpty ? '' : ' • ${str(inv['by'])}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w400, wMute, 18))),
            ]),
          ),
          const SizedBox(height: 8),
          Row(children: [for (final (i, b) in buttons.indexed) ...[if (i > 0) const SizedBox(width: 8), b]]),
        ]),
      ),
    );
  }

  // ---- لم تُزامن ----
  Widget _sync(AppState s) {
    final ops = [...problemOps(s), ...waitingStock(s), ...waitingEdits(s), for (final o in s.outbox.ops) if ((o.kind == 'sale' || o.kind == 'cancel') && !o.failed && !s.outbox.isStale(o)) o];
    final again = [for (final o in ops) if (o.kind == 'sale' && o.uid == s.role?.uid) o];
    return ListView(padding: _pad(), children: [
      Text('فواتير حُفظت على هذا الجهاز لكن لم ينخصم مخزنها من السحابة أو لم تصل إليها. الإعادة آمنة: لا يتكرر الخصم.', style: css(12.8, FontWeight.w400, wSec, 19.2)),
      const SizedBox(height: 18),
      if (again.isNotEmpty) ...[
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Box(
            key: const Key('sync-all'),
            width: 216.25,
            height: 48,
            color: Colors.white,
            border: wSoftLine,
            radius: 12,
            // sending a sale again is safe: the server takes it once
            onTap: () => s.busy(() async {
              for (final o in again) {
                await s.outbox.retry(o.seq).timeout(const Duration(seconds: 4), onTimeout: () {});
              }
            }),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const WebIc('lu_refresh_cw', size: 16.31),
              const SizedBox(width: 6),
              Text('إعادة المحاولة لكل الفواتير', maxLines: 1, style: css(13.6, FontWeight.w800, wNavy, 20)),
            ]),
          ),
        ),
        const SizedBox(height: 20),
      ],
      for (final o in ops) ProblemCard(o, web: true, key: ValueKey(o.seq)),
      if (ops.isEmpty)
        Padding(
          padding: const EdgeInsets.all(30),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(child: Text('كل الفواتير متزامنة مع السحابة', maxLines: 1, style: css(16, FontWeight.w700, wMute, 24))),
            const SizedBox(width: 6),
            const WebIc('lu_circle_check', size: 18, color: wMute),
          ]),
        ),
    ]);
  }

  // ---- الآجل ----
  Widget _debt(AppState s) {
    final list = s.invoiceView.where((b) => invRemaining(b) > 0).toList();
    final total = list.fold<double>(0, (a, b) => a + invRemaining(b));
    return ListView.builder(
      padding: _pad(),
      itemCount: list.length + 2,
      itemBuilder: (c, i) {
        if (i == 0) {
          return Container(
            key: const Key('debt-total'),
            height: 61.6,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: wNavy, borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              Text('إجمالي الآجل', style: css(16, FontWeight.w400, Colors.white, 24)),
              const SizedBox(width: 12),
              Expanded(child: Text('${fmtNum(total)} د.ع', maxLines: 1, style: css(22.4, FontWeight.w700, const Color(0xFFF4B73F), 33.6))),
              Text('${list.length} فاتورة', style: css(13.33, FontWeight.w400, Colors.white, 20)),
            ]),
          );
        }
        if (i == list.length + 1) return list.isEmpty ? _none('لا توجد ديون') : const SizedBox.shrink();
        final inv = list[i - 1];
        final id = str(inv['id']);
        return _card(s, inv, actions: [
          Expanded(
            child: Box(
              key: Key('debt-pay-$id'),
              height: 48,
              color: const Color(0xFFF4B73F),
              radius: 12,
              onTap: () {
                final block = s.payBlock;
                if (block != null) {
                  unawaited(_refuse('لا يمكن تسجيل الدفعة', block));
                } else {
                  unawaited(payInvoice(context, inv));
                }
              },
              child: Text('تسديد', style: css(13.6, FontWeight.w800, wNavy, 20)),
            ),
          ),
        ]);
      },
    );
  }

  // ---- التقارير ----
  Widget _reports(AppState s) {
    final r = report(s.invoiceView, _range, s.today.toLocal(), label: (it) => billPartLabel(it, (pid) => s.product('$pid')));
    Widget range(ReportRange v, String label) => Expanded(
          child: Box(key: Key('range-${v.name}'), height: 44, color: _range == v ? wNavy : Colors.white, border: _range == v ? wNavy : wSoftLine, radius: 12, onTap: () => setState(() => _range = v), child: Text(label, style: css(13.33, FontWeight.w800, _range == v ? Colors.white : wNavy, 20))),
        );
    Widget card(String label, String value, {bool profit = false}) => Container(
          key: Key('rep-$label'),
          height: 72.8,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: profit ? const Color(0xFFECFDF5) : Colors.white, borderRadius: BorderRadius.circular(14), border: profit ? Border.all(color: const Color(0xFF6EE7B7)) : null),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: css(12, FontWeight.w700, wMute, 18)),
            const SizedBox(height: 2),
            Text(value, maxLines: 1, style: css(19.2, FontWeight.w700, profit ? const Color(0xFF047857) : wNavy, 28.8)),
          ]),
        );
    Widget pair(Widget a, Widget b) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Row(children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]));
    Widget heading(String text) => Padding(padding: const EdgeInsets.fromLTRB(2, 8, 2, 0), child: Text(text, style: css(14.4, FontWeight.w700, wNavy, 21.6)));
    Widget row(List<Widget> children) => Container(height: 38.39, margin: const EdgeInsets.only(top: 0), padding: const EdgeInsets.symmetric(horizontal: 12), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)), child: Row(children: children));
    Widget record(String name, String about) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => notBuilt(context, name),
          child: Container(
            height: 63.44,
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF2F7)))),
            child: Row(children: [
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 1, style: css(14.08, FontWeight.w700, wText, 17)),
                  const SizedBox(height: 2),
                  Text(about, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12.16, FontWeight.w500, wMute, 19.44)),
                ]),
              ),
              const SizedBox(width: 10),
              Text('‹', textDirection: TextDirection.ltr, style: css(22.4, FontWeight.w400, wMute, 22.4)),
              const SizedBox(width: 4),
            ]),
          ),
        );
    return ListView(padding: _pad(), children: [
      Row(children: [range(ReportRange.today, 'اليوم'), const SizedBox(width: 6), range(ReportRange.week, '7 أيام'), const SizedBox(width: 6), range(ReportRange.month, 'هذا الشهر'), const SizedBox(width: 6), range(ReportRange.all, 'الكل')]),
      const SizedBox(height: 10),
      pair(card('الفواتير', '${r.count}'), card('صافي المبيعات', fmtNum(r.net))),
      pair(card('الخصومات', fmtNum(r.discounts)), card('الآجل', fmtNum(r.owed))),
      if (r.cost > 0) Padding(padding: const EdgeInsets.only(bottom: 8), child: card('الربح التقديري', fmtNum(r.profit), profit: true)),
      if (r.cost > 0 && r.noCost > 0) Text('الربح محسوب من المواد التي لها سعر شراء فقط (${r.noCost} سطر بلا سعر شراء).', style: css(12.16, FontWeight.w400, wMute, 18.24)),
      if (r.cost <= 0) Text('أضف «سعر الشراء» لأصنافك لتظهر أرباحك هنا.', style: css(12.16, FontWeight.w400, wMute, 18.24)),
      if (r.days.length > 1) ...[
        heading('المبيعات اليومية'),
        for (final (date, value) in r.days)
          row([
            SizedBox(width: 78, child: Text(dateDMY(date), style: css(12.48, FontWeight.w700, wSec, 18.72))),
            const SizedBox(width: 8),
            // the web's bar is «flex: 1», which overrides the width it is given:
            // every day draws a full bar there, and so it does here
            Expanded(child: Container(height: 10, decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), gradient: const LinearGradient(colors: [Color(0xFFF4B73F), Color(0xFFB45309)])))),
            const SizedBox(width: 8),
            Text(fmtNum(value), style: css(13.6, FontWeight.w900, wNavy, 20.4)),
          ]),
      ],
      heading('الأكثر مبيعاً'),
      if (r.top.isEmpty) _none('لا مبيعات في هذه الفترة.'),
      for (final (name, qty, value) in r.top)
        row([
          Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: RegExp(r'^[^A-Za-z]*[\u0600-\u06FF]').hasMatch(name) ? TextDirection.rtl : TextDirection.ltr, style: css(13.6, FontWeight.w700, _ink, 20.4))),
          const SizedBox(width: 8),
          Text('× ${fmtNum(qty)}', style: css(11.33, FontWeight.w400, wMute, 17)),
          const SizedBox(width: 8),
          Text(fmtNum(value), style: css(13.6, FontWeight.w900, wNavy, 20.4)),
        ]),
      const SizedBox(height: 16),
      Text('سجلات وتقارير النظام', style: css(15.2, FontWeight.w700, wText, 22.8)),
      const SizedBox(height: 8),
      record('تقرير تطابق المخزون', 'يقارن الكميات الحالية بحركات البيع والإدخال ويكشف الفروقات.'),
      record('سجل الإجراءات', 'من أضاف أو عدّل أو حذف، ومتى.'),
      record('سجل البحث الفاشل', 'كلمات بحث لم تجد نتيجة، لتعرف المواد المطلوبة وغير المتوفرة.'),
    ]);
  }

  // ---- الإعدادات ----
  /// Shown as the web shows it. Changing these writes settings shared by every
  /// device, which this app does not do yet.
  Widget _settings(AppState s) {
    final m = s.invMeta;
    void later() => _toast('يُغيَّر هذا من التطبيق الحالي (الويب) حالياً', SheetKind.warning);
    final filled = [m.addr, m.phone, m.lic, m.ret, m.foot].where((v) => v.trim().isNotEmpty).length;
    final kept = s.products.where((p) => p['noRound'] == true && p['arch'] != true).length;
    Widget field(String label, String value, String hint, {bool ltr = false}) => Container(
          constraints: const BoxConstraints(minHeight: 44),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFCBD5E1)))),
          child: Row(children: [
            Flexible(child: Text(label, style: css(13.6, FontWeight.w800, _ink, 20.4))),
            const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                onTap: later,
                child: Text(value.isEmpty ? hint : value, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: ltr && value.isNotEmpty ? TextDirection.ltr : null, textAlign: ltr && value.isNotEmpty ? TextAlign.right : null, style: css(15.2, FontWeight.w600, value.isEmpty ? wMute : Colors.black, 22.8)),
              ),
            ),
          ]),
        );
    Widget toggle(String name, String about, bool on) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: css(14.08, FontWeight.w700, wNavy, 21.11)),
                const SizedBox(height: 2),
                Text(about, style: css(12, FontWeight.w400, wSub, 20.4)),
              ]),
            ),
            const SizedBox(width: 12),
            WebSwitch(on: on, onTap: later),
          ]),
        );
    Widget section(String key, String title, bool everywhere, String summary, List<Widget> body) {
      final open = _openSections.contains(key);
      return Container(
        key: Key('set-$key'),
        margin: const EdgeInsets.only(bottom: 22),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE2E8F0))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => open ? _openSections.remove(key) : _openSections.add(key)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, maxLines: 1, style: css(16, FontWeight.w800, wText, 24)),
                    const SizedBox(height: 3),
                    Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(14, FontWeight.w600, wMute, 21)),
                  ]),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(color: everywhere ? const Color(0xFFE0F2FE) : const Color(0xFFEEF2F7), borderRadius: BorderRadius.circular(99)),
                  child: Text(everywhere ? 'كل الأجهزة' : 'هذا الجهاز', maxLines: 1, style: css(12, FontWeight.w700, everywhere ? const Color(0xFF0369A1) : wSec, 20)),
                ),
                const SizedBox(width: 18),
                const WebIc('lu_chevron_right', size: 20, color: wSec),
              ]),
            ),
          ),
          if (open) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body)),
        ]),
      );
    }

    final hint = css(12.16, FontWeight.w400, wMute, 18.24);
    return ListView(padding: EdgeInsets.fromLTRB(10, 24, 10, 30 + MediaQuery.paddingOf(context).bottom), children: [
      Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: Column(children: [
          section('id', 'هوية الفاتورة', true, 'مُدخل $filled من 5', [
            field('العنوان', m.addr, 'مثال: البصرة - ...'),
            field('الهاتف', m.phone, '', ltr: true),
            field('رقم تسجيل الصيدلاني أو رقم الإجازة', m.lic, 'يظهر أسفل الهاتف في الفاتورة'),
            field('سياسة الإرجاع', m.ret, 'مثال: الأدوية المباعة لا تُرد ولا تُستبدل بعد الاستلام'),
            field('سطر أسفل الفاتورة', m.foot, 'مثال: شكراً لثقتكم'),
          ]),
          section('sig', 'التوقيع والختم', false, 'التوقيع: لا · الختم: لا', [
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final label in ['صورة التوقيع', 'صورة الختم', 'إزالة الصورتين'])
                Box(
                  height: 48,
                  color: Colors.white,
                  border: wSoftLine,
                  radius: 12,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: null,
                  onTap: later,
                  child: Center(
                    widthFactor: 1,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (label == 'صورة التوقيع') ...[const WebIc('lu_pencil', size: 18, color: wNavy), const SizedBox(width: 8)],
                      Text(label, style: css(13.6, FontWeight.w800, wNavy, 20)),
                    ]),
                  ),
                ),
            ]),
            const SizedBox(height: 6),
            Text('التوقيع والختم يظهران في فاتورة A4 فقط. إن تركت الصورتين فارغتين يبقى مكانهما فارغاً لتوقّع وتختم بيدك بعد الطباعة.', style: hint),
          ]),
          section('cont', 'محتوى الفاتورة', true, 'تاريخ النفاذ: ${m.showExpiry ? 'يظهر' : 'مخفي'}', [
            toggle('إظهار تاريخ النفاذ', 'يظهر تحت اسم المادة في الفاتورة الحرارية وفاتورة A4. الافتراضي: يظهر.', m.showExpiry),
          ]),
          section('sale', 'شاشة البيع', false, 'جرد أول بيع: متوقف · مستثنى: $kept', [
            toggle('طلب جرد المادة عند أول بيع', 'للمواد غير المجرودة في وضع التأسيس: يظهر تنبيه على المادة داخل شاشة البيع، وبالضغط عليه تُدخل عدد العلب وعدد الأجزاء والسعر فتصبح المادة مجرودة. متوقف افتراضياً، ويتطلب صلاحية تعديل المواد.', false),
            Text('المواد المستثناة من تسوية السعر', style: css(14, FontWeight.w800, wSec, 21)),
            Text('المواد المستثناة لا يتغير سعرها عند ضغط «تسوية السعر» في شاشة البيع، كالسرنجة (تبقى بسعرها).', style: hint),
          ]),
        ]),
      ),
      const SizedBox(height: 4),
      GestureDetector(
        key: const Key('bill-print-settings'),
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PrintSettingsScreen())),
        child: SizedBox(
          height: 63.44,
          child: Row(children: [
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('إعدادات الطباعة والمعاينة', maxLines: 1, style: css(14.08, FontWeight.w700, wText, 17)),
                const SizedBox(height: 2),
                Text('الطابعة الحرارية، الطباعة العادية، المعاينة', maxLines: 1, style: css(12.16, FontWeight.w500, wMute, 19.44)),
              ]),
            ),
            Text('‹', textDirection: TextDirection.ltr, style: css(22.4, FontWeight.w400, wMute, 22.4)),
            const SizedBox(width: 4),
          ]),
        ),
      ),
    ]);
  }
}

class _Tab extends StatefulWidget {
  const _Tab(this.tab, this.icon, this.label, {required this.on, required this.onTap, this.badge = 0});
  final BillTab tab;
  final String icon, label;
  final bool on;
  final int badge;
  final VoidCallback onTap;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  /// The chosen tab is brought into sight.
  void _show() {
    if (widget.on) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _show();
  }

  @override
  void didUpdateWidget(_Tab old) {
    super.didUpdateWidget(old);
    if (!old.on) _show();
  }

  @override
  Widget build(BuildContext context) {
    final ink = widget.on ? Colors.white : wNavy;
    return Box(
      key: Key('bill-tab-${widget.tab.name}'),
      height: 44,
      color: widget.on ? wNavy : Colors.white,
      border: widget.on ? wNavy : wControl,
      radius: 12,
      alignment: null,
      padding: const EdgeInsets.symmetric(horizontal: 15),
      onTap: widget.onTap,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        WebIc(widget.icon, size: 16.8, color: ink),
        const SizedBox(width: 5),
        Text(widget.label, maxLines: 1, style: css(14, FontWeight.w800, ink, 20)),
        if (widget.badge > 0) ...[
          const SizedBox(width: 5),
          Container(
            key: const Key('sync-badge'),
            height: 12,
            constraints: const BoxConstraints(minWidth: 18.91),
            padding: const EdgeInsets.symmetric(horizontal: 5),
            decoration: BoxDecoration(color: const Color(0xFFDC2626), borderRadius: BorderRadius.circular(10)),
            child: Center(widthFactor: 1, child: Text('${widget.badge}', style: css(12, FontWeight.w800, Colors.white, 12))),
          ),
        ],
      ]),
    );
  }
}
