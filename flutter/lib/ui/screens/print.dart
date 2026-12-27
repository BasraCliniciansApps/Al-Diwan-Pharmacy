// Preview, print, share and save of a receipt, an invoice or a statement, and
// the print settings of this phone. Nothing here writes to the cloud: a print
// that fails leaves the invoice as it is.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/sale/bill.dart';
import '../app_state.dart';
import '../print/job.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/payments.dart';
import '../widgets/selling.dart';

typedef Renderer = Future<Rendered> Function(PrintSettings settings);

enum PrintAction { print, share, save }

bool _working = false;

Renderer _invoice(AppState s, Json inv, {bool? a4}) => (p) => renderInvoice(inv, s.invMeta, (pid) => s.product('$pid'), a4: a4 ?? p.a4, width: p.width, now: s.today);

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
    await _run(context, PrintAction.print, _invoice(s, inv), _no(inv), 'فاتورة ${_no(inv)}');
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
        AppHeader(title: widget.title, icon: 'tile_bill', brand: false),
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
              AppButton('طباعة', key: const Key('preview-print'), onTap: ready ? () => _run(context, PrintAction.print, _same, widget.name, widget.fileTitle) : null),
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
        const AppHeader(title: 'إعدادات الطباعة', icon: 'lu_settings', brand: false),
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
                  _box('المعاينة', [
                    SizedBox(
                      height: 44,
                      child: Row(children: [
                        Expanded(child: Text('معاينة قبل الطباعة', maxLines: 1, style: ts(14, FontWeight.w800, navy))),
                        Switch(key: const Key('preview-first'), value: v.previewFirst, onChanged: (x) => _set(v.copy(previewFirst: x))),
                      ]),
                    ),
                  ]),
                  Text('الطباعة تمر بخدمة الطباعة في أندرويد.\nالطباعة المباشرة على الطابعة الحرارية بالبلوتوث أو USB لم تُضف بعد.\nبيانات الفاتورة (العنوان والهاتف وغيرها) تُعدَّل من تطبيق الويب.', style: ts(12.5, FontWeight.w700, textSub, 1.7)),
                ]),
        ),
      ]),
    );
  }
}
