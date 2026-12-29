// «الفواتير» (admin.html #billView), the phone's own design (Saad, 28/12):
// a bar at the bottom (الفواتير · الآجل · التقارير · الإعدادات), the state of
// each invoice on its card, and the receipt in a framed pop-up. The web keeps
// its tabs «معاينة الفاتورة» and «لم تُزامن»; the phone has neither.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/customers.dart';
import '../../core/js.dart';
import '../../core/print/document.dart';
import '../../core/reports.dart';
import '../../core/roles.dart';
import '../../core/search.dart';
import '../../core/recon.dart';
import '../../core/sale/writes.dart';
import '../../data/invoice_repo.dart';
import '../app_state.dart';
import '../selling.dart';
import '../web/css.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../web/tools.dart';
import '../widgets/common.dart' show appNotice;
import '../widgets/payments.dart';
import '../widgets/selling.dart';
import 'edit_data.dart';
import 'print.dart';
import 'sale.dart';
import 'scanner.dart';

/// The synchronisation state of one invoice, as a label and a colour.
(String, Color) syncStateOf(AppState s, String id) {
  final ops = s.outbox.ops.where((o) => o.touches(id));
  // the web's own words for a sale that has not reached the cloud
  if (ops.any((o) => o.kind == 'sale' && (o.failed || s.outbox.isStale(o)))) return ('لم تنخصم من مخزن السحابة', wRed);
  if (ops.any((o) => o.kind == 'sale')) return ('لم تُرفع للسحابة', const Color(0xFFC2410C));
  if (ops.any((o) => o.failed || s.outbox.isStale(o))) return ('لم تتزامن', wRed);
  if (ops.any((o) => o.isEdit)) return ('قيد التأكد', const Color(0xFFC2410C));
  if (ops.isNotEmpty) return ('بانتظار الإرسال', const Color(0xFFC2410C));
  return ('متزامنة', wGreen);
}

enum BillTab { issued, debt, reports, settings }

/// The bar at the bottom, right to left.
const _tabs = [
  (BillTab.issued, 'lu_receipt_text', 'الفواتير'),
  (BillTab.debt, 'lu_credit_card', 'الآجل'),
  (BillTab.reports, 'lu_chart_column', 'التقارير'),
  (BillTab.settings, 'lu_settings', 'الإعدادات'),
];

/// The state on a card's corner: synced, or not yet.
const _syncedText = 'متزامنة', _unsyncedText = 'لم تُزامن';
const _okInk = Color(0xFF15803D), _okSoft = Color(0xFFDCFCE7);
const _waitInk = Color(0xFFC2410C), _waitSoft = Color(0xFFFFEDD5);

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

  /// An invoice to show in its pop-up as the page opens.
  final String? open;

  @override
  State<IssuedScreen> createState() => _IssuedScreenState();
}

/// One invoice: the page, with that invoice's pop-up open.
class InvoiceScreen extends StatelessWidget {
  const InvoiceScreen(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) => IssuedScreen(open: id);
}

class _IssuedScreenState extends State<IssuedScreen> {
  BillTab _tab = BillTab.issued;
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
    _app = AppScope.read(context);
    _root = Navigator.of(context, rootNavigator: true);
    if (_started) return;
    _started = true;
    final s = AppScope.read(context);
    // after the first frame: these notify listeners
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(s.invoices.reload().then((_) => s.invoices.refresh()));
      unawaited(s.outbox.pump());
      unawaited(s.loadSigns());
      final open = widget.open;
      if (open != null && mounted) _view(open);
    });
  }

  /// Kept for [dispose], which may not look up the tree.
  AppState? _app;
  NavigatorState? _root;

  /// Leaving within a second and a half of the last letter still saves it.
  void _flushLeaving() {
    final app = _app, root = _root;
    if (_typed.isEmpty || app == null || app.role == null) return;
    final changes = Map<String, dynamic>.of(_typed);
    _typed.clear();
    // after this frame: saving redraws the app, which dispose must not
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(app.saveSetting('invMeta', changes).catchError((Object e) async {
        if (root != null && root.mounted) await appNotice(root.context, title: 'لم يُحفظ الإعداد', text: e is Refused ? e.message : 'تأكد من الاتصال ثم راجع الإعدادات.');
      }));
    });
  }

  @override
  void dispose() {
    _flushLeaving();
    _wait?.cancel();
    _metaWait?.cancel();
    _q.dispose();
    _rn.dispose();
    for (final c in _meta.values) {
      c.dispose();
    }
    for (final f in _metaFocus.values) {
      f.dispose();
    }
    super.dispose();
  }

  void _go(BillTab tab) {
    if (_tab == BillTab.settings) unawaited(_flush());
    setState(() => _tab = tab);
  }

  /// The eye, a scanned number, or an invoice opened from elsewhere.
  void _view(String id) {
    final inv = AppScope.read(context).invoiceView.where((i) => i['id'] == id).firstOrNull;
    if (inv == null) return _toast('لم يُعثر على الفاتورة');
    unawaited(showInvoicePopup(context, id));
  }

  /// The rotating arrows on «لم تُزامن»: a sale of this user is sent again at
  /// once (the server takes it once, as «إعادة المحاولة لكل الفواتير» did);
  /// anything else opens its card, with its reason and its choices.
  Future<void> _resync(AppState s, Json inv) async {
    final id = str(inv['id']);
    final ops = [for (final o in s.outbox.ops) if (o.touches(id)) o];
    if (ops.isEmpty) return;
    final uid = s.role?.uid;
    final direct = ops.every((o) => o.kind == 'sale' && o.uid == uid && !(o.isFinalOnce && (o.failed || s.outbox.isStale(o))));
    if (!direct) return showSyncPopup(context, id, str(inv['no']));
    await s.busy(() async {
      for (final o in ops) {
        await s.outbox.retry(o.seq).timeout(const Duration(seconds: 4), onTimeout: () {});
      }
    });
    if (!mounted) return;
    final (state, _) = syncStateOf(s, id);
    _toast(state == _syncedText ? 'تمت مزامنة الفاتورة' : 'لم تتم المزامنة بعد، تأكد من الاتصال', state == _syncedText ? SheetKind.info : SheetKind.danger);
  }

  void _toast(String text, [SheetKind kind = SheetKind.info]) => webToast(context, text, kind: kind);

  Future<void> _refuse(String title, String text) => webSheet(context, kind: SheetKind.info, title: title, text: text, confirm: 'حسناً');

  /// Newest issue first, as the web orders its list.
  List<Json> _byIssue(List<Json> list) {
    String at(Json b) => truthy(b['issuedTs']) ? str(b['issuedTs']) : str(b['issuedAt']);
    return [...list]..sort((a, b) {
        final c = at(b).compareTo(at(a));
        return c != 0 ? c : str(a['id']).compareTo(str(b['id']));
      });
  }

  List<Json> _shown(AppState s) {
    final all = _byIssue(s.invoiceView);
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
      _toast('حُذفت الفاتورة نهائياً');
    } on Refused catch (e) {
      if (mounted) await _refuse(e is Unconfirmed ? 'لم يتأكد الحذف' : 'تعذر الحذف', e.message);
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
    // staff have only the invoices themselves: no bar
    final owner = s.isOwner;
    final tab = owner ? _tab : BillTab.issued;
    return Scaffold(
      backgroundColor: wBarBg,
      bottomNavigationBar: owner ? _BottomBar(on: tab, onTap: _go) : null,
      body: Column(children: [
        WebHeader(title: 'الفواتير', icon: const WebIc('lu_receipt_text', size: 20.16, color: wTitle), actions: headerTools(context)),
        // only while something needs saying
        const PendingBar(),
        if (InvoiceRepo.fullHistory(s.role ?? Role.provisional(''))) const IncompleteBar(),
        if (s.invoices.offline)
          Container(width: double.infinity, height: 28, alignment: Alignment.center, color: wLine, child: Text('تعذّر الاتصال: المعروض هو المحفوظ على الهاتف', maxLines: 1, style: css(12.5, FontWeight.w800, wNavy))),
        Expanded(
          child: switch (tab) {
            BillTab.issued => _list(s),
            BillTab.debt => _debt(s),
            BillTab.reports => _reports(s),
            BillTab.settings => _settings(s),
          },
        ),
      ]),
    );
  }

  // the bar at the bottom takes the room the web left below its last line
  EdgeInsets _pad() => EdgeInsets.fromLTRB(10, 10, 10, (AppScope.read(context).isOwner ? 24 : 130) + MediaQuery.paddingOf(context).bottom);


  Widget _none(String text) => Padding(padding: const EdgeInsets.all(30), child: Text(text, textAlign: TextAlign.center, style: css(16, FontWeight.w700, wMute, 24)));

  // ---- الصادرة ----
  Widget _list(AppState s) {
    final shown = _shown(s);
    final toks = normSearch(_query.trim()).split(' ').where((t) => t.isNotEmpty).toList();
    final list = toks.isEmpty
        ? shown
        : _byIssue(s.invoiceView).where((b) {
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
          child: Box(
            key: const Key('bill-older-from'),
            height: 48,
            color: Colors.white,
            border: wControl,
            borderWidth: 2,
            radius: 12,
            // at 360px the box is 124 wide: the date and its picture need the room
            padding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width < 380 ? 8 : 14),
            onTap: _pickFrom,
            child: Row(textDirection: TextDirection.ltr, children: [
              Text(_picked == null ? 'mm/dd/yyyy' : '${_picked!.substring(5, 7)}/${_picked!.substring(8, 10)}/${_picked!.substring(0, 4)}', textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, _ink)),
              const Spacer(),
              const WebIc('lu_calendar_days', size: 16, color: _ink),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(width: 207.56, child: Box(key: const Key('bill-older-load'), height: 48, color: Colors.white, border: wSoftLine, radius: 12, onTap: _loadOlder, child: Text('تحميل الفواتير من هذا التاريخ', maxLines: 1, style: css(13.6, FontWeight.w800, wNavy, 20)))),
      ]),
    ]);
    final empty = list.isEmpty ? (s.invoices.loading ? 'جاري التحميل' : 'لا توجد فواتير صادرة بعد.') : null;
    return ListView.builder(
      padding: _pad(),
      itemCount: list.length + 3,
      itemBuilder: (c, i) {
        if (i == 0) return Padding(padding: const EdgeInsets.only(bottom: 10), child: search);
        if (i == list.length + 1) return empty == null ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(bottom: 7), child: _none(empty));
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
    final (state, _) = syncStateOf(s, id);
    final unsent = state != _syncedText;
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
          if (mayDelete) act('card-delete', 'lu_trash', 'حذف نهائي', () => _delete(inv), danger: true),
        ];
    // Saad's sample: the state sits in the corner where the amount was, and the
    // amount goes down beside the name; the card keeps its height.
    final badge = _SyncBadge(key: Key('card-state-$id'), synced: !unsent, onTap: unsent ? () => _resync(s, inv) : null);
    return Opacity(
      opacity: cancelled ? .85 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(const Color(0x140F1C38), 0, 1, 3)]),
        child: Stack(children: [
          Padding(
            padding: const EdgeInsets.all(10),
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
                          ]),
                        ),
                      ),
                      // the corner is the state's
                      const SizedBox(width: _SyncBadge.room),
                    ]),
                  ),
                  // 4 + 21.61 before: the taller amount line takes the gap
                  const SizedBox(height: 1.14),
                  SizedBox(
                    height: 24.47,
                    child: Row(children: [
                      Expanded(child: Text(str(inv['customer']).isEmpty ? 'بدون اسم' : str(inv['customer']), maxLines: 1, overflow: TextOverflow.ellipsis, style: css(14.4, FontWeight.w700, _ink, 21.6))),
                      const SizedBox(width: 8),
                      Row(textDirection: TextDirection.rtl, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                        Text(fmtNum(invTotalOf(inv)), key: Key('card-total-$id'), style: css(16.32, FontWeight.w900, wNavy, 24.47)),
                        const SizedBox(width: 3),
                        Text('د.ع', style: css(12, FontWeight.w700, wMute, 18)),
                      ]),
                    ]),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(height: 18, child: Text('${dateDMY(inv['date'])}${time.isEmpty ? '' : ' \u2066$time\u2069'} • $count مادة${str(inv['by']).isEmpty ? '' : ' • ${str(inv['by'])}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w400, wMute, 18))),
                ]),
              ),
              const SizedBox(height: 8),
              Row(children: [for (final (i, b) in buttons.indexed) ...[if (i > 0) const SizedBox(width: 8), b]]),
            ]),
          ),
          PositionedDirectional(top: 0, end: 0, child: badge),
        ]),
      ),
    );
  }

  // ---- الآجل ----
  Widget _debt(AppState s) {
    // renderDebt: every invoice held, not only the newest 300 of the list
    final list = _byIssue(s.invoiceView).where((b) => invRemaining(b) > 0).toList();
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
    final r = report(_byIssue(s.invoiceView), _range, s.today.toLocal(), label: (it) => billPartLabel(it, (pid) => s.product('$pid')));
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
    Widget pair(Widget a, Widget b, [double gap = 8]) => Padding(padding: EdgeInsets.only(bottom: gap), child: Row(children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]));
    Widget heading(String text) => Padding(padding: const EdgeInsets.fromLTRB(2, 8, 2, 0), child: Text(text, style: css(14.4, FontWeight.w700, wNavy, 21.6)));
    Widget row(List<Widget> children) => Container(height: 38.39, margin: const EdgeInsets.only(top: 0), padding: const EdgeInsets.symmetric(horizontal: 12), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)), child: Row(children: children));
    Widget record(String name, String about, [VoidCallback? open]) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: open ?? () => notBuilt(context, name),
          child: Container(
            // a description that needs a second line (360px) makes its row taller, as on the web
            constraints: const BoxConstraints(minHeight: 63.44),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF2F7)))),
            child: Row(children: [
              const SizedBox(width: 4),
              Expanded(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 1, style: css(14.08, FontWeight.w700, wText, 17)),
                  const SizedBox(height: 2),
                  Text(about, style: css(12.16, FontWeight.w500, wMute, 19.44)),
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
      pair(card('الخصومات', fmtNum(r.discounts)), card('الآجل', fmtNum(r.owed)), r.cost > 0 ? 8 : 0),
      if (r.cost > 0) card('الربح التقديري', fmtNum(r.profit), profit: true),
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
      const SizedBox(height: 23),
      Text('سجلات وتقارير النظام', style: css(15.2, FontWeight.w700, wText, 22.8)),
      const SizedBox(height: 9),
      record('تقرير تطابق المخزون', 'يقارن الكميات الحالية بحركات البيع والإدخال ويكشف الفروقات.', _recon),
      record('سجل الإجراءات', 'من أضاف أو عدّل أو حذف، ومتى.'),
      record('سجل البحث الفاشل', 'كلمات بحث لم تجد نتيجة، لتعرف المواد المطلوبة وغير المتوفرة.'),
    ]);
  }

  // ---- الإعدادات ----
  final _meta = <String, TextEditingController>{};
  final _metaFocus = <String, FocusNode>{};
  Timer? _metaWait;
  final _typed = <String, String>{};
  final _rn = TextEditingController();

  /// The web saves a second and a half after the last letter.
  void _type(String key, String value) {
    _typed[key] = value;
    _metaWait?.cancel();
    _metaWait = Timer(const Duration(milliseconds: 1500), _flush);
  }

  Future<void> _flush() async {
    _metaWait?.cancel();
    if (_typed.isEmpty || !mounted) return;
    final changes = Map<String, dynamic>.of(_typed);
    _typed.clear();
    await _save('invMeta', changes);
  }

  Future<void> _save(String field, Json changes) async {
    final s = AppScope.read(context);
    try {
      await s.busy(() => s.saveSetting(field, changes));
    } on Refused catch (e) {
      if (mounted) await _refuse(e is Unconfirmed ? 'لم يتأكد الحفظ' : 'لم يُحفظ الإعداد', e.message);
    }
  }

  Future<void> _picture({required bool isStamp}) async {
    final s = AppScope.read(context);
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 420, maxHeight: 420);
      if (file == null) return;
      await s.setSign(isStamp: isStamp, bytes: await file.readAsBytes());
    } catch (_) {
      if (mounted) _toast('تعذّر فتح الصورة', SheetKind.danger);
    }
  }

  Future<void> _clearPictures() async {
    final s = AppScope.read(context);
    if (await webSheet(context, kind: SheetKind.question, title: 'إزالة الصورتين؟', text: 'سيُحذف التوقيع والختم المحفوظان.', confirm: 'إزالة', cancel: 'إلغاء') != 'ok') return;
    await s.setSign(isStamp: false);
    await s.setSign(isStamp: true);
  }

  Future<void> _exclude(Json p, bool on) async {
    final s = AppScope.read(context);
    if (!on && await webSheet(context, kind: SheetKind.question, title: 'إزالة الاستثناء؟', text: 'ستعود المادة «${s.forms.dispName(p)}» تدخل في تسوية السعر.', confirm: 'نعم، أزل', cancel: 'إلغاء') != 'ok') return;
    if (!mounted) return;
    try {
      final shown = await s.busy(() => s.setNoRound(intOf(p['id']), on));
      if (mounted && on) setState(_rn.clear);
      if (mounted && !shown) _toast('حُفظ على السحابة، ويظهر هنا بعد المزامنة', SheetKind.info);
    } on Refused catch (e) {
      if (mounted) await _refuse(e is Unconfirmed ? 'لم يتأكد الحفظ' : 'لم يُحفظ', e.message);
    }
  }

  /// recon.js openRecon: the last seven days of movements.
  Future<void> _recon() async {
    final s = AppScope.read(context);
    final since = s.today.toUtc().subtract(const Duration(days: 7)).toIso8601String();
    final Recon r;
    try {
      final docs = await s.busy(() => s.remote.fetchMovesSince(since).timeout(const Duration(seconds: 20)));
      r = recon([for (final d in docs) d.data]);
    } catch (_) {
      if (mounted) await _refuse('تعذّر قراءة الحركات', 'يلزم اتصال بالإنترنت.');
      return;
    }
    if (!mounted) return;
    String name(String id) {
      final p = s.product(id);
      return p == null ? id : s.forms.dispName(p);
    }

    const kinds = {'sale': 'بيع', 'cancel': 'إلغاء', 'purchase': 'وارد', 'count': 'جرد'};
    final short = [for (final p in s.products) if (intOf(p['qty']) < 0) p];
    final body = css(13.6, FontWeight.w400, wText, 25.8);
    final small = css(11.3, FontWeight.w400, wSub, 20);
    await webSheet(context,
        kind: SheetKind.info,
        title: 'تقرير تطابق المخزون',
        confirm: 'إغلاق',
        body: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .5),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('آخر 7 أيام: ${fmtNum(r.sales)} بيع، ${fmtNum(r.cancels)} إلغاء، ${fmtNum(r.edits)} تعديل.', style: body),
              if (r.moves == 0) Text('لا توجد حركات مسجّلة بعد في هذه المدة.', style: body.copyWith(color: wMute)),
              if (r.gaps.isEmpty)
                Text('✓ لا توجد فروقات بين حركات البيع والإلغاء.', style: body.copyWith(color: const Color(0xFF15803D)))
              else ...[
                Text('فروقات بين الحركات (${fmtNum(r.gaps.length)}):', style: body.copyWith(color: const Color(0xFFB45309), fontWeight: FontWeight.w800)),
                for (final g in r.gaps.take(40)) ...[
                  Text(name(g.pid), style: body),
                  Text('قبل ${kinds[g.kind] ?? 'تعديل'}${g.no.isEmpty ? '' : ' فاتورة ${g.no}'}${g.by.isEmpty ? '' : ' (${g.by})'} تغيّر الرصيد بمقدار ${fmtNum(g.diff)}${g.diffLoose == 0 ? '' : ' والمفرد ${fmtNum(g.diffLoose)}'} دون حركة مسجّلة (جرد أو وارد أو تعديل يدوي أو عملية من جهاز غير محدّث).', style: small),
                  const Divider(height: 10),
                ],
              ],
              if (short.isNotEmpty) ...[
                Text('مواد برصيد سالب (${fmtNum(short.length)}):', style: body.copyWith(color: wRed, fontWeight: FontWeight.w800)),
                for (final p in short.take(30)) Text('${s.forms.dispName(p)} — ${fmtNum(intOf(p['qty']))}', style: body),
              ],
            ]),
          ),
        ));
  }

  /// The settings of the web's tab. What every phone shares is written to the
  /// cloud (manager, write switch, connection); the pictures stay here.
  Widget _settings(AppState s) {
    final m = s.invMeta;
    final posCount = truthy(s.scan['posCount']);
    final off = !s.sellingOn;
    void locked() => _toast('البيع غير مفعّل على هذا الهاتف', SheetKind.warning);
    final filled = [m.addr, m.phone, m.lic, m.ret, m.foot].where((v) => v.trim().isNotEmpty).length;
    final kept = [for (final p in s.products) if (truthy(p['noRound']) && p['arch'] != true) p]..sort((a, b) => str(a['name']).compareTo(str(b['name'])));
    final q = _rn.text.trim();
    final found = q.isEmpty ? const <Json>[] : s.search(q).where((p) => p['arch'] != true && !truthy(p['noRound'])).take(8).toList();
    Widget field(String metaKey, String label, String value, String hint, {bool ltr = false}) {
      final c = _meta[metaKey] ??= TextEditingController(text: value);
      final f = _metaFocus[metaKey] ??= FocusNode();
      // a change from another phone shows unless this box is being typed in
      // (the cursor at the start: a long line shows its beginning, as on the web)
      if (!f.hasFocus && !_typed.containsKey(metaKey) && (c.text != value || !c.selection.isValid)) c.value = TextEditingValue(text: value, selection: const TextSelection.collapsed(offset: 0));
      // the web's line is under the box alone, and a box left with less than 120px goes under its label
      final input = SizedBox(
        height: 44,
        child: CustomPaint(
          foregroundPainter: const _Dotted(),
          child: Center(
            child: TextField(
              key: Key('meta-$metaKey'),
              controller: c,
              focusNode: f,
              readOnly: off,
              onTap: off ? locked : null,
              onChanged: (v) => _type(metaKey, v),
              onSubmitted: (_) => _flush(),
              textDirection: ltr && c.text.isNotEmpty ? TextDirection.ltr : null,
              textAlign: ltr && c.text.isNotEmpty ? TextAlign.right : TextAlign.start,
              style: css(15.2, FontWeight.w600, Colors.black, 22.8),
              decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: hint, hintMaxLines: 1, hintStyle: css(15.2, FontWeight.w600, wMute, 22.8)),
            ),
          ),
        ),
      );
      final text = Text(label, maxLines: 1, style: css(13.6, FontWeight.w800, _ink, 20.4));
      return LayoutBuilder(builder: (context, box) {
        final size = TextPainter(text: TextSpan(text: label, style: text.style), textDirection: TextDirection.rtl, maxLines: 1)..layout();
        final below = box.maxWidth - size.width - 8 < 120;
        size.dispose();
        if (below) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SizedBox(height: 28, child: Align(alignment: AlignmentDirectional.topStart, child: text)), input]);
        }
        return Row(children: [text, const SizedBox(width: 8), Expanded(child: input)]);
      });
    }

    Widget toggle(Key key, String name, String about, bool on, ValueChanged<bool> set) => Padding(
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
            WebSwitch(key: key, on: on, onTap: off ? locked : () => set(!on)),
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
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 13),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, maxLines: 1, style: css(16, FontWeight.w800, wText, 24)),
                    const SizedBox(height: 3),
                    Text(summary, maxLines: 2, style: css(14, FontWeight.w600, wMute, 21)),
                  ]),
                ),
                Container(
                  margin: const EdgeInsets.only(top: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(color: everywhere ? const Color(0xFFE0F2FE) : const Color(0xFFEEF2F7), borderRadius: BorderRadius.circular(99)),
                  child: Text(everywhere ? 'كل الأجهزة' : 'هذا الجهاز', maxLines: 1, style: css(12, FontWeight.w700, everywhere ? const Color(0xFF0369A1) : wSec, 20)),
                ),
                const SizedBox(width: 14),
                const SizedBox(height: 48, child: Center(child: WebIc('lu_chevron_right', size: 20, color: wSec))),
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
            field('addr', 'العنوان', m.addr, 'مثال: البصرة - ...'),
            field('phone', 'الهاتف', m.phone, '', ltr: true),
            field('lic', 'رقم تسجيل الصيدلاني أو رقم الإجازة', m.lic, 'يظهر أسفل الهاتف في الفاتورة', ltr: true),
            field('ret', 'سياسة الإرجاع', m.ret, 'مثال: الأدوية المباعة لا تُرد ولا تُستبدل بعد الاستلام'),
            field('foot', 'سطر أسفل الفاتورة', m.foot, 'مثال: شكراً لثقتكم'),
            const SizedBox(height: 4),
          ]),
          section('sig', 'التوقيع والختم', false, 'التوقيع: ${s.signature == null ? 'لا' : 'موجود'} · الختم: ${s.stamp == null ? 'لا' : 'موجود'}', [
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (key, label, tapped) in [('sign-sig', 'صورة التوقيع', () => _picture(isStamp: false)), ('sign-stamp', 'صورة الختم', () => _picture(isStamp: true)), ('sign-clear', 'إزالة الصورتين', _clearPictures)])
                Box(
                  key: Key(key),
                  height: 48,
                  color: Colors.white,
                  border: wSoftLine,
                  radius: 12,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: null,
                  onTap: tapped,
                  child: Center(
                    widthFactor: 1,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (key == 'sign-sig') ...[const WebIc('lu_pencil', size: 18, color: wNavy), const SizedBox(width: 8)],
                      if (key == 'sign-stamp') ...[Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFF2563EB), shape: BoxShape.circle)), const SizedBox(width: 8)],
                      Text(label, style: css(13.6, FontWeight.w800, wNavy, 20)),
                    ]),
                  ),
                ),
            ]),
            Text('التوقيع والختم يظهران في فاتورة A4 فقط. إن تركت الصورتين فارغتين يبقى مكانهما فارغاً لتوقّع وتختم بيدك بعد الطباعة.', style: hint),
          ]),
          section('cont', 'محتوى الفاتورة', true, 'تاريخ النفاذ: ${m.showExpiry ? 'يظهر' : 'مخفي'}', [
            toggle(const Key('sw-exp'), 'إظهار تاريخ النفاذ', 'يظهر تحت اسم المادة في الفاتورة الحرارية وفاتورة A4. الافتراضي: يظهر.', m.showExpiry, (v) => _save('invMeta', {'exp': v ? '1' : '0'})),
          ]),
          section('sale', 'شاشة البيع', false, 'جرد أول بيع: ${posCount ? 'يعمل' : 'متوقف'} · مستثنى: ${kept.length}', [
            toggle(const Key('sw-count'), 'طلب جرد المادة عند أول بيع', 'للمواد غير المجرودة في وضع التأسيس: يظهر تنبيه على المادة داخل شاشة البيع، وبالضغط عليه تُدخل عدد العلب وعدد الأجزاء والسعر فتصبح المادة مجرودة. متوقف افتراضياً، ويتطلب صلاحية تعديل المواد.', posCount, (v) => _save('scan', {'posCount': v})),
            Text('المواد المستثناة من تسوية السعر', style: css(14, FontWeight.w800, wSec, 21)),
            Text('المواد المستثناة لا يتغير سعرها عند ضغط «تسوية السعر» في شاشة البيع، كالسرنجة (تبقى بسعرها).', style: hint),
            const SizedBox(height: 8),
            SizedBox(
              height: 44,
              child: TextField(
                key: const Key('rn-q'),
                controller: _rn,
                readOnly: off,
                onTap: off ? locked : null,
                onChanged: (_) => setState(() {}),
                style: css(14, FontWeight.w600, _ink),
                decoration: InputDecoration(isDense: true, hintText: 'ابحث باسم المادة لاستثنائها من التسوية', hintMaxLines: 1, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ),
            if (q.isNotEmpty && found.isEmpty) _none('لا نتائج.'),
            for (final p in found)
              GestureDetector(
                key: Key('rn-add-${p['id']}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _exclude(p, true),
                child: SizedBox(height: 40, child: Align(alignment: Alignment.centerRight, child: Text(s.forms.dispName(p), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: css(13.6, FontWeight.w700, wNavy, 20)))),
              ),
            if (kept.isEmpty) _none('لا توجد مواد مستثناة.'),
            for (final p in kept)
              SizedBox(
                height: 40,
                child: Row(children: [
                  Expanded(child: Text(s.forms.dispName(p), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(13.6, FontWeight.w700, _ink, 20))),
                  Box(key: Key('rn-x-${p['id']}'), width: 40, height: 36, label: 'إزالة الاستثناء', onTap: off ? locked : () => _exclude(p, false), child: const WebIc('lu_x', size: 16, color: wRed)),
                ]),
              ),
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

/// The bar at the bottom of the page (Saad's sample).
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.on, required this.onTap});
  final BillTab on;
  final ValueChanged<BillTab> onTap;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: Colors.white, border: const Border(top: BorderSide(color: wLine)), boxShadow: [cssShadow(const Color(0x0F0F1C38), 0, -2, 8)]),
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: SizedBox(
          height: 62,
          child: Row(children: [
            for (final (tab, icon, label) in _tabs)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: tab == on,
                  child: GestureDetector(
                    key: Key('bill-tab-${tab.name}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTap(tab),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      WebIc(icon, size: 24, color: tab == on ? wNavy : const Color(0xFF7C8AA0)),
                      const SizedBox(height: 4),
                      Text(label, maxLines: 1, style: css(12.8, tab == on ? FontWeight.w800 : FontWeight.w600, tab == on ? wNavy : const Color(0xFF7C8AA0), 16)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      );
}

/// The state in a card's corner: «متزامنة», or «لم تُزامن» with its arrows,
/// pressed to send the invoice again.
class _SyncBadge extends StatelessWidget {
  const _SyncBadge({super.key, required this.synced, this.onTap});
  final bool synced;
  final VoidCallback? onTap;

  /// What the first line of the card leaves free for it.
  static const room = 104.0;

  @override
  Widget build(BuildContext context) {
    final ink = synced ? _okInk : _waitInk;
    return Semantics(
      button: onTap != null,
      label: synced ? _syncedText : 'إعادة مزامنة الفاتورة',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: synced ? _okSoft : _waitSoft, borderRadius: const BorderRadiusDirectional.only(bottomStart: Radius.circular(14)).resolve(Directionality.of(context))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            WebIc(synced ? 'lu_check' : 'lu_refresh_cw', size: 15, color: ink),
            const SizedBox(width: 6),
            Text(synced ? _syncedText : _unsyncedText, maxLines: 1, style: css(13.6, FontWeight.w800, ink, 20)),
          ]),
        ),
      ),
    );
  }
}

/// The frame of the page's pop-ups: the app's navy title bar over a scrolling
/// body. The phone's back button, or a touch outside, closes it.
Future<void> _framed(BuildContext context, {required String icon, required Widget Function(BuildContext) title, required Widget Function(BuildContext) body}) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x80000000),
      transitionDuration: const Duration(milliseconds: 180),
      transitionBuilder: (c, a, _, child) => ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: child)),
      pageBuilder: (c, _, _) {
        final size = MediaQuery.sizeOf(c);
        final pad = MediaQuery.paddingOf(c);
        return Center(
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              key: const Key('bill-popup'),
              width: size.width - 24 > 520 ? 520 : size.width - 24,
              constraints: BoxConstraints(maxHeight: size.height - pad.top - pad.bottom - 48),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: wBarBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0x99D4AF37), width: 1.5),
                boxShadow: [cssShadow(const Color(0x610A1428), 0, 22, 60)],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  height: 50,
                  color: wNavy,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(children: [
                    WebIc(icon, size: 20, color: wTitle),
                    const SizedBox(width: 8),
                    Expanded(child: title(c)),
                  ]),
                ),
                Container(height: 2, color: const Color(0xCCD4AF37)),
                Flexible(child: body(c)),
              ]),
            ),
          ),
        );
      },
    );

TextStyle get _popTitle => css(16, FontWeight.w800, Colors.white, 22);

/// The eye: the receipt as paper in a white card (Saad's sample of
/// 2026-12-29), the long one scrolling inside it.
Future<void> showInvoicePopup(BuildContext context, String id) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x80000000),
      transitionDuration: const Duration(milliseconds: 180),
      transitionBuilder: (c, a, _, child) => ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: child)),
      pageBuilder: (c, _, _) {
        final size = MediaQuery.sizeOf(c);
        final pad = MediaQuery.paddingOf(c);
        return Center(
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              key: const Key('bill-popup'),
              width: size.width - 32 > 520 ? 520 : size.width - 32,
              constraints: BoxConstraints(maxHeight: size.height - pad.top - pad.bottom - 48),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), boxShadow: [cssShadow(const Color(0x520A1428), 0, 22, 60)]),
              child: Builder(builder: (c) {
                final inv = AppScope.of(c).invoiceView.where((i) => i['id'] == id).firstOrNull;
                if (inv == null) return Padding(padding: const EdgeInsets.all(24), child: Text('لم تعد الفاتورة موجودة', textAlign: TextAlign.center, style: css(14, FontWeight.w700, wMute, 21)));
                return InvoicePreview(inv, framed: true, key: ValueKey('preview-$id'));
              }),
            ),
          ),
        );
      },
    );

/// «لم تُزامن» of one invoice that cannot simply be sent again: its card,
/// with the reason, «إعادة المحاولة» and «تم الحل يدوياً».
Future<void> showSyncPopup(BuildContext context, String id, String no) => _framed(
      context,
      icon: 'lu_refresh_cw',
      title: (c) => Text('مزامنة الفاتورة $no', maxLines: 1, overflow: TextOverflow.ellipsis, style: _popTitle),
      body: (c) {
        final s = AppScope.of(c);
        // an edit's answer too, refused or not
        final ops = [for (final o in s.outbox.ops) if (o.touches(id) || (o.isEdit && o.inv == id)) o];
        return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(10, 12, 10, 4), children: [
          for (final o in ops) ProblemCard(o, web: true, key: ValueKey(o.seq)),
          if (ops.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Flexible(child: Text('الفاتورة متزامنة مع السحابة', maxLines: 1, style: css(16, FontWeight.w700, wMute, 24))),
                const SizedBox(width: 6),
                const WebIc('lu_circle_check', size: 18, color: wMute),
              ]),
            ),
        ]);
      },
    );

class _Dotted extends CustomPainter {
  const _Dotted();
  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = const Color(0xFF94A3B8);
    for (var x = 0.0; x < size.width; x += 3) {
      canvas.drawRect(Rect.fromLTWH(x, size.height - 1, 1, 1), dot);
    }
  }

  @override
  bool shouldRepaint(_Dotted old) => false;
}
