// «ركن الأطباء» (docpages-ui.js): a page for each doctor with its own link and
// QR code, showing whether the items chosen for it are in stock.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/display.dart';
import '../../core/docpages.dart';
import '../../core/js.dart';
import '../../core/qr.dart';
import '../../core/stock.dart';
import '../../core/stock_filter.dart';
import '../../data/doc_store.dart';
import '../../data/image_store.dart';
import '../app_state.dart';
import '../web/bottom_bar.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/drop_list.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../web/tools.dart';
import '../theme.dart';
import '../widgets/common.dart' show AppField, Ic, appConfirm;
import 'stock_sheets.dart';
import 'purchase_entry.dart' show pickRow;
import 'scanner.dart';

const _open = MethodChannel('diwan/print');
const _bg = Color(0xFFF2F4F8), _bad = Color(0xFFB91C1C), _good = Color(0xFF15803D), _wait = Color(0xFFB45309);

void openDoctors(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const DoctorsScreen()));

String docLink(String tok) => '${webBase}doctor.html#d=$tok';

Future<void> _visit(BuildContext context, String url) async {
  try {
    await _open.invokeMethod('open', {'url': url});
  } catch (_) {
    if (context.mounted) webToast(context, 'تعذر فتح الرابط');
  }
}

Future<void> _copy(BuildContext context, String tok) async {
  await Clipboard.setData(ClipboardData(text: docLink(tok)));
  if (context.mounted) webToast(context, 'تم نسخ الرابط', kind: SheetKind.info, ms: 1600);
}

void _share(BuildContext context, DocPage p, String template) => _visit(context, 'https://wa.me/?text=${Uri.encodeComponent(docShareText(template, p.name, docLink(p.tok)))}');

Widget _button(String key, String label, String? icon, VoidCallback? onTap, {Color bg = Colors.white, Color fg = wNavy}) => Opacity(
      opacity: onTap == null ? .5 : 1,
      child: InkWell(
        key: Key(key),
        onTap: onTap,
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12), border: bg == Colors.white ? Border.all(color: wLine) : null),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[WebIc(icon, size: 18, color: fg), const SizedBox(width: 6)],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13.6, FontWeight.w800, fg, 20))),
          ]),
        ),
      ),
    );

Widget _iconButton(String key, String label, String icon, VoidCallback onTap, {Color color = wNavy}) => Semantics(
      label: label,
      button: true,
      child: InkWell(key: Key(key), onTap: onTap, child: SizedBox(width: 40, height: 44, child: Center(child: WebIc(icon, size: 19, color: color)))),
    );

Widget _card(List<Widget> children, {Color color = Colors.white}) => Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14), border: Border.all(color: wLine)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );

Widget _empty(String text) => Padding(padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16), child: Text(text, textAlign: TextAlign.center, style: css(14, FontWeight.w700, wMute, 22)));

Widget _field(TextEditingController c, String key, {String hint = '', int lines = 1, ValueChanged<String>? onChanged, ValueChanged<String>? onSubmitted}) => TextField(
      key: Key(key),
      controller: c,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 2,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: css(15, FontWeight.w500, wText, 22),
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: wLine)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: wNavy)),
      ),
    );

class _QrPainter extends CustomPainter {
  const _QrPainter(this.m);
  final List<List<bool>> m;
  @override
  void paint(Canvas canvas, Size size) {
    final n = m.length + 8, unit = size.width / n, dark = Paint()..color = Colors.black;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    for (var y = 0; y < m.length; y++) {
      for (var x = 0; x < m.length; x++) {
        if (m[y][x]) canvas.drawRect(Rect.fromLTWH((x + 4) * unit, (y + 4) * unit, unit + .3, unit + .3), dark);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.m != m;
}

Future<void> _showQr(BuildContext context, DocPage p) {
  final q = qrModules(docLink(p.tok));
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'إغلاق',
    barrierColor: const Color(0x66000000),
    pageBuilder: (c, _, _) => webDialogFrame(
      c,
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(p.name, textAlign: TextAlign.center, style: css(16.8, FontWeight.w800, wNavy, 25)),
          const SizedBox(height: 10),
          if (q != null) SizedBox(width: 240, height: 240, child: CustomPaint(key: const Key('dp-qr-code'), painter: _QrPainter(q))),
          const SizedBox(height: 8),
          Text('\u2066${docLink(p.tok)}\u2069', textAlign: TextAlign.center, style: css(11, FontWeight.w400, wMute, 16)),
          const SizedBox(height: 12),
          webDialogButton('إغلاق', const Color(0xFF6E7881), Colors.white, () => Navigator.pop(c), key: const Key('dp-qr-close')),
        ]),
      ),
    ),
  );
}

// ------------------------------------------------------------------ the list

class DoctorsScreen extends StatefulWidget {
  const DoctorsScreen({super.key});
  @override
  State<DoctorsScreen> createState() => _DoctorsState();
}

class _DoctorsState extends State<DoctorsScreen> {
  var _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh(silent: true));
  }

  Future<void> _refresh({bool silent = false}) async {
    final s = AppScope.read(context);
    setState(() => _busy = true);
    final ok = await s.docs.refresh();
    if (ok) unawaited(s.docs.sync());
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      webToast(context, 'لا يوجد اتصال: يُعرض ما هو محفوظ على الجهاز');
    } else if (!silent) {
      webToast(context, 'تم تحديث القائمة', kind: SheetKind.info, ms: 1600);
    }
  }

  Future<void> _add() async {
    final name = await webInput(context, title: 'إضافة طبيب', label: 'اسم الطبيب', confirm: 'إضافة', keyPrefix: 'dp-add', number: false);
    if (name == null || !mounted) return;
    if (name.trim().isEmpty) return webAlert(context, 'اكتب اسم الطبيب أولاً');
    final s = AppScope.read(context);
    final tok = await s.docs.create(name.length > 60 ? name.substring(0, 60) : name);
    unawaited(s.docs.publish(tok).then((r) {
      if (r != DocSend.sent && mounted) webToast(context, 'ستعمل الصفحة عند عودة الاتصال', ms: 3500);
    }));
    if (mounted) await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DoctorPageScreen(tok)));
  }

  Widget _row(AppState s, DocPage p) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
        decoration: BoxDecoration(color: p.off ? const Color(0xFFF1F2F4) : Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: wLine)),
        child: Row(children: [
          Expanded(
            child: InkWell(
              key: Key('dp-edit-${p.tok}'),
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DoctorPageScreen(p.tok))),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name.isEmpty ? 'بلا اسم' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(15.2, FontWeight.w800, wNavy, 22)),
                  Text('${fmtNum(p.ids.length)} مادة${p.off ? ' · موقوفة مؤقتاً' : ''}${p.dirty ? ' · بانتظار النشر' : ''}', style: css(12, FontWeight.w600, p.dirty ? _wait : wMute, 18)),
                ]),
              ),
            ),
          ),
          _iconButton('dp-copy-${p.tok}', 'نسخ الرابط', 'dp_copy', () => _copy(context, p.tok)),
          _iconButton('dp-view-${p.tok}', 'معاينة صفحة الطبيب', 'lu_eye', () => _visit(context, docLink(p.tok))),
          _iconButton('dp-share-${p.tok}', 'مشاركة الرابط', 'dp_share', () => _share(context, p, s.docs.template)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final list = s.docs.pages.values.toList();
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        WebHeader(title: 'صفحات الأطباء', icon: const WebIc('lu_stethoscope', size: 20, color: wTitle), actions: headerTools(context)),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(14), children: [
            Row(children: [
              Expanded(child: _button('dp-add', 'إضافة طبيب', 'dp_plus', s.isOwner ? _add : null, bg: wNavy, fg: Colors.white)),
              const SizedBox(width: 8),
              _button('dp-refresh', _busy ? 'جارٍ التحديث…' : 'تحديث', 'lu_refresh_cw', _busy ? null : _refresh),
            ]),
            const SizedBox(height: 10),
            for (final p in list) _row(s, p),
            if (list.isEmpty) _empty('لا توجد صفحات أطباء بعد. اضغط «إضافة طبيب» لإنشاء صفحة خاصة بكل طبيب.'),
          ]),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ one page

enum _Tab { items, out, settings, misses }

class DoctorPageScreen extends StatefulWidget {
  const DoctorPageScreen(this.tok, {super.key});
  final String tok;
  @override
  State<DoctorPageScreen> createState() => _PageState();
}

class _PageState extends State<DoctorPageScreen> {
  _Tab _tab = _Tab.items;
  final _q = TextEditingController(), _name = TextEditingController(), _tpl = TextEditingController();
  String _view = 'all';
  final _filters = StockFilters();
  final _keep = <String>{};
  List<Json>? _misses;
  var _missFailed = false;
  Timer? _send;
  late final DocStore _docs;
  var _filled = false;

  @override
  void initState() {
    super.initState();
    _docs = AppScope.read(context).docs;
  }

  @override
  void dispose() {
    // what was ticked goes up when the page is left
    if (_send?.isActive ?? false) {
      _send!.cancel();
      unawaited(_docs.publish(widget.tok));
    }
    _q.dispose();
    _name.dispose();
    _tpl.dispose();
    super.dispose();
  }

  DocPage? get _page => _docs.pages[widget.tok];

  /// Ticks are kept at once and published after eight quiet seconds.
  Future<void> _setIds(Iterable<String> ids, {bool now = false}) async {
    await _docs.change(widget.tok, (p) => p.ids = {...ids}.toList(), send: now);
    _send?.cancel();
    if (!now) _send = Timer(const Duration(seconds: 8), () => unawaited(_docs.publish(widget.tok)));
  }

  Future<void> _setting(void Function(DocPage p) edit) async {
    await _docs.change(widget.tok, edit, send: false);
    final r = await _docs.publish(widget.tok);
    if (!mounted) return;
    webToast(context, r == DocSend.refused ? 'تعذر نشر الصفحة' : r == DocSend.waiting ? 'حُفظ، ويُنشر عند عودة الاتصال' : 'تم الحفظ', kind: r == DocSend.refused ? SheetKind.warning : SheetKind.info, ms: 2000);
  }

  // ---------- المواد ----------

  List<Json> _filtered(AppState s, Set<String> on) {
    final q = _q.text.trim().toLowerCase();
    return s.products.where((p) {
      final id = jsStr(p['id']), ticked = on.contains(id);
      if (p['counted'] != true && !ticked) return false; // المجرودة فقط
      if (q.isNotEmpty && !str(p['name']).toLowerCase().contains(q) && !str(p['activeIngredient']).toLowerCase().contains(q)) return false;
      if (!_filters.matches(p, form: s.forms.badge(p).txt, owner: s.isOwner)) return false;
      if (_view == 'sel') return ticked || _keep.contains(id);
      if (_view == 'unsel') return !ticked || _keep.contains(id);
      return true;
    }).toList();
  }

  /// The stock list's square beside its search (stock.dart _square).
  Widget _square(String key, String label, String icon, VoidCallback onTap, {bool on = false, int badge = 0}) => SizedBox(
        key: Key(key),
        width: 44,
        height: 48,
        child: Stack(clipBehavior: Clip.none, children: [
          Box(width: 44, height: 48, radius: 12, color: on ? wGold : Colors.white, border: on ? wGold : wSoftLine, label: label, onTap: onTap, child: WebIc(icon, size: 20)),
          if (badge > 0)
            Positioned(
              top: -5,
              right: -5,
              child: Container(
                height: 20,
                constraints: const BoxConstraints(minWidth: 20),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: wNavy, borderRadius: BorderRadius.circular(10)),
                child: Text('$badge', style: css(12, FontWeight.w900, Colors.white, 14)),
              ),
            ),
        ]),
      );

  /// The stock's own filter sheet, over this page's own choices.
  Future<void> _filterSheet(AppState s) async {
    final base = s.products.where((p) => p['counted'] == true).toList();
    final dm = <String, int>{}, cm = <String, int>{};
    for (final p in base) {
      for (final k in deptsOf(p)) {
        dm[k] = (dm[k] ?? 0) + 1;
      }
      for (final k in catsOf(p)) {
        cm[k] = (cm[k] ?? 0) + 1;
      }
    }
    await showFilterSheet(
      context,
      FilterSheetData(
        filters: _filters,
        owner: s.isOwner,
        forms: countsBy(base, (p) => s.forms.badge(p).txt, byCount: true),
        brands: countsBy(base, brandOf),
        tree: taxTree(s.engine.settings, s.products),
        count: (kind, k) => (kind == 'd' ? dm : cm)[k] ?? 0,
        shown: () => _filtered(s, _page?.ids.toSet() ?? {}).length,
        changed: () => setState(() {}),
      ),
    );
    if (mounted) setState(() {});
  }

  /// The second square: what to show, and tick or untick all.
  Widget _viewButton(AppState s, DocPage p, List<(String, String)> views) => Builder(
        builder: (c) => _square('dp-view', 'العرض والإجراءات', 'hd_more', () async {
          dropFrom(c);
          final got = await dropList<String>(context, views, _view, 'dp-view');
          if (got != null) await _bulk(s, p, got.$1);
        }, on: _view != 'all'),
      );

  /// A scanned item is shown alone, whatever was filtered, to be ticked by hand.
  Future<void> _scan(AppState s, DocPage p) async {
    final id = await scanProduct(context);
    final x = id == null ? null : s.product(id);
    if (x == null || !mounted) return;
    if (x['counted'] != true && !p.ids.contains(id)) return webToast(context, 'المادة غير مجرودة بعد');
    setState(() {
      _filters.clear();
      _view = 'all';
      _keep.clear();
      _q.text = str(x['name']);
    });
  }

  Widget _searchRow(AppState s, DocPage p, List<(String, String)> views) => SizedBox(
        height: 48,
        child: Row(children: [
          Expanded(
            child: AppField(
              key: const Key('dp-q'),
              controller: _q,
              hint: 'ابحث عن مادة…',
              onChanged: (_) => setState(() {}),
              prefix: const Padding(padding: EdgeInsets.all(14), child: Ic('lu_search', color: textSub)),
              // the stock's barcode button, then the room of the ✕ that clears
              suffix: Row(mainAxisSize: MainAxisSize.min, children: [
                Semantics(
                  button: true,
                  label: 'مسح باركود',
                  child: GestureDetector(
                    key: const Key('dp-scan'),
                    onTap: () => _scan(s, p),
                    child: Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: goldSoft, borderRadius: BorderRadius.circular(8)),
                      child: const Ic('barcode_btn', size: 19.2),
                    ),
                  ),
                ),
                SizedBox(
                  width: 26,
                  child: _q.text.isEmpty
                      ? null
                      : Box(key: const Key('dp-q-clear'), width: 26, height: 26, radius: 13, color: const Color(0xFFC3CAD8), label: 'مسح البحث', onTap: () => setState(_q.clear), child: const WebIc('lu_x', size: 14, color: Colors.white)),
                ),
                const SizedBox(width: 10),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          _square('dp-filter', 'تصفية', 'st_filter', () => _filterSheet(s), on: _filters.count > 0, badge: _filters.count),
          const SizedBox(width: 8),
          _viewButton(s, p, views),
        ]),
      );

  Future<void> _bulk(AppState s, DocPage p, String v) async {
    if (v == '!all') {
      await _setIds([...p.ids, for (final x in _filtered(s, p.ids.toSet())) jsStr(x['id'])], now: true);
    } else if (v == '!none') {
      if (p.ids.isEmpty) return webToast(context, 'لا توجد مواد مرفوعة');
      if (!await appConfirm(context, title: 'إلغاء كل المواد المرفوعة؟', text: 'ستُزال كل المواد (${fmtNum(p.ids.length)}) من صفحة هذا الطبيب.', confirm: 'إلغاء المواد')) return;
      _keep.clear();
      await _setIds(const [], now: true);
    } else {
      setState(() {
        _view = v;
        _keep.clear();
      });
    }
  }

  List<Widget> _itemsTab(AppState s, DocPage p) {
    final on = p.ids.toSet(), all = _filtered(s, on);
    final pool = s.products.where((x) => x['counted'] == true || on.contains(jsStr(x['id']))).length;
    const views = [('all', 'كل المواد'), ('sel', 'المرفوعة فقط'), ('unsel', 'غير المرفوعة فقط'), ('!all', 'رفع كل نتائج البحث والفلتر'), ('!none', 'إلغاء كل المواد المرفوعة')];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _searchRow(s, p, views),
          const SizedBox(height: 8),
          Text([
            'مرفوعة لهذا الطبيب ${fmtNum(on.length)} من ${fmtNum(pool)} مادة مجرودة',
            if (all.length != pool) 'نتائج الفلتر ${fmtNum(all.length)}',
            if (_view != 'all') views.firstWhere((x) => x.$1 == _view).$2,
          ].join(' · '), key: const Key('dp-count'), style: css(12.5, FontWeight.w700, wMute, 19)),
        ]),
      ),
      Expanded(
        child: all.isEmpty
            ? _empty('لا توجد مواد مطابقة.')
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                itemCount: all.length,
                itemBuilder: (c, i) {
                  final x = all[i], id = jsStr(x['id']), ticked = on.contains(id), brand = str(x['brand']).trim();
                  final sub = [if (brand.toUpperCase() != 'GENERIC') brand, str(x['activeIngredient'])].where((v) => v.isNotEmpty).join(' · ');
                  return InkWell(
                    key: Key('dp-item-$id'),
                    onTap: () {
                      _keep.add(id);
                      _setIds(ticked ? p.ids.where((v) => v != id) : [...p.ids, id]);
                    },
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(color: ticked ? const Color(0xFFEFF6FF) : Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: ticked ? const Color(0xFF93C5FD) : wLine)),
                      child: Row(children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(color: ticked ? wNavy : Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: ticked ? wNavy : const Color(0xFFCBD5E1), width: 1.5)),
                          child: ticked ? const Center(child: WebIc('lu_check', size: 16, color: Colors.white)) : null,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(str(x['name']), maxLines: 2, overflow: TextOverflow.ellipsis, style: css(14, FontWeight.w800, wNavy, 21)),
                            if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w500, wMute, 18)),
                          ]),
                        ),
                      ]),
                    ),
                  );
                },
              ),
      ),
    ];
  }

  // ---------- غير المتوفرة ----------

  List<Json> _outRows(AppState s, DocPage p) {
    final on = p.ids.toSet();
    return s.products.where((x) => on.contains(jsStr(x['id'])) && !(s.engine.setupMode && x['counted'] != true) && !isInStock(x)).toList()..sort((a, b) => str(a['name']).compareTo(str(b['name'])));
  }

  /// The substitutes in force: the manager's, else the item's linked group.
  List<String> _subs(AppState s, String pid) {
    final so = _docs.av[pid]?['so'];
    if (so is List) return [for (final x in so) '$x'];
    final group = s.product(pid)?['subGid'];
    return truthy(group) ? [for (final x in s.products) if (x['subGid'] == group && jsStr(x['id']) != pid && !truthy(x['arch'])) jsStr(x['id'])] : const [];
  }

  ({String name, String why}) _sub(AppState s, DocPage p, String id) {
    final x = s.product(id);
    if (x == null) return (name: 'مادة محذوفة', why: 'محذوفة');
    if (!isInStock(x)) return (name: str(x['name']), why: 'غير متوفرة');
    return (name: str(x['name']), why: p.ids.contains(id) ? '' : 'غير مرفوعة للطبيب');
  }

  Future<void> _subSheet(String pid) async {
    final s = AppScope.read(context);
    final x = s.product(pid);
    if (x == null) return;
    final next = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x66000000),
      pageBuilder: (c, _, _) {
        final p = _page!, subs = _subs(s, pid), auto = _docs.av[pid]?['so'] is! List;
        return webDialogFrame(
          c,
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('بدائل المادة', textAlign: TextAlign.center, style: css(16.8, FontWeight.w800, wNavy, 25)),
              Text(str(x['name']), textAlign: TextAlign.center, style: css(13, FontWeight.w700, wMute, 20)),
              const SizedBox(height: 10),
              for (final id in subs)
                Row(children: [
                  Expanded(child: Text(_sub(s, p, id).name, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13.6, FontWeight.w700, wNavy, 20))),
                  if (_sub(s, p, id).why.isNotEmpty) Text(_sub(s, p, id).why, style: css(11.5, FontWeight.w800, _wait, 18)),
                  _iconButton('dp-sub-del-$id', 'إزالة البديل', 'lu_trash', () => Navigator.pop(c, 'del:$id'), color: _bad),
                ]),
              if (subs.isEmpty) _empty('لا توجد بدائل.'),
              Text('${auto ? 'البدائل مأخوذة تلقائياً من بطاقة المادة.' : 'البدائل محددة يدوياً لهذه المادة.'} تظهر للطبيب المتوفرة منها والمرفوعة في صفحته فقط.', style: css(11.5, FontWeight.w400, wMute, 18)),
              const SizedBox(height: 12),
              webDialogButton('إضافة بديل', wNavy, Colors.white, () => Navigator.pop(c, 'add'), key: const Key('dp-sub-add')),
              if (!auto) ...[const SizedBox(height: 8), webDialogButton('استعادة التلقائي', const Color(0xFFE2E8F0), wNavy, () => Navigator.pop(c, 'auto'), key: const Key('dp-sub-auto'))],
              const SizedBox(height: 8),
              webDialogButton('إغلاق', const Color(0xFF6E7881), Colors.white, () => Navigator.pop(c), key: const Key('dp-sub-close')),
            ]),
          ),
        );
      },
    );
    if (next == null || !mounted) return;
    final now = _subs(s, pid);
    if (next == 'auto') {
      if (await appConfirm(context, title: 'استعادة البدائل التلقائية؟', text: str(x['name']), confirm: 'استعادة')) await _docs.setReason(pid, keepM: true, keepSo: false);
    } else if (next == 'add') {
      if (now.length >= 3) {
        webToast(context, 'الحد الأقصى ثلاثة بدائل');
      } else {
        final got = await _pickItem(s, 'اختيار البديل');
        if (got != null) await _docs.setReason(pid, keepM: true, keepSo: false, so: [...now, got]);
      }
    } else {
      final id = next.substring(4);
      if (await appConfirm(context, title: 'إزالة البديل؟', text: _sub(s, _page!, id).name, confirm: 'إزالة')) await _docs.setReason(pid, keepM: true, keepSo: false, so: [for (final v in now) if (v != id) v]);
    }
    if (mounted) await _subSheet(pid);
  }

  Future<String?> _pickItem(AppState s, String title) {
    var q = '';
    return showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x66000000),
      pageBuilder: (c, _, _) => StatefulBuilder(builder: (c, set) {
        final found = q.trim().isEmpty ? const <Json>[] : s.search(q).where((x) => !truthy(x['arch'])).take(8).toList();
        return webDialogFrame(
          c,
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, textAlign: TextAlign.center, style: css(16.8, FontWeight.w800, wNavy, 25)),
              const SizedBox(height: 10),
              TextField(key: const Key('dp-pick-q'), autofocus: true, onChanged: (v) => set(() => q = v), decoration: const InputDecoration(hintText: 'ابحث باسم المادة…', border: OutlineInputBorder(), isDense: true)),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [for (final x in found) pickRow(s, x, 'dp-pick-${jsStr(x['id'])}', '', () => Navigator.pop(c, jsStr(x['id'])))]),
              ),
              const SizedBox(height: 10),
              webDialogButton('إغلاق', const Color(0xFF6E7881), Colors.white, () => Navigator.pop(c)),
            ]),
          ),
        );
      }),
    );
  }

  List<Widget> _outTab(AppState s, DocPage p) {
    final rows = _outRows(s, p);
    final waiting = rows.where((x) => (_docs.av[jsStr(x['id'])]?['m'] ?? -1) == -1).length;
    return [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(14), children: [
          if (p.ids.isEmpty)
            _empty('لا توجد مواد مرفوعة لهذا الطبيب بعد.')
          else if (rows.isEmpty)
            _empty('جميع مواد الصفحة متوفرة.')
          else ...[
            Text('غير متوفرة ${fmtNum(rows.length)} · بانتظار التصنيف ${fmtNum(waiting)}', style: css(13.5, FontWeight.w800, wNavy, 20)),
            Padding(padding: const EdgeInsets.only(top: 2, bottom: 10), child: Text('التصنيف ينطبق على كل صفحات الأطباء، ويزول تلقائياً عند عودة المخزون.', style: css(11.5, FontWeight.w400, wMute, 18))),
            for (final x in rows) _outRow(s, x),
          ],
        ]),
      ),
    ];
  }

  Widget _outRow(AppState s, Json x) {
    final id = jsStr(x['id']), m = _docs.av[id]?['m'] ?? -1, subs = _subs(s, id);
    final (tag, color) = m == 1 ? ('غير متوفرة في المذخر', _bad) : m == 0 ? ('غير متوفرة في الصيدلية', wNavy) : ('بانتظار التصنيف', _wait);
    Widget seg(String key, String label, int v) => Expanded(
          child: InkWell(
            key: Key(key),
            onTap: () => _docs.setReason(id, m: m == v ? null : v),
            child: Container(
              height: 40,
              alignment: Alignment.center,
              color: m == v ? wNavy : Colors.white,
              child: Text(label, style: css(13.5, FontWeight.w800, m == v ? Colors.white : wNavy, 20)),
            ),
          ),
        );
    return _card([
      Text(str(x['name']), style: css(14.2, FontWeight.w800, wNavy, 21)),
      Text(tag, style: css(12, FontWeight.w800, color, 18)),
      const SizedBox(height: 8),
      Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: wLine)),
        clipBehavior: Clip.antiAlias,
        child: Row(children: [seg('dp-m1-$id', 'المذخر', 1), Container(width: 1, height: 40, color: wLine), seg('dp-m0-$id', 'الصيدلية', 0)]),
      ),
      const SizedBox(height: 8),
      _button('dp-subs-$id', 'البديل: ${subs.isEmpty ? 'لا بديل' : subs.map((v) => s.product(v)?['name'] ?? 'مادة محذوفة').join(' · ')}${_docs.av[id]?['so'] is List ? '' : ' (تلقائي)'}', 'dp_swap', () => _subSheet(id)),
    ]);
  }

  // ---------- الإعدادات ----------

  Widget _switch(String key, String label, String sub, bool on, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(label, style: css(13.8, FontWeight.w800, wNavy, 21)),
              Text(sub, style: css(11.5, FontWeight.w400, wMute, 18)),
            ]),
          ),
          const SizedBox(width: 10),
          WebSwitch(key: Key(key), on: on, onTap: onTap),
        ]),
      );

  Future<void> _delete(DocPage p) async {
    if (!await appConfirm(context, title: 'حذف صفحة الطبيب؟', text: 'ستُحذف صفحة «${p.name}» وسجل بحثها الفاشل، ويتوقف رابطها عن العمل نهائياً.', confirm: 'حذف', cancel: 'رجوع') || !mounted) return;
    _send?.cancel();
    final ok = await _docs.delete(p.tok);
    if (!mounted) return;
    if (!ok) return webAlert(context, 'تعذر حذف الصفحة', text: 'تحقق من الاتصال وحاول مرة أخرى.');
    Navigator.pop(context);
  }

  List<Widget> _settingsTab(DocPage p) {
    if (!_filled) {
      _filled = true;
      _name.text = p.name;
      _tpl.text = _docs.template;
    }
    return [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(14), children: [
          _card([
            Text('اسم الطبيب', style: css(12.8, FontWeight.w800, wMute, 20)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: _field(_name, 'dp-name')),
              const SizedBox(width: 8),
              _button('dp-name-save', 'حفظ', null, () {
                final v = _name.text.trim();
                if (v.isEmpty) {
                  _name.text = p.name;
                  return webToast(context, 'اكتب اسم الطبيب أولاً');
                }
                if (v != p.name) _setting((x) => x.name = v.length > 60 ? v.substring(0, 60) : v);
              }),
            ]),
          ]),
          _card([
            _switch('dp-prices', 'إظهار الأسعار', 'تظهر أسعار المواد في صفحة هذا الطبيب.', p.prices, () => _setting((x) => x.prices = !x.prices)),
            _switch('dp-qty', 'إظهار الأعداد', 'يظهر عدد العلب المتوفرة بدل كلمة «متوفر».', p.qty, () => _setting((x) => x.qty = !x.qty)),
            _switch('dp-off', 'إيقاف الصفحة مؤقتاً', 'تظهر للطبيب عبارة «هذه الصفحة غير متاحة».', p.off, () async {
              if (!p.off && !await appConfirm(context, title: 'إيقاف الصفحة مؤقتاً؟', text: 'ستظهر للطبيب عبارة «هذه الصفحة غير متاحة» إلى أن تعيد تشغيلها.', confirm: 'إيقاف')) return;
              await _setting((x) => x.off = !x.off);
            }),
          ]),
          _card([
            Text('رابط الصفحة', style: css(12.8, FontWeight.w800, wMute, 20)),
            Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text('\u2066${docLink(p.tok)}\u2069', key: const Key('dp-link'), style: css(11.8, FontWeight.w500, wText, 18))),
            if (p.isNew) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('ستعمل الصفحة عند عودة الاتصال.', style: css(12, FontWeight.w800, _wait, 18))),
            Row(children: [
              Expanded(child: _button('dp-link-copy', 'نسخ', 'dp_copy', () => _copy(context, p.tok))),
              const SizedBox(width: 6),
              Expanded(child: _button('dp-link-share', 'مشاركة', 'dp_send', p.isNew ? null : () => _share(context, p, _docs.template))),
              const SizedBox(width: 6),
              Expanded(child: _button('dp-link-qr', 'رمز QR', 'dp_qr', p.isNew ? null : () => _showQr(context, p))),
            ]),
            const SizedBox(height: 12),
            Text('نص الرسالة', style: css(12.8, FontWeight.w800, wMute, 20)),
            const SizedBox(height: 6),
            _field(_tpl, 'dp-tpl', lines: 3, onChanged: (v) => _docs.setTemplate(v)),
            Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('المتغيران المتاحان في النص: {الطبيب} و{الرابط}', style: css(11.5, FontWeight.w400, wMute, 18))),
            _button('dp-tpl-reset', 'استعادة الافتراضي', null, () async {
              if (!await appConfirm(context, title: 'استعادة النص الافتراضي؟', text: 'سيُستبدل نص الرسالة الحالي بالنص الافتراضي.', confirm: 'استعادة')) return;
              await _docs.setTemplate('');
              _tpl.text = docShareTemplate;
            }),
          ]),
          _button('dp-delete', 'حذف الصفحة', 'lu_trash', () => _delete(p), bg: _bad, fg: Colors.white),
        ]),
      ),
    ];
  }

  // ---------- البحث الفاشل ----------

  Future<void> _loadMisses() async {
    setState(() {
      _misses = null;
      _missFailed = false;
    });
    final got = await _docs.misses(widget.tok);
    if (!mounted) return;
    setState(() {
      _misses = got;
      _missFailed = got == null;
    });
  }

  Future<void> _dropMisses(List<String> keys, String title, String text) async {
    if (!await appConfirm(context, title: title, text: text, confirm: 'حذف')) return;
    if (await _docs.deleteMisses(widget.tok, keys)) {
      if (mounted) setState(() => _misses = [for (final m in _misses ?? const <Json>[]) if (!keys.contains(m['key'])) m]);
    } else if (mounted) {
      webToast(context, 'تعذر الحذف: تحقق من الاتصال');
    }
  }

  String _day(String d) => RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(d) ? '${d.substring(8)}/${d.substring(5, 7)}/${d.substring(0, 4)}' : d;

  List<Widget> _missTab() {
    final list = _misses;
    return [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(14), children: [
          if (list == null) ...[
            _empty(_missFailed ? 'تعذر تحميل البحث الفاشل.' : 'جارٍ التحميل…'),
            if (_missFailed) _button('dp-miss-refresh', 'إعادة المحاولة', 'lu_refresh_cw', _loadMisses),
          ] else ...[
            Row(children: [
              Expanded(child: Text(list.isEmpty ? '' : 'كلمات بحث بلا نتيجة: ${fmtNum(list.length)}', style: css(13, FontWeight.w800, wNavy, 20))),
              _button('dp-miss-refresh', 'تحديث', 'lu_refresh_cw', _loadMisses),
              if (list.isNotEmpty) ...[
                const SizedBox(width: 6),
                _button('dp-miss-clear', 'مسح الكل', 'lu_trash', () => _dropMisses([for (final m in list) str(m['key'])], 'مسح كل كلمات البحث الفاشل؟', 'ستُحذف ${fmtNum(list.length)} كلمة نهائياً.'), fg: _bad),
              ],
            ]),
            const SizedBox(height: 10),
            if (list.isEmpty) _empty('لا توجد عمليات بحث فاشلة لهذا الطبيب.'),
            for (final m in list)
              _card([
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(str(m['name']), style: css(14, FontWeight.w800, wNavy, 21)),
                      Text('آخر مرة: \u2066${_day(str(m['day']))}\u2069', style: css(11.8, FontWeight.w500, wMute, 18)),
                    ]),
                  ),
                  Text('${fmtNum(m['count'])}×', style: css(14, FontWeight.w800, _good, 20)),
                  _iconButton('dp-miss-${m['key']}', 'حذف الكلمة', 'lu_trash', () => _dropMisses([str(m['key'])], 'حذف هذه الكلمة؟', 'ستُحذف الكلمة «${m['name']}» من سجل البحث الفاشل.'), color: _bad),
                ]),
              ]),
          ],
        ]),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = _page;
    if (p == null) return const Scaffold(backgroundColor: _bg, body: SizedBox.shrink());
    final out = _outRows(s, p).length;
    return Scaffold(
      backgroundColor: _bg,
      bottomNavigationBar: BottomTabBar<_Tab>(
        tabs: [
          const (_Tab.items, 'dp-t-items', 'lu_pill', 'المواد'),
          (_Tab.out, 'dp-t-out', 'lu_triangle_alert', out > 0 ? 'غير المتوفرة (${fmtNum(out)})' : 'غير المتوفرة'),
          const (_Tab.settings, 'dp-t-set', 'lu_settings', 'الإعدادات'),
          const (_Tab.misses, 'dp-t-miss', 'lu_search', 'البحث الفاشل'),
        ],
        on: _tab,
        onTap: (t) {
          setState(() => _tab = t);
          if (t == _Tab.misses && _misses == null) _loadMisses();
        },
      ),
      body: Column(children: [
        WebHeader(title: p.name.isEmpty ? 'صفحة طبيب' : p.name, icon: const WebIc('lu_stethoscope', size: 20, color: wTitle), actions: headerTools(context)),
        ...switch (_tab) { _Tab.items => _itemsTab(s, p), _Tab.out => _outTab(s, p), _Tab.settings => _settingsTab(p), _Tab.misses => _missTab() },
      ]),
    );
  }
}
