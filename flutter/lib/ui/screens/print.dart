// Preview, print, share and save of a receipt, an invoice or a statement, and
// the print settings of this phone. Nothing here writes to the cloud: a print
// that fails leaves the invoice as it is.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/js.dart';
import '../../core/print/document.dart' show Block, ltr;
import '../../core/sale/bill.dart';
import '../app_state.dart';
import '../print/job.dart';
import '../theme.dart';
import '../web/css.dart';
import '../web/overlays.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';

typedef Renderer = Future<Rendered> Function(PrintSettings settings);

enum PrintAction { print, share, save }

/// How «طباعة» sends a thermal receipt.
enum Method { bt, usb, system }

bool _working = false;

Renderer _invoice(AppState s, Json inv, {bool? a4}) => (p) => renderInvoice(inv, s.invMeta, (pid) => s.product('$pid'), a4: a4 ?? p.a4, width: p.width, now: s.today, signature: s.signature, stamp: s.stamp);

/// The print-time choice for thermal paper (web p2AskMode).
Future<Method?> _askMethod(BuildContext context) => showDialog<Method>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('طريقة الطباعة', style: ts(16, FontWeight.w800, navy)),
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: [
          for (final (m, label) in [(Method.bt, 'حرارية بالبلوتوث'), (Method.usb, 'حرارية بكابل USB'), (Method.system, 'خدمة الطباعة في أندرويد')])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppButton(label, key: Key('method-${m.name}'), color: m == Method.system ? soft : navy, textColor: m == Method.system ? navy : Colors.white, onTap: () => Navigator.pop(c, m)),
            ),
        ],
      ),
    );

/// The saved printer of this link, or one chosen now. Null: none, and why was said.
Future<PrinterDevice?> _choosePrinter(BuildContext context, Link link, {bool change = false}) async {
  final s = AppScope.read(context);
  final settings = await s.printSettings();
  final saved = settings.device(link);
  if (saved != null && !change) return saved;
  final ({List<PrinterDevice> devices, List<String> seen}) found;
  try {
    found = await s.busy(() => s.printer.printers(link));
  } on PrinterError catch (e) {
    if (context.mounted) await appNotice(context, title: 'تعذّر البحث عن الطابعة', text: e.message(link));
    return null;
  }
  if (!context.mounted) return null;
  if (found.devices.isEmpty) {
    await appNotice(context,
        title: 'لم يُعثر على طابعة',
        text: link == Link.bt
            ? 'شغّل الطابعة واقرنها من إعدادات البلوتوث في الهاتف، ثم أعد المحاولة.'
            : found.seen.isEmpty
                ? 'الهاتف لا يرى أي جهاز على منفذ USB. تحقّق من محوّل OTG والكابل وتشغيل الطابعة.'
                : 'الهاتف يرى أجهزة لا تقبل الطباعة:\n${found.seen.map(ltr).join('\n')}');
    return null;
  }
  // always shown, even for one: any USB device that takes data is listed
  final pick = await showDialog<PrinterDevice>(
          context: context,
          builder: (c) => SimpleDialog(
            title: Text('اختر الطابعة', style: ts(16, FontWeight.w800, navy)),
            children: [
              for (final d in found.devices)
                SimpleDialogOption(
                  key: Key('device-${d.key}'),
                  onPressed: () => Navigator.pop(c, d),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, FontWeight.w800, navy)),
                    Text(ltr(d.key), maxLines: 1, style: ts(12, FontWeight.w600, textSub)),
                  ]),
                ),
            ],
          ),
        );
  if (pick == null) return null;
  await s.savePrintSettings((await s.printSettings()).withDevice(link, pick));
  return pick;
}

/// Sends a thermal receipt straight to the printer. A failure is said and
/// changes nothing: the invoice stays as it is.
Future<void> _sendThermal(BuildContext context, Link link, Renderer render) async {
  if (_working) return;
  _working = true;
  final s = AppScope.read(context);
  String? failed;
  var sent = false;
  try {
    final device = await _choosePrinter(context, link);
    if (device == null) return;
    await s.busy(() async {
      final r = await render(await s.printSettings());
      await s.printer.send(link, device.key, await r.escPosBytes());
    });
    sent = true;
  } on PrinterError catch (e) {
    failed = e.message(link);
  } catch (e) {
    failed = '$e';
  } finally {
    _working = false;
  }
  if (!context.mounted) return;
  if (sent) appToast(context, 'أُرسلت إلى الطابعة');
  if (failed != null) await appNotice(context, title: 'تعذّرت الطباعة', text: failed!);
}

/// «طباعة»: A4 goes to Android's print service; thermal paper asks how.
Future<void> _print(BuildContext context, bool thermal, Renderer render, String name, String title) async {
  if (_working) return;
  final method = thermal ? await _askMethod(context) : Method.system;
  if (method == null || !context.mounted) return;
  switch (method) {
    case Method.bt:
      await _sendThermal(context, Link.bt, render);
    case Method.usb:
      await _sendThermal(context, Link.usb, render);
    case Method.system:
      await _run(context, PrintAction.print, render, name, title);
  }
}

/// Renders, writes the file and hands it to Android. One at a time.
Future<void> _run(BuildContext context, PrintAction action, Renderer render, String name, String title) async {
  if (_working) return;
  _working = true;
  final s = AppScope.read(context);
  String? done, failed;
  try {
    await s.busy(() async {
      final r = await render(await s.printSettings());
      final path = await s.printer.write(name, await r.pdf());
      switch (action) {
        case PrintAction.print:
          await s.printer.print(path, name, r.paperMm);
        case PrintAction.share:
          await s.printer.share(path, title);
        case PrintAction.save:
          if (await s.printer.save(path, name)) done = 'حُفظ الملف';
      }
    });
  } catch (e) {
    failed = '$e';
  } finally {
    // before any message: a notice left open must not block the next print
    _working = false;
  }
  if (!context.mounted) return;
  if (done != null) appToast(context, done!);
  if (failed != null) await appNotice(context, title: 'تعذّر تجهيز الملف', text: failed!);
}

/// A refused invoice is printed only after saying so (nothing is added on paper).
Future<bool> _acknowledged(BuildContext context, String id) async {
  final s = AppScope.read(context);
  if (!s.outbox.ops.any((o) => o.kind == 'sale' && o.inv == id && o.failed)) return true;
  return appConfirm(context, title: 'الفاتورة مرفوضة', text: 'رفض الخادم هذه الفاتورة، فهي غير مسجَّلة في السحابة. عالجها من «الصادرة».', confirm: 'متابعة');
}

Future<void> _open(BuildContext context, String title, String name, String fileTitle, Renderer render, {bool allowPrint = true}) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PrintPreviewScreen(title: title, name: name, fileTitle: fileTitle, render: render, allowPrint: allowPrint)));

String _no(Json inv) => str(inv['no']).isEmpty ? 'invoice' : str(inv['no']);

/// «معاينة»: follows the print type of this phone, and so do its share and save.
Future<void> previewInvoice(BuildContext context, Json inv) async {
  if (!await _acknowledged(context, str(inv['id'])) || !context.mounted) return;
  await _open(context, 'معاينة الفاتورة', _no(inv), 'فاتورة ${_no(inv)}', _invoice(AppScope.read(context), inv), allowPrint: inv['cancelled'] != true);
}

Future<void> printInvoice(BuildContext context, Json inv) async {
  final s = AppScope.read(context);
  if (!await _acknowledged(context, str(inv['id'])) || !context.mounted) return;
  final settings = await s.printSettings();
  if (!context.mounted) return;
  if (settings.previewFirst) {
    await _open(context, 'معاينة الفاتورة', _no(inv), 'فاتورة ${_no(inv)}', _invoice(s, inv));
  } else {
    await _print(context, !settings.a4, _invoice(s, inv), _no(inv), 'فاتورة ${_no(inv)}');
  }
}

/// «طباعة» of the sales screen: the way was already chosen (web p2PrintBy).
Future<void> printInvoiceBy(BuildContext context, Json inv, String mode) async {
  if (!await _acknowledged(context, str(inv['id'])) || !context.mounted) return;
  final s = AppScope.read(context);
  final name = _no(inv), title = 'فاتورة ${_no(inv)}';
  switch (mode) {
    case 'thermal':
      await _sendThermal(context, Link.bt, _invoice(s, inv, a4: false));
    case 'thermal-usb':
      await _sendThermal(context, Link.usb, _invoice(s, inv, a4: false));
    default:
      await _run(context, mode == 'pdf' ? PrintAction.save : PrintAction.print, _invoice(s, inv, a4: true), name, title);
  }
}

/// The share and save buttons of an invoice: always the A4 sheet, as on the web.
Future<void> exportInvoice(BuildContext context, Json inv, PrintAction action) async {
  if (!await _acknowledged(context, str(inv['id'])) || !context.mounted) return;
  await _run(context, action, _invoice(AppScope.read(context), inv, a4: true), _no(inv), 'فاتورة ${_no(inv)}');
}

/// «طباعة كشف الحساب»: what may make the balances wrong is said first.
Future<void> statementFor(BuildContext context, String key) async {
  final s = AppScope.read(context);
  final g = s.customers[key];
  if (g == null) return;
  final ids = {for (final b in g.invs) str(b['id'])};
  final warnings = [
    if (!s.invoices.complete) 'لم يكتمل تحميل الفواتير السابقة، فقد يكون الكشف ناقصاً.',
    if (s.outbox.ops.any((o) => o.invoiceIds.any(ids.contains))) 'على الزبون عمليات لم تُرسل أو رفضها الخادم. راجعها قبل تسليم الكشف.',
  ];
  if (warnings.isNotEmpty) {
    if (!await appConfirm(context, title: 'تنبيه', text: warnings.join('\n'), confirm: 'متابعة') || !context.mounted) return;
  }
  final today = dateIso(s.today.toLocal());
  await _open(context, 'كشف الحساب', 'customer-statement-$today', 'كشف حساب ${g.name}', (_) => renderStatement(g, s.invMeta, today: today));
}

/// «طباعة» of «الملخص المالي»: always an A4 sheet.
Future<void> summaryFor(BuildContext context, List<Block> doc, int year) =>
    _open(context, 'جداول الملخص المالي', 'financial-summary-$year', 'جداول الملخص المالي $year', (_) => renderSummary(doc));

/// «طباعة» of «الحسابات الختامية السنوية»: A4, and «حفظ باسم» gives the PDF.
Future<void> finalFor(BuildContext context, List<Block> doc, int year) =>
    _open(context, 'الحسابات الختامية السنوية', 'final-accounts-$year', 'الحسابات الختامية السنوية $year', (_) => renderSummary(doc));

/// «طباعة» of a register: A4 sheets; [name] is the file's.
Future<void> reportFor(BuildContext context, List<Block> doc, {required String title, required String name}) =>
    _open(context, title, name, title, (_) => renderReport(doc));

/// billprev.js: the receipt of an issued invoice on the page itself, with the
/// web's two buttons.
class InvoicePreview extends StatefulWidget {
  const InvoicePreview(this.inv, {super.key, this.framed = false});
  final Json inv;

  /// Inside the invoices page's pop-up: as tall as the receipt, up to the
  /// frame, which then scrolls it.
  final bool framed;

  @override
  State<InvoicePreview> createState() => _InvoicePreviewState();
}

class _InvoicePreviewState extends State<InvoicePreview> {
  List<ui.Image>? _pages;
  Rendered? _rendered;
  String? _error;
  String _shown = '';

  /// The phone prints on thermal paper (known before the receipt is ready).
  bool? _thermal;

  String get _version => [for (final k in ['id', 'editedAt', 'cancelled', 'paid', 'total', 'customer', 'notes']) str(widget.inv[k])].join('|');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reload();
  }

  @override
  void didUpdateWidget(InvoicePreview old) {
    super.didUpdateWidget(old);
    _reload();
  }

  void _reload() {
    if (_shown == _version) return;
    _shown = _version;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    final s = AppScope.read(context);
    final wanted = _shown;
    try {
      await s.busy(() async {
        final settings = await s.printSettings();
        if (mounted && _thermal == null) setState(() => _thermal = !settings.a4);
        final r = await _invoice(s, widget.inv)(settings);
        final pages = [for (final p in (widget.framed && r.dots != null ? [r.dots!] : r.preview)) await p.image()];
        if (!mounted || wanted != _shown) return;
        setState(() {
          _drop();
          _rendered = r;
          _pages = pages;
          _error = null;
        });
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذّر تجهيز المعاينة\n$e');
    }
  }

  void _drop() {
    for (final p in _pages ?? const <ui.Image>[]) {
      p.dispose();
    }
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  Renderer get _same => (_) async => _rendered!;

  Future<void> _ask() async {
    if (!await _acknowledged(context, str(widget.inv['id'])) || !mounted) return;
    final thermal = _rendered!.paperMm != null;
    final mode = await webChoices(context, [
      if (thermal) ...[
        ('thermal', 'lu_receipt_text', 'حرارية — بلوتوث', 'طباعة الإيصال على الطابعة الحرارية'),
        ('thermal-usb', 'lu_receipt_text', 'حرارية — USB', 'طباعة الإيصال بكبل USB'),
      ] else
        ('normal', 'lu_printer', 'طابعة عادية', 'طباعة A4 عبر نافذة الطباعة'),
      ('pdf', 'lu_file_text', 'ملف PDF', 'حفظ في الجهاز وفتح نافذة المشاركة'),
    ]);
    if (mode == null || !mounted) return;
    final no = _no(widget.inv), title = 'فاتورة $no';
    switch (mode) {
      case 'thermal':
        await _sendThermal(context, Link.bt, _same);
      case 'thermal-usb':
        await _sendThermal(context, Link.usb, _same);
      case 'pdf':
        // as the web: the file is kept, then offered to send
        await _run(context, PrintAction.save, _same, no, title);
        if (mounted) await _run(context, PrintAction.share, _same, no, title);
      default:
        await _run(context, PrintAction.print, _same, no, title);
    }
  }

  Future<void> _export(PrintAction action) async {
    if (!await _acknowledged(context, str(widget.inv['id'])) || !mounted) return;
    await _run(context, action, _same, _no(widget.inv), 'فاتورة ${_no(widget.inv)}');
  }

  @override
  Widget build(BuildContext context) {
    final pages = _pages;
    final ready = pages != null;
    final cancelled = widget.inv['cancelled'] == true;
    Widget button(Key key, String icon, String label, bool main, VoidCallback onTap) => Expanded(
          child: Box(
            key: key,
            height: 48,
            color: main ? wNavy : Colors.white,
            border: main ? wNavy : wSoftLine,
            radius: 12,
            onTap: ready ? onTap : null,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              WebIc(icon, size: 20, color: main ? Colors.white : wNavy),
              const SizedBox(width: 8),
              Text(label, maxLines: 1, style: css(14, FontWeight.w700, main ? Colors.white : wNavy, 17)),
            ]),
          ),
        );
    if (widget.framed) return _framedView(context, pages, cancelled);
    final framed = widget.framed;
    return Column(mainAxisSize: framed ? MainAxisSize.min : MainAxisSize.max, children: [
      Flexible(
        fit: framed ? FlexFit.loose : FlexFit.tight,
        child: _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: css(14, FontWeight.w700, wRed))))
            : ListView(key: const Key('preview-scroll'), shrinkWrap: framed, padding: framed ? const EdgeInsets.fromLTRB(12, 12, 12, 4) : const EdgeInsets.fromLTRB(20, 20, 20, 8), children: [
                if (!ready) Padding(padding: const EdgeInsets.all(24), child: Text('جاري التجهيز', textAlign: TextAlign.center, style: css(14, FontWeight.w700, wMute))),
                for (final (i, p) in (pages ?? const <ui.Image>[]).indexed)
                  Container(
                    key: Key('page-$i'),
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    color: Colors.white,
                    child: AspectRatio(aspectRatio: p.width / p.height, child: RawImage(image: p, fit: BoxFit.contain, filterQuality: FilterQuality.medium)),
                  ),
              ]),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(10, 4, 10, 8 + (framed ? 2 : MediaQuery.paddingOf(context).bottom)),
        child: Row(children: [
          if (cancelled) button(const Key('print-save'), 'lu_file_text', 'حفظ PDF', false, () => _export(PrintAction.save)) else button(const Key('print'), 'lu_printer', 'طباعة', true, _ask),
          const SizedBox(width: 8),
          button(const Key('print-share'), 'lu_message_circle', 'مشاركة واتساب', false, () => _export(PrintAction.share)),
        ]),
      ),
    ]);
  }

  /// The invoices page's pop-up (Saad's sample of 2026-12-29): a white card,
  /// the title with the number and a state badge, the receipt as paper on a
  /// grey field, and «طباعة الفاتورة» beside «مشاركة واتساب».
  Widget _framedView(BuildContext context, List<ui.Image>? pages, bool cancelled) {
    final ready = pages != null;
    final thermal = _rendered != null ? _rendered!.paperMm != null : (_thermal ?? true);
    final no = str(widget.inv['no']);
    final (badgeText, badgeInk, badgeBg, badgeIcon) = _error != null
        ? ('تعذّر التجهيز', wRed, const Color(0xFFFEF2F2), 'lu_circle_x')
        : !ready
            ? ('جاري التجهيز', const Color(0xFF64748B), const Color(0xFFF1F5F9), 'lu_refresh_cw')
            : cancelled
                ? ('فاتورة ملغاة', wRed, const Color(0xFFFEF2F2), 'lu_circle_x')
                : ('جاهز للطباعة', const Color(0xFF15803D), const Color(0xFFE9F9EF), 'lu_check');
    Widget button(Key key, Widget icon, String label, bool main, VoidCallback onTap) => Expanded(
          child: Box(
            key: key,
            height: 46,
            color: main ? wNavy : Colors.white,
            border: main ? wNavy : const Color(0xFFCBD5E1),
            radius: 10,
            onTap: ready ? onTap : null,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              icon,
              const SizedBox(width: 8),
              Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: css(15, FontWeight.w700, main ? Colors.white : wNavy, 20)))),
            ]),
          ),
        );
    final body = _error != null
        ? Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: css(14, FontWeight.w700, wRed, 21)))
        : !ready
            ? const SizedBox(height: 260)
            : LayoutBuilder(builder: (c, box) {
                final w = box.maxWidth;
                if (thermal) {
                  // thermal: the paper at full width, long lists scroll down
                  return SingleChildScrollView(
                    key: const Key('preview-scroll'),
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 24),
                    child: Column(children: [for (final (i, p) in pages.indexed) _Paper(key: Key('page-$i'), image: p, padding: const EdgeInsets.fromLTRB(16, 22, 16, 22))]),
                  );
                }
                // A4: the sheet fits the width; pinch to enlarge, then it moves both ways
                final sheetW = w - 24;
                final heights = [for (final p in pages) sheetW * p.height / p.width + 12];
                final total = heights.fold<double>(24, (a, b) => a + b);
                return SizedBox(
                  height: total < box.maxHeight ? total : box.maxHeight,
                  child: InteractiveViewer(
                    key: const Key('preview-scroll'),
                    constrained: false,
                    minScale: 1,
                    maxScale: 4,
                    child: SizedBox(
                      width: w,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                        child: Column(children: [
                          for (final (i, p) in pages.indexed)
                            Padding(padding: const EdgeInsets.only(bottom: 12), child: _Paper(key: Key('page-$i'), image: p, a4: true)),
                        ]),
                      ),
                    ),
                  ),
                );
              });
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(18, 16, 10, 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // one line at every width: on a narrow phone the line shrinks a little
              FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(thermal ? 'معاينة الطباعة الحرارية' : 'معاينة الطباعة', key: const Key('preview-title'), style: css(18, FontWeight.w800, wNavy, 26)),
                if (no.isNotEmpty) const SizedBox(width: 10),
                if (no.isNotEmpty)
                  Container(
                    key: const Key('preview-no'),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(8)),
                    child: Text(no, textDirection: TextDirection.ltr, style: css(14.5, FontWeight.w700, const Color(0xFF0F172A), 21)),
                  ),
              ])),
              const SizedBox(height: 10),
              Container(
                key: const Key('preview-badge'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(badgeText, style: css(14, FontWeight.w500, badgeInk, 20)),
                  const SizedBox(width: 6),
                  WebIc(badgeIcon, size: 16, color: badgeInk),
                ]),
              ),
            ]),
          ),
          Box(key: const Key('preview-close'), width: 40, height: 40, radius: 10, label: 'إغلاق', onTap: () => Navigator.pop(context), child: const WebIc('lu_x', size: 26, color: Color(0xFF64748B))),
        ]),
      ),
      Container(height: 1, color: const Color(0xFFE2E8F0)),
      Flexible(child: Container(margin: const EdgeInsets.symmetric(horizontal: 16), color: const Color(0xFFF1F3F6), child: body)),
      Container(height: 1, color: const Color(0xFFE2E8F0)),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Row(children: [
          if (cancelled)
            button(const Key('print-save'), const WebIc('lu_file_text', size: 22, color: Colors.white), 'حفظ PDF', true, () => _export(PrintAction.save))
          else
            button(const Key('print'), const WebIc('lu_printer', size: 22, color: Colors.white), 'طباعة الفاتورة', true, _ask),
          const SizedBox(width: 12),
          button(const Key('print-share'), SvgPicture.string(_waSvg, width: 24, height: 24), 'مشاركة واتساب', false, () => _export(PrintAction.share)),
        ]),
      ),
    ]);
  }
}

class PrintPreviewScreen extends StatefulWidget {
  const PrintPreviewScreen({super.key, required this.title, required this.name, required this.fileTitle, required this.render, this.allowPrint = true});
  final String title, name, fileTitle;
  final Renderer render;
  final bool allowPrint;

  @override
  State<PrintPreviewScreen> createState() => _PrintPreviewState();
}

class _PrintPreviewState extends State<PrintPreviewScreen> {
  List<ui.Image>? _pages;
  Rendered? _rendered;
  String? _error;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    try {
      await s.busy(() async {
        final r = await widget.render(await s.printSettings());
        final pages = [for (final p in r.preview) await p.image()];
        if (!mounted) return;
        setState(() {
          _rendered = r;
          _pages = pages;
        });
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذّر تجهيز المعاينة\n$e');
    }
  }

  @override
  void dispose() {
    for (final p in _pages ?? const <ui.Image>[]) {
      p.dispose();
    }
    super.dispose();
  }

  Renderer get _same => (_) async => _rendered!;

  @override
  Widget build(BuildContext context) {
    final pages = _pages;
    final paper = _rendered?.paperMm;
    final ready = pages != null;
    return Scaffold(
      body: Column(children: [
        AppHeader(title: widget.title, icon: 'tile_bill'),
        Expanded(
          child: _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: ts(14, FontWeight.w700, danger))))
              : ListView(padding: const EdgeInsets.all(12), children: [
                  if (paper != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text('الورق ${paper.w > 70 ? '80' : '58'} ملم', textAlign: TextAlign.center, style: ts(12.5, FontWeight.w800, textSub)),
                    ),
                  if (!ready) Padding(padding: const EdgeInsets.all(24), child: Text('جاري التجهيز', textAlign: TextAlign.center, style: ts(14, FontWeight.w700, textSub))),
                  for (final (i, p) in (pages ?? const <ui.Image>[]).indexed)
                    Container(
                      key: Key('page-$i'),
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: paper == null ? const EdgeInsets.all(10) : EdgeInsets.zero,
                      color: Colors.white,
                      child: AspectRatio(aspectRatio: p.width / p.height, child: RawImage(image: p, fit: BoxFit.contain, filterQuality: FilterQuality.medium)),
                    ),
                ]),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 10 + MediaQuery.paddingOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (widget.allowPrint) ...[
              AppButton('طباعة', key: const Key('preview-print'), onTap: ready ? () => _print(context, paper != null, _same, widget.name, widget.fileTitle) : null),
              const SizedBox(height: 8),
            ],
            Row(children: [
              Expanded(child: AppButton('مشاركة واتساب', key: const Key('preview-share'), color: okGreen, onTap: ready ? () => _run(context, PrintAction.share, _same, widget.name, widget.fileTitle) : null)),
              const SizedBox(width: 10),
              Expanded(child: AppButton('حفظ PDF', key: const Key('preview-save'), color: soft, textColor: navy, onTap: ready ? () => _run(context, PrintAction.save, _same, widget.name, widget.fileTitle) : null)),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class PrintSettingsScreen extends StatefulWidget {
  const PrintSettingsScreen({super.key});
  @override
  State<PrintSettingsScreen> createState() => _PrintSettingsState();
}

class _PrintSettingsState extends State<PrintSettingsScreen> {
  PrintSettings? _value;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    AppScope.read(context).printSettings().then((v) {
      if (mounted) setState(() => _value = v);
    });
  }

  Future<void> _set(PrintSettings v) async {
    setState(() => _value = v);
    final s = AppScope.read(context);
    await s.busy(() => s.savePrintSettings(v));
  }

  Future<void> _pick(Link link) async {
    await _choosePrinter(context, link, change: true);
    if (!mounted) return;
    final v = await AppScope.read(context).printSettings();
    if (mounted) setState(() => _value = v);
  }

  Future<void> _test(Link link) async {
    final s = AppScope.read(context);
    await _sendThermal(context, link, (p) => renderTest(s.invMeta, width: p.width, now: s.today.toLocal()));
    if (!mounted) return;
    final v = await s.printSettings();
    if (mounted) setState(() => _value = v);
  }

  Widget _printer(Link link, String label, PrinterDevice? d) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$label: ${d?.name ?? 'لم تُختر'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, FontWeight.w800, navy)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: AppButton('اختيار الطابعة', key: Key('pick-${link.name}'), color: soft, textColor: navy, onTap: () => _pick(link))),
            const SizedBox(width: 10),
            Expanded(child: AppButton('طباعة تجريبية', key: Key('test-${link.name}'), onTap: () => _test(link))),
          ]),
        ]),
      );

  Widget _box(String title, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text(title, maxLines: 1, style: ts(15, FontWeight.w800, navy)), const SizedBox(height: 10), ...children]),
      );

  Widget _pair(List<(String, String, bool, VoidCallback)> choices) => Row(children: [
        for (final (i, c) in choices.indexed) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: ChoiceBox(c.$2, key: Key(c.$1), on: c.$3, onTap: c.$4, height: 44)),
        ],
      ]);

  @override
  Widget build(BuildContext context) {
    final v = _value;
    return Scaffold(
      body: Column(children: [
        const AppHeader(title: 'إعدادات الطباعة', icon: 'lu_settings'),
        Expanded(
          child: v == null
              ? const SizedBox()
              : ListView(padding: EdgeInsets.fromLTRB(16, 14, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
                  _box('نوع الطباعة', [
                    _pair([('print-thermal', 'طابعة حرارية', !v.a4, () => _set(v.copy(a4: false))), ('print-a4', 'طابعة عادية A4', v.a4, () => _set(v.copy(a4: true)))]),
                  ]),
                  _box('عرض الورق الحراري', [
                    _pair([('width-80', 'ورق 80 ملم', v.width == 576, () => _set(v.copy(width: 576))), ('width-58', 'ورق 58 ملم', v.width == 384, () => _set(v.copy(width: 384)))]),
                  ]),
                  _box('الطابعة الحرارية', [
                    _printer(Link.bt, 'بلوتوث', v.bt),
                    _printer(Link.usb, 'USB', v.usb),
                  ]),
                  _box('المعاينة', [
                    SizedBox(
                      height: 44,
                      child: Row(children: [
                        Expanded(child: Text('معاينة قبل الطباعة', maxLines: 1, style: ts(14, FontWeight.w800, navy))),
                        Switch(key: const Key('preview-first'), value: v.previewFirst, onChanged: (x) => _set(v.copy(previewFirst: x))),
                      ]),
                    ),
                  ]),
                  Text('للبلوتوث: اقرن الطابعة أولاً من إعدادات الهاتف.\nالورق الحراري يُطبع بالبلوتوث أو USB أو خدمة أندرويد.\nبيانات الفاتورة (العنوان والهاتف وغيرها) تُعدَّل من تطبيق الويب.', style: ts(12.5, FontWeight.w700, textSub, 1.7)),
                ]),
        ),
      ]),
    );
  }
}

/// The WhatsApp mark the web's share buttons use (data.js SHARE_WA_SVG), in its green.
const _waSvg = '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg" fill="#16A34A"><path d="M17.472 14.382c-.297-.149-1.758-.867-2.03-.967-.273-.099-.471-.148-.67.15-.197.297-.767.966-.94 1.164-.173.199-.347.223-.644.075-.297-.15-1.255-.463-2.39-1.475-.883-.788-1.48-1.761-1.653-2.059-.173-.297-.018-.458.13-.606.134-.133.298-.347.446-.52.149-.174.198-.298.298-.497.099-.198.05-.371-.025-.52-.075-.149-.669-1.612-.916-2.207-.242-.579-.487-.5-.669-.51-.173-.008-.371-.01-.57-.01-.198 0-.52.074-.792.372-.272.297-1.04 1.016-1.04 2.479 0 1.462 1.065 2.875 1.213 3.074.149.198 2.096 3.2 5.077 4.487.709.306 1.262.489 1.694.625.712.227 1.36.195 1.871.118.571-.085 1.758-.719 2.006-1.413.248-.694.248-1.289.173-1.413-.074-.124-.272-.198-.57-.347m-5.421 7.403h-.004a9.87 9.87 0 01-5.031-1.378l-.361-.214-3.741.982.998-3.648-.235-.374a9.86 9.86 0 01-1.51-5.26c.001-5.45 4.436-9.884 9.888-9.884 2.64 0 5.122 1.03 6.988 2.898a9.825 9.825 0 012.893 6.994c-.003 5.45-4.437 9.884-9.885 9.884m8.413-18.297A11.815 11.815 0 0012.05 0C5.495 0 .16 5.335.157 11.892c0 2.096.547 4.142 1.588 5.945L.057 24l6.305-1.654a11.882 11.882 0 005.683 1.448h.005c6.554 0 11.89-5.335 11.893-11.893a11.821 11.821 0 00-3.48-8.413Z"/></svg>';

/// A sheet of paper: white, a soft shadow, and for a receipt the torn
/// teeth of a roll at its top and bottom.
class _Paper extends StatelessWidget {
  const _Paper({super.key, required this.image, this.padding = EdgeInsets.zero, this.a4 = false});
  final ui.Image image;
  final EdgeInsets padding;
  final bool a4;

  @override
  Widget build(BuildContext context) {
    final picture = AspectRatio(aspectRatio: image.width / image.height, child: RawImage(image: image, fit: BoxFit.contain, filterQuality: FilterQuality.medium));
    if (a4) {
      return DecoratedBox(
        decoration: BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: const Color(0x260F172A), blurRadius: 10, offset: const Offset(0, 2))]),
        child: picture,
      );
    }
    return CustomPaint(
      painter: const _TornShadow(),
      child: ClipPath(clipper: const _Torn(), child: ColoredBox(color: Colors.white, child: Padding(padding: padding, child: picture))),
    );
  }
}

Path _tornPath(Size size) {
  const tooth = 6.0, depth = 3.0;
  final n = (size.width / tooth).floor().clamp(1, 10000), step = size.width / n;
  final p = Path()..moveTo(0, depth);
  for (var i = 0; i < n; i++) {
    p.lineTo(i * step + step / 2, 0);
    p.lineTo((i + 1) * step, depth);
  }
  p.lineTo(size.width, size.height - depth);
  for (var i = n; i > 0; i--) {
    p.lineTo(i * step - step / 2, size.height);
    p.lineTo((i - 1) * step, size.height - depth);
  }
  return p..close();
}

class _Torn extends CustomClipper<Path> {
  const _Torn();
  @override
  Path getClip(Size size) => _tornPath(size);
  @override
  bool shouldReclip(_Torn old) => false;
}

class _TornShadow extends CustomPainter {
  const _TornShadow();
  @override
  void paint(Canvas canvas, Size size) => canvas.drawShadow(_tornPath(size), const Color(0x660F172A), 4, false);
  @override
  bool shouldRepaint(_TornShadow old) => false;
}
