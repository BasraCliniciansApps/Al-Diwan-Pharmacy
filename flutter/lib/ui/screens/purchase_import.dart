// «استيراد فاتورة المذخر» (impui.js): the sheet of «وارد جديد»'s import button
// (impOpen), the reading of a picture or a PDF ON THE PHONE (the native
// "diwan/import" channel: ML Kit; a PDF's pages are drawn and read), the
// full page that reviews what was read (render, rowHtml, foot), the choice of
// an item (choose) and the supplier's memory (saveMap). Applying the rows to the
// draft is the entry screen's (impApplyRows, core/imp_core.dart): nothing of the
// stock changes until the list itself is saved, as on the web.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/imp_core.dart';
import '../../core/js.dart';
import '../../core/purchases.dart' show puKey;
import '../app_state.dart';
import '../list_edits.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/overlays.dart';
import 'quick_fill.dart' show aiInvoice;
import 'stock_forms.dart' show NewItemScreen;

const importChannel = MethodChannel('diwan/import');

// style.css .imp-* (tokens.css)
const _bg = Color(0xFFF2F4F8), _soft = Color(0xFFE2E8F0), _control = Color(0xFF718096), _alt = Color(0xFFF1F5F9);
const _text = Color(0xFF0F172A), _sub = Color(0xFF475569), _mute = Color(0xFF5B6B82), _ink = Color(0xFF000000);
const _ok = Color(0xFF0B7A5A), _warn = Color(0xFFB45309), _bad = Color(0xFFB91C1C);
const _offBg = Color(0xFFE2E8F0), _offText = Color(0xFF6B7A90);

/// A reading that did not give words, with the message the user sees.
class ImportFailed implements Exception {
  const ImportFailed(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The words of a picture or a PDF, read on the phone: {t, l, r, t0, b}.
Future<List<Json>> importRead(String path, {required bool pdf}) async {
  try {
    final got = await importChannel.invokeMethod<List<Object?>>(pdf ? 'pdf' : 'image', {'path': path});
    return [for (final w in got ?? const []) if (w is Map) w.cast<String, dynamic>()];
  } on MissingPluginException {
    throw const ImportFailed('القراءة متاحة في تطبيق أندرويد فقط');
  } on PlatformException catch (e) {
    throw ImportFailed(str(e.message).isEmpty ? 'تعذّرت القراءة' : str(e.message));
  }
}

bool _isPdf(String path) => path.toLowerCase().endsWith('.pdf');

/// What the user chose in the sheet: 'cam', 'gal' or 'pdf'.
typedef ImportPicker = Future<String?> Function(String src);

class ImportFlow {
  /// A picture from the camera or the gallery (tests replace it).
  static ImportPicker picker = _pickImage;

  /// A PDF from the phone's files: the system's file chooser (MainActivity
  /// «pickPdf», copied into the app's cache; tests replace it). Null: the PDF
  /// choice tells how to share one to the app instead.
  static Future<String?> Function()? pickPdf = _pickPdf;

  static Future<String?> _pickPdf() => importChannel.invokeMethod<String>('pickPdf');

  static Future<String?> _pickImage(String src) async {
    final f = await ImagePicker().pickImage(source: src == 'cam' ? ImageSource.camera : ImageSource.gallery, maxWidth: 2400, maxHeight: 2400, imageQuality: 90);
    return f?.path;
  }
}

/// A picture or a PDF shared to the app (WhatsApp «مشاركة», the files app):
/// the native side keeps it until asked ('shared'), or sends it while the app runs.
class ImportShare {
  /// The file waiting for «وارد جديد».
  static final file = ValueNotifier<String?>(null);

  /// Incoming sections open, and whether the top one is on screen.
  static int screens = 0;
  static bool Function()? onScreen;

  static void listen(void Function(String path) arrived) {
    importChannel.setMethodCallHandler((call) async {
      if (call.method == 'shared' && call.arguments is String && (call.arguments as String).isNotEmpty) arrived(call.arguments as String);
      return null;
    });
  }

  /// The file shared before the app was running, if any.
  static Future<String?> take() async {
    try {
      final p = await importChannel.invokeMethod<String>('shared');
      return p == null || p.isEmpty ? null : p;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

/// What the review hands back: its rows as the web keeps them, and the
/// supplier's memory as it stands (forgotten links already saved).
class ImportDone {
  const ImportDone(this.rows, this.map);
  final List<Json> rows;
  final Json map;
}

// ---------------------------------------------------------------- the sheet

/// impOpen's sheet: 'cam', 'gal', 'pdf', or null («إلغاء», or outside).
Future<String?> showImportSheet(BuildContext context, String supplier) => showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x8C0A1428),
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (c, _, _) {
        Widget opt(String src, String label, {bool cancel = false}) => Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Box(
                key: Key('imp-opt-$src'),
                height: 56,
                color: cancel ? Colors.white : _alt,
                border: _soft,
                radius: 12,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: cancel ? Alignment.center : AlignmentDirectional.centerStart,
                onTap: () => Navigator.pop(c, cancel ? null : src),
                child: Text(label, maxLines: 1, style: css(13.333, FontWeight.w700, cancel ? _sub : _text)),
              ),
            );
        return Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              key: const Key('imp-sheet'),
              width: double.infinity,
              constraints: const BoxConstraints(maxWidth: 720),
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(c).bottom),
              decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('استيراد فاتورة «$supplier»', maxLines: 1, overflow: TextOverflow.ellipsis, style: css(16, FontWeight.w800, wNavy, 24)),
                ),
                opt('cam', 'تصوير الفاتورة بالكاميرا'),
                opt('gal', 'اختيار صورة من المعرض'),
                opt('pdf', 'اختيار ملف PDF'),
                opt('x', 'إلغاء', cancel: true),
              ]),
            ),
          ),
        );
      },
    );

/// impOpen → pick → run → render: the sheet (unless [file] is already here),
/// the reading with the progress line, then the review. Null when nothing is
/// to be added. The caller has checked the supplier (and that it is no gift).
Future<ImportDone?> importInvoice(BuildContext context, {required String supplier, String? file}) async {
  var path = file;
  if (path == null) {
    final src = await showImportSheet(context, supplier);
    if (src == null || !context.mounted) return null;
    if (src == 'pdf') {
      final pick = ImportFlow.pickPdf;
      Future<ImportDone?> hint() async {
        await webAlert(context, 'اختيار ملف PDF', text: 'شارك ملف PDF إلى التطبيق من واتساب أو مدير الملفات', info: true, measured: true);
        return null;
      }

      if (pick == null) return hint();
      try {
        path = await pick();
      } on MissingPluginException {
        // an app built before the chooser: sharing still works
        if (!context.mounted) return null;
        return hint();
      } on PlatformException {
        path = null;
      }
    } else {
      try {
        path = await ImportFlow.picker(src);
      } on PlatformException {
        path = null;
      }
    }
    if (path == null || !context.mounted) return null;
  }
  final s = AppScope.read(context);
  // run(): the words, the lines, the missing line suggested, the matching
  final Json res;
  try {
    // the model first, for a picture; the phone when it cannot, unasked
    res = await s.busy(() async {
      final pdf = _isPdf(path!);
      return (pdf ? null : await aiInvoice(s, path!)) ?? impParseLines(await importRead(path!, pdf: pdf));
    });
  } catch (e) {
    if (context.mounted) await webAlert(context, 'تعذّرت قراءة الفاتورة', text: '$e', measured: true);
    return null;
  }
  if (!context.mounted) return null;
  final rows0 = [for (final r in res['rows'] as List) (r as Map).cast<String, dynamic>()];
  var unparsed = [for (final t in (res['unparsed'] as List? ?? const [])) jsStr(t)];
  if (rows0.isEmpty) {
    await webAlert(context, 'لم تُقرأ مواد', text: 'تأكد أن الصورة واضحة ومستقيمة وتظهر جدول المواد كاملاً، أو جرّب ملف PDF.', measured: true);
    return null;
  }
  try {
    final sg = impSuggestMissing(res);
    if (sg != null) {
      rows0.add((sg['row'] as Map).cast<String, dynamic>());
      unparsed = unparsed.where((t) => t != sg['text']).toList();
    }
  } catch (_) {
    // the web ignores it too
  }
  final rec = s.purchases.data?.suppliers.where((x) => puKey(x['name']) == puKey(supplier)).firstOrNull;
  final map = <String, dynamic>{};
  if (rec?['impMap'] is Map) {
    (rec!['impMap'] as Map).forEach((k, v) => map['$k'] = v is Map ? Map<String, dynamic>.from(v) : v);
  }
  final rows = impMatch(rows0, s.products, map, s.forms.dispName);
  for (final r in rows) {
    r['exp'] = str(r['expiry']);
    r['skip'] = false;
    r['picked'] = false;
  }
  final totals = res['totals'] is Map ? (res['totals'] as Map).cast<String, dynamic>() : null;
  return Navigator.of(context).push<ImportDone>(MaterialPageRoute(builder: (_) => ImportReview(supplier: supplier, rows: rows, map: map, totals: totals, unparsed: unparsed)));
}

// ---------------------------------------------------------------- the review

String _fmtExp(String iso) => iso.length >= 7 ? '${iso.substring(5, 7)}/${iso.substring(0, 4)}' : '';

/// latin(): Arabic and Persian digits as Latin ones.
String _latin(String v) => String.fromCharCodes([for (final c in v.runes) c >= 0x660 && c <= 0x669 ? 48 + c - 0x660 : (c >= 0x6F0 && c <= 0x6F9 ? 48 + c - 0x6F0 : c)]);

/// dir="auto": the direction of the first strong letter.
TextDirection _dirOf(String s) {
  for (final c in s.runes) {
    if ((c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || (c >= 0xC0 && c <= 0x24F)) return TextDirection.ltr;
    if (c >= 0x590 && c <= 0x8FF) return TextDirection.rtl;
  }
  return TextDirection.rtl;
}

class _Row {
  _Row(this.r)
      : qty = TextEditingController(text: jsStr(r['qty'] ?? '')),
        bonus = TextEditingController(text: str(r['bonus'])),
        price = TextEditingController(text: jsStr(r['price'] ?? '')),
        exp = TextEditingController(text: _fmtExp(str(r['exp'])));
  final Json r;
  final TextEditingController qty, bonus, price, exp;
  final expFocus = FocusNode();
  final key = GlobalKey();

  void dispose() {
    for (final c in [qty, bonus, price, exp]) {
      c.dispose();
    }
    expFocus.dispose();
  }
}

class ImportReview extends StatefulWidget {
  const ImportReview({super.key, required this.supplier, required this.rows, required this.map, this.totals, this.unparsed = const []});
  final String supplier;
  final List<Json> rows;
  final Json map;
  final Json? totals;
  final List<String> unparsed;

  @override
  State<ImportReview> createState() => _ImportReviewState();
}

class _ImportReviewState extends State<ImportReview> {
  late final _rows = [for (final r in widget.rows) _Row(r)];
  late final Json _map = widget.map;
  bool _unpOpen = false;
  Timer? _expTimer;

  @override
  void initState() {
    super.initState();
    for (final (i, x) in _rows.indexed) {
      x.expFocus.addListener(() {
        if (!x.expFocus.hasFocus) _blur(i);
      });
    }
  }

  @override
  void dispose() {
    _expTimer?.cancel();
    for (final x in _rows) {
      x.dispose();
    }
    super.dispose();
  }

  ({int g, int y, int r, int sk, int noExp, num sum}) _counts() {
    var g = 0, y = 0, rd = 0, sk = 0, noExp = 0;
    num sum = 0;
    for (final x in _rows) {
      final r = x.r;
      // the totals check counts every row read, skipped too
      sum += numberOf(r['qty']).let0 * numberOf(r['price']).let0;
      if (truthy(r['skip'])) {
        sk++;
        continue;
      }
      if (r['state'] == 'green') {
        g++;
      } else if (r['state'] == 'yellow') {
        y++;
      } else {
        rd++;
      }
      if (str(r['exp']).isEmpty) noExp++;
    }
    return (g: g, y: y, r: rd, sk: sk, noExp: noExp, sum: sum);
  }

  Future<void> _close() async {
    final v = await webSheet(context, kind: SheetKind.danger, title: 'إغلاق المراجعة؟', text: 'لن يُضاف شيء إلى الوارد.', confirm: 'نعم، أغلق', cancel: 'رجوع');
    if (v == 'ok' && mounted) Navigator.pop(context);
  }

  void _apply() => Navigator.pop(context, ImportDone([for (final x in _rows) x.r], _map));

  Future<void> _forget(_Row x) async {
    final r = x.r, key = str(r['key']);
    _map.remove(key);
    final s = AppScope.read(context);
    // saveMap: best effort, as the web's
    await s.busy(() => s.impMapSave(widget.supplier, {key: null}));
    if (!mounted) return;
    final nr = impMatch([
      {'raw': r['raw'], 'qty': r['qty'], 'price': r['price'], 'value': r['value'], 'bonus': r['bonus'], 'expiry': r['exp'], 'pack': r['pack']}
    ], s.products, _map, s.forms.dispName).first;
    setState(() {
      r['state'] = nr['state'];
      r['pid'] = nr['pid'];
      r['alts'] = nr['alts'];
      r['note'] = nr['note'];
      r['mem'] = false;
      r['picked'] = false;
    });
  }

  Future<void> _choose(_Row x) async {
    final r = x.r;
    final got = await showImportPick(context, r);
    if (!mounted) return;
    if (got is Json) {
      setState(() {
        r['pid'] = got['id'];
        r['state'] = 'green';
        r['picked'] = true;
        r['note'] = '';
        r['skip'] = false;
        r['mem'] = false;
      });
    } else if (got == 'new') {
      // newProduct: the item form with the name read; then «ربط بمادة من المخزن»
      await Navigator.push<int>(context, MaterialPageRoute<int>(builder: (_) => NewItemScreen(name: impNameOf(r['raw']).replaceFirst(RegExp(r'\*.*$'), '').trim(), fromPurchase: true)));
      if (mounted) webToast(context, 'بعد حفظ المادة', sub: 'اضغط «ربط بمادة من المخزن» واختر المادة الجديدة.', ms: 3500);
    }
  }

  void _onExp(int i, String v) {
    final x = _rows[i], r = x.r;
    final d = _latin(v).replaceAll(RegExp(r'\D'), ''), iso = impExpParse(d);
    _expTimer?.cancel();
    if (iso.isNotEmpty && (d.length == 4 || d.length == 6)) {
      r['exp'] = iso;
      x.exp.value = TextEditingValue(text: _fmtExp(iso), selection: TextSelection.collapsed(offset: _fmtExp(iso).length));
      setState(() {});
      _advance(i);
    } else if (iso.isNotEmpty && (d.length == 3 || d.length == 5)) {
      // 428 → 04/2028 after a short pause in the typing
      _expTimer = Timer(const Duration(milliseconds: 900), () {
        final c = impExpParse(_latin(x.exp.text));
        if (c.isNotEmpty && mounted) {
          setState(() => r['exp'] = c);
          x.exp.value = TextEditingValue(text: _fmtExp(c), selection: TextSelection.collapsed(offset: _fmtExp(c).length));
        }
      });
    } else if (d.isEmpty) {
      setState(() => r['exp'] = '');
    }
  }

  void _blur(int i) {
    final x = _rows[i], r = x.r;
    _expTimer?.cancel();
    final iso = impExpParse(_latin(x.exp.text));
    if (iso.isNotEmpty) {
      r['exp'] = iso;
      x.exp.text = _fmtExp(iso);
    } else if (x.exp.text.trim().isNotEmpty) {
      x.exp.text = _fmtExp(str(r['exp']));
    }
    if (mounted) setState(() {});
  }

  void _advance(int i) {
    for (var j = i + 1; j < _rows.length; j++) {
      if (truthy(_rows[j].r['skip'])) continue;
      _rows[j].expFocus.requestFocus();
      final c = _rows[j].key.currentContext;
      if (c != null) Scrollable.ensureVisible(c, alignment: .5, duration: const Duration(milliseconds: 250));
      return;
    }
    FocusScope.of(context).unfocus();
  }

  Widget _mini(String label, VoidCallback onTap, {Key? key, bool ok = false}) => IntrinsicWidth(
          child: Box(
        key: key,
        height: 44,
        color: ok ? wNavy : Colors.white,
        border: ok ? wNavy : _control,
        radius: 12,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        onTap: onTap,
        child: Text(label, maxLines: 1, softWrap: false, style: css(13.333, FontWeight.w700, ok ? Colors.white : wNavy)),
      ));

  Widget _field(_Row x, int i, String f, String label) {
    final exp = f == 'exp';
    final c = switch (f) { 'qty' => x.qty, 'bonus' => x.bonus, 'price' => x.price, _ => x.exp };
    OutlineInputBorder line(Color col, [double w = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: col, width: w));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(height: 18, child: Text(label, maxLines: 1, style: css(12, FontWeight.w400, _sub, 18))),
      const SizedBox(height: 2),
      SizedBox(
        height: 48,
        child: TextField(
          key: Key('imp-$f-$i'),
          controller: c,
          focusNode: exp ? x.expFocus : null,
          // one line, as an <input>: a long value runs on, never onto a second line
          maxLines: 1,
          textAlign: TextAlign.center,
          textAlignVertical: TextAlignVertical.center,
          textDirection: exp ? TextDirection.ltr : null,
          keyboardType: TextInputType.number,
          style: css(16, FontWeight.w400, _ink, 20),
          onChanged: exp
              ? (v) => _onExp(i, v)
              : (v) {
                  x.r[f] = _latin(v).replaceAll(RegExp(r'\D'), '');
                  if (f != 'bonus') setState(() {});
                },
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.white,
            isDense: true,
            hintText: exp ? '1228' : null,
            hintStyle: css(16, FontWeight.w400, const Color(0xFF757575), 20),
            // a line of 20 px in the middle of the web's 48 px box
            contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 14),
            enabledBorder: line(_control),
            focusedBorder: line(wNavy, 1.5),
          ),
        ),
      ),
    ]);
  }

  Widget _row(AppState s, int i) {
    final x = _rows[i], r = x.r;
    final p = r['pid'] != null ? s.product(jsStr(r['pid'])) : null;
    final skip = truthy(r['skip']);
    final state = str(r['state']);
    final edge = skip ? _control : (state == 'green' ? _ok : state == 'yellow' ? _warn : _bad);
    final red = !skip && state != 'green' && state != 'yellow';
    final name = p != null ? s.forms.dispName(p) : str(r['raw']);
    final acts = [
      if (!skip && state == 'yellow' && p != null)
        _mini('تأكيد هذه المادة', key: Key('imp-ok-$i'), ok: true, () => setState(() {
              r['state'] = 'green';
              r['picked'] = true;
              r['note'] = '';
            })),
      if (!skip && red) _mini('ربط بمادة من المخزن', key: Key('imp-link-$i'), ok: true, () => _choose(x)),
      if (!skip && truthy(r['mem'])) _mini('نسيان هذا الربط', key: Key('imp-forget-$i'), () => _forget(x)),
    ];
    final card = CustomPaint(
      key: x.key,
      painter: _Card(edge),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 13, 17, 13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 48,
            child: Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: edge, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(
                child: Box(
                  key: Key('imp-pn-$i'),
                  height: 48,
                  // dir="auto": a Latin name from the left
                  alignment: _dirOf(name) == TextDirection.ltr ? Alignment.centerLeft : Alignment.centerRight,
                  onTap: () => _choose(x),
                  child: Text(name,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      textDirection: _dirOf(name),
                      textAlign: TextAlign.start,
                      style: css(13.333, FontWeight.w700, red ? _bad : _text)),
                ),
              ),
              const SizedBox(width: 8),
              _mini(skip ? 'استرجاع' : 'تخطي', key: Key('imp-skip-$i'), () => setState(() => r['skip'] = !skip)),
            ]),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 18,
            child: Text(str(r['raw']), maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(12, FontWeight.w400, _mute, 18)),
          ),
          if (str(r['note']).isNotEmpty) ...[const SizedBox(height: 8), Text(str(r['note']), style: css(12, FontWeight.w400, _warn, 18))],
          if (acts.isNotEmpty) ...[const SizedBox(height: 8), Wrap(spacing: 8, runSpacing: 8, children: acts)],
          const SizedBox(height: 8),
          Row(children: [
            for (final (k, (f, label)) in const [('qty', 'الكمية'), ('bonus', 'البونص'), ('price', 'السعر'), ('exp', 'الانتهاء')].indexed) ...[
              if (k > 0) const SizedBox(width: 8),
              Expanded(child: _field(x, i, f, label)),
            ],
          ]),
        ]),
      ),
    );
    return Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 12), child: skip ? Opacity(opacity: .55, child: card) : card);
  }

  Widget _unparsed() => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Container(
          key: const Key('imp-unp'),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _soft)),
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GestureDetector(
              key: const Key('imp-unp-toggle'),
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _unpOpen = !_unpOpen),
              child: SizedBox(
                height: 21,
                child: Row(children: [
                  // the <summary>'s own marker
                  SizedBox(width: 14.8, child: Align(alignment: AlignmentDirectional.centerStart, child: CustomPaint(size: const Size(8, 9), painter: _Marker(_unpOpen)))),
                  Flexible(child: Text('سطور لم تُفهم (${widget.unparsed.length}) — أضفها يدوياً إن كانت مواد', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: css(14, FontWeight.w400, _warn, 21))),
                ]),
              ),
            ),
            if (_unpOpen)
              for (final t in widget.unparsed)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SizedBox(height: 18, child: Text(t, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(12, FontWeight.w400, _mute, 18))),
                ),
          ]),
        ),
      );

  Widget _foot() {
    final c = _counts();
    final t = widget.totals;
    final nums = [for (final n in (t?['nums'] as List? ?? const [])) numberOf(n)];
    final tot = nums.isEmpty ? 0 : nums.reduce((a, b) => a > b ? a : b);
    Widget? chk;
    if (tot > 0) {
      final match = (c.sum - tot).abs() <= (tot * 0.002 > 5 ? tot * 0.002 : 5);
      chk = Text(match ? 'المجموع مطابق للفاتورة' : 'مجموع المواد ${fmtNum(c.sum)} والفاتورة ${fmtNum(tot)} — راجع الكميات والأسعار',
          key: const Key('imp-chk'), maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w400, match ? _ok : _bad, 24));
    }
    final left = c.y + c.r;
    final b = css(14, FontWeight.w700, _sub, 21), n = css(14, FontWeight.w400, _sub, 21);
    return Container(
      key: const Key('imp-foot'),
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
      decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: _soft))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: 21,
          child: Text.rich(
            key: const Key('imp-sum'),
            TextSpan(children: [
              TextSpan(text: '${c.g}', style: b),
              TextSpan(text: ' مؤكدة · ', style: n),
              TextSpan(text: '${c.y}', style: b),
              TextSpan(text: ' للتأكيد · ', style: n),
              TextSpan(text: '${c.r}', style: b),
              TextSpan(text: ' غير مربوطة${c.sk > 0 ? ' · ${c.sk} متخطاة' : ''}${c.noExp > 0 ? ' · ${c.noExp} بلا تاريخ' : ''}', style: n),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (chk != null) ...[const SizedBox(height: 8), SizedBox(height: 24, child: Align(alignment: AlignmentDirectional.centerStart, child: chk))],
        const SizedBox(height: 8),
        Box(
          key: const Key('imp-go'),
          height: 56,
          radius: 12,
          color: left > 0 ? _offBg : wNavy,
          onTap: left > 0 ? null : _apply,
          child: Text(left > 0 ? 'أكمل المواد الصفراء والحمراء أو تخطَّها' : 'إضافة إلى الوارد', maxLines: 1, style: css(13.333, FontWeight.w800, left > 0 ? _offText : Colors.white)),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _close();
      },
      child: Scaffold(
        backgroundColor: _bg,
        resizeToAvoidBottomInset: true,
        body: Column(children: [
          Stack(children: [
            Container(
              key: const Key('imp-hd'),
              padding: EdgeInsets.fromLTRB(16, 12 + top, 16, 12),
              decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: _soft))),
              child: Row(children: [
                _mini('إغلاق', key: const Key('imp-close'), _close),
                const SizedBox(width: 12),
                Expanded(child: Text('مراجعة فاتورة «${widget.supplier}»', maxLines: 1, overflow: TextOverflow.ellipsis, style: css(16, FontWeight.w700, wNavy, 24))),
              ]),
            ),
            // the app's progress line (saving the memory), over the bottom edge
            if (s.showProgress) const Positioned(left: 0, right: 0, bottom: 0, height: 3, child: LinearProgressIndicator(key: Key('progress'), color: wGold, backgroundColor: wNavy, minHeight: 3)),
          ]),
          Expanded(
            child: ListView(
              key: const Key('imp-list'),
              padding: const EdgeInsets.all(12),
              children: [
                for (var i = 0; i < _rows.length; i++) _row(s, i),
                if (widget.unparsed.isNotEmpty) _unparsed(),
              ],
            ),
          ),
          _foot(),
        ]),
      ),
    );
  }
}

extension on double {
  /// Number(x) || 0.
  double get let0 => isNaN ? 0 : this;
}

/// .imp-row: white, a 1 px line around and a 5 px edge of its state at the
/// start (the right), the corners rounded 12 px; the colours meet on the
/// corners' diagonals as CSS draws them.
class _Card extends CustomPainter {
  const _Card(this.edge);
  final Color edge;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final outer = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12));
    final inner = RRect.fromLTRBAndCorners(1, 1, w - 5, h - 1,
        topLeft: const Radius.circular(11), bottomLeft: const Radius.circular(11), topRight: const Radius.elliptical(7, 11), bottomRight: const Radius.elliptical(7, 11));
    canvas.drawRRect(inner, Paint()..color = Colors.white);
    final ring = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(outer)
      ..addRRect(inner);
    canvas.drawPath(ring, Paint()..color = _soft);
    canvas.save();
    canvas.clipPath(Path()
      ..moveTo(w, 0)
      ..lineTo(w - 60, 12)
      ..lineTo(w - 60, h - 12)
      ..lineTo(w, h)
      ..close());
    canvas.drawPath(ring, Paint()..color = edge);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Card old) => old.edge != edge;
}

/// `summary`'s marker: a small triangle, to the start when folded, down when open.
class _Marker extends CustomPainter {
  const _Marker(this.open);
  final bool open;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path();
    if (open) {
      p
        ..moveTo(0, 1.5)
        ..lineTo(size.width, 1.5)
        ..lineTo(size.width / 2, size.height - .5);
    } else {
      // in a right-to-left page it points left
      p
        ..moveTo(size.width, 0)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height / 2);
    }
    canvas.drawPath(p..close(), Paint()..color = _warn);
  }

  @override
  bool shouldRepaint(_Marker old) => old.open != open;
}

// ---------------------------------------------------------------- choose

/// Fuzzy.build over the items not archived: name, company, active ingredient.
class _Fz {
  _Fz(this.items) {
    for (var i = 0; i < items.length; i++) {
      final p = items[i];
      final t = fuzzyNorm('${str(p['name'])} ${str(p['brand'])} ${str(p['activeIngredient'])}');
      hay.add(t);
      final seen = <String>{};
      for (final w in fuzzyPhon(t).split(' ')) {
        if (w.isEmpty || !seen.add(w)) continue;
        (dict[w] ??= []).add(i);
      }
    }
    words = dict.keys.toList();
  }
  final List<Json> items;
  final hay = <String>[];
  final dict = <String, List<int>>{};
  late final List<String> words;

  (int, List<String>)? _near(String t, int origLen) {
    final lt = t.length, tl = fuzzyTol(origLen);
    final exact = <String>[];
    var best = 99;
    var bw = <String>[];
    if (lt < 3 && lt < origLen) return null;
    for (final w in words) {
      if (w.contains(t)) {
        exact.add(w);
        continue;
      }
      if (tl == 0 || exact.isNotEmpty) continue;
      final lw = w.length;
      var d = (lw - lt <= tl && lt - lw <= tl) ? fuzzyOsa(t, w, tl) : tl + 1;
      if (lw > lt) {
        final d2 = fuzzyOsa(t, w.substring(0, lt + 1), tl);
        if (d2 < d) d = d2;
      }
      if (d > tl || d / lt > 0.25) continue;
      if (d < best) {
        best = d;
        bw = [w];
      } else if (d == best) {
        bw.add(w);
      }
    }
    if (exact.isNotEmpty) return (0, exact);
    if (bw.isEmpty || bw.length > 8) return null;
    return (best, bw);
  }

  /// Fuzzy.search(index, q, {limit}).items
  List<Json> search(String query, {int limit = 8}) {
    final q = fuzzyNorm(query);
    final toks = q.isEmpty ? const <String>[] : q.split(' ');
    if (toks.isEmpty) return const [];
    final hits = [for (var i = 0; i < hay.length; i++) if (toks.every(hay[i].contains)) i];
    if (hits.isNotEmpty) return [for (final i in hits) items[i]];
    Map<int, int>? score;
    for (final tok in toks) {
      final nw = _near(fuzzyPhon(tok), tok.length);
      if (nw == null) return const [];
      final cur = <int, int>{};
      for (final w in nw.$2) {
        for (final id in dict[w]!) {
          cur[id] = nw.$1;
        }
      }
      if (score == null) {
        score = cur;
      } else {
        final nx = <int, int>{};
        cur.forEach((id, d) {
          if (score!.containsKey(id)) nx[id] = score[id]! + d;
        });
        score = nx;
      }
      if (score.isEmpty) return const [];
    }
    final arr = score!.keys.toList()..sort((a, b) => score![a] != score[b] ? score[a]!.compareTo(score[b]!) : a.compareTo(b));
    return [for (final i in arr.take(limit)) items[i]];
  }
}

_Fz? _fz;
List<Json>? _fzFor;

List<Json> _searchProducts(AppState s, String q) {
  if (!identical(_fzFor, s.products) || _fz == null) {
    // the web's products, newest id first
    final items = [for (final p in s.products) if (!truthy(p['arch'])) p]..sort((a, b) => numberOf(b['id']).compareTo(numberOf(a['id'])));
    _fz = _Fz(items);
    _fzFor = s.products;
  }
  return _fz!.search(q).take(12).toList();
}

/// choose(): «اختر المادة من المخزن». The item picked, 'new' («مادة جديدة»),
/// or null («إغلاق»).
Future<Object?> showImportPick(BuildContext context, Json r) {
  final s = AppScope.read(context);
  final first = <Json>[for (final id in (r['alts'] as List? ?? const [])) if (s.product(jsStr(id)) case final p?) p];
  final cur = r['pid'] != null ? s.product(jsStr(r['pid'])) : null;
  if (cur != null && !first.contains(cur)) first.insert(0, cur);
  return showGeneralDialog<Object>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'إغلاق',
    barrierColor: const Color(0x66000000),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (c, _, _) => _Pick(raw: str(r['raw']), first: first),
  );
}

class _Pick extends StatefulWidget {
  const _Pick({required this.raw, required this.first});
  final String raw;
  final List<Json> first;
  @override
  State<_Pick> createState() => _PickState();
}

class _PickState extends State<_Pick> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Widget _btn(String label, Color bg, Color fg, VoidCallback onTap, Key key) =>
      Box(key: key, height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, maxLines: 1, style: css(15.2, FontWeight.w800, fg, 22.8)));

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final mq = MediaQuery.of(context);
    final list = _q.text.trim().isEmpty ? widget.first : _searchProducts(s, _q.text);
    return Align(
      alignment: Alignment.bottomCenter,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
          child: Container(
            key: const Key('imp-pick'),
            width: mq.size.width * .94,
            constraints: BoxConstraints(maxHeight: (mq.size.height - mq.viewInsets.bottom) * .9),
            decoration: BoxDecoration(color: Colors.white, borderRadius: const BorderRadius.vertical(top: Radius.circular(26)), boxShadow: [cssShadow(const Color(0x610A1428), 0, 22, 60)]),
            child: Stack(children: [
              Positioned(top: 8, left: 0, right: 0, child: Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: wSoftLine, borderRadius: BorderRadius.circular(2))))),
              Padding(
                padding: EdgeInsets.fromLTRB(10, 14, 10, 14 + mq.padding.bottom),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // a question with no icon keeps the icon's room empty
                  Row(children: [const SizedBox(width: 56), Expanded(child: Text('اختر المادة من المخزن', style: css(16.8, FontWeight.w800, wPop, 25.2)))]),
                  const SizedBox(height: 12),
                  SizedBox(height: 21, child: Text(widget.raw, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(12, FontWeight.w400, _mute, 21))),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 48,
                    child: TextField(
                      key: const Key('imp-q'),
                      controller: _q,
                      expands: true,
                      maxLines: null,
                      // bidi.js: a Latin name typed runs from the left
                      textDirection: _q.text.trim().isEmpty ? null : _dirOf(_q.text),
                      textAlignVertical: TextAlignVertical.center,
                      style: css(16, FontWeight.w400, _ink),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.white,
                        isDense: true,
                        hintText: 'ابحث بالاسم',
                        hintStyle: css(16, FontWeight.w400, const Color(0xFF757575)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 13),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _control)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: wNavy, width: 1.5)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: mq.size.height * .5),
                      child: list.isEmpty
                          ? SizedBox(height: 48.5, child: Center(child: Text('لا نتائج', style: css(14, FontWeight.w400, _mute, 24.5))))
                          : ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
                              for (final (i, p) in list.indexed)
                                Padding(
                                  padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                                  child: Box(
                                    key: Key('imp-cand-${jsStr(p['id'])}'),
                                    height: 48,
                                    color: _alt,
                                    border: _soft,
                                    radius: 12,
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    alignment: AlignmentDirectional.centerStart,
                                    onTap: () => Navigator.pop(context, p),
                                    child: Text(s.forms.dispName(p), maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: css(13.333, FontWeight.w400, _text)),
                                  ),
                                ),
                            ]),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(children: [
                    Expanded(child: _btn('مادة جديدة', wRedSoft, wRed, () => Navigator.pop(context, 'new'), const Key('imp-new'))),
                    const SizedBox(width: 12),
                    Expanded(child: _btn('إغلاق', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context), const Key('imp-pick-close'))),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
