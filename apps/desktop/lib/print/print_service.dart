import 'dart:convert';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bitmap.dart';
import 'escpos.dart';
import 'receipt_view.dart';
import 'win_printer.dart';

/// إعدادات الطباعة (محلية على هذا الجهاز).
class PrintSettings {
  PrintSettings({this.printer, this.paper = 576, this.cut = true, this.drawer = false, this.preview = false, this.clear = false});
  String? printer;
  int paper; // 576 = ورق 80 ملم، 384 = ورق 58 ملم
  bool cut, drawer, preview, clear;

  static Future<PrintSettings> load() async {
    final p = await SharedPreferences.getInstance();
    return PrintSettings(
      printer: p.getString('print.printer'),
      paper: p.getInt('print.paper') == 384 ? 384 : 576,
      cut: p.getBool('print.cut') ?? true,
      drawer: p.getBool('print.drawer') ?? false,
      preview: p.getBool('print.preview') ?? false,
      clear: p.getBool('print.clear') ?? false,
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    if (printer == null) {
      await p.remove('print.printer');
    } else {
      await p.setString('print.printer', printer!);
    }
    await p.setInt('print.paper', paper);
    await p.setBool('print.cut', cut);
    await p.setBool('print.drawer', drawer);
    await p.setBool('print.preview', preview);
    await p.setBool('print.clear', clear);
  }
}

/// نصوص الإيصال من منطق الويب (+ بيانات الصيدلية invMeta المخزنة في pharmacy/metadata إن وُجدت).
Future<ReceiptData> receiptData(CatalogEngine eng, LocalDb db, Map<String, dynamic> bill) async {
  String? meta;
  final m = await db.getKv('meta');
  if (m != null) {
    final inv = (jsonDecode(m) as Map)['invMeta'];
    if (inv is Map) meta = jsonEncode(inv);
  }
  final j = jsonDecode(eng.m2ReceiptJson(jsonEncode(bill), meta)) as Map<String, dynamic>;
  final ts = DateTime.tryParse('${bill['issuedTs'] ?? ''}')?.toLocal() ?? DateTime.now();
  String p(int n) => n.toString().padLeft(2, '0');
  return ReceiptData(j, '${p(ts.hour)}:${p(ts.minute)}');
}

/// يرسم الإيصال ويطبعه صامتاً على الطابعة المحددة. يرمي PrinterError برسالة عربية.
Future<void> printReceipt(BuildContext context, Bitmap1 bmp, PrintSettings s) async {
  final name = s.printer ?? WinPrinter.defaultPrinter();
  if (name == null) throw PrinterError('لم تُحدَّد طابعة. افتح إعدادات الطباعة واخترها.');
  WinPrinter.sendRaw(name, EscPos.receipt(bmp, cut: s.cut, drawer: s.drawer));
}

/// معاينة الإيصال كما سيُطبع (بلونين). يرجع true عند الضغط على «طباعة».
Future<bool> showReceiptPreview(BuildContext context, Bitmap1 bmp, {bool canPrint = true}) async {
  final img = await bmp.toImage();
  if (!context.mounted) return false;
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: ctx.cSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 760),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('معاينة الإيصال', style: ruqaa(size: 20, color: ctx.cTitle)),
              const SizedBox(height: 4),
              Text('الورق ${bmp.width == 576 ? 80 : 58} ملم · ${bmp.width ~/ 8} ملم عرض الطباعة', style: TextStyle(fontSize: 12, color: ctx.cTextSub)),
              const SizedBox(height: 10),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(color: const Color(0xFFE8EAEE), borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.all(10),
                  child: SingleChildScrollView(child: Center(child: SizedBox(width: bmp.width * 0.62, child: AspectRatio(aspectRatio: bmp.width / bmp.height, child: RawImage(image: img, fit: BoxFit.fill, filterQuality: FilterQuality.medium))))),
                ),
              ),
              const SizedBox(height: 12),
              Row(children: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('إغلاق', style: TextStyle(color: ctx.cTextSub))),
                const Spacer(),
                if (canPrint)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(120, 44), backgroundColor: DiwanColors.navy, foregroundColor: DiwanColors.gold),
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(LucideIcons.printer, size: 18),
                    label: const Text('طباعة'),
                  ),
              ]),
            ]),
          ),
        ),
      ),
    ),
  );
  return r ?? false;
}

/// نافذة إعدادات الطباعة: الطابعة وعرض الورق والقص والدرج. [onTest] يطبع إيصالاً تجريبياً (بطلب المستخدم فقط).
Future<void> showPrintSettings(BuildContext context, {Future<void> Function(PrintSettings)? onTest}) async {
  final s = await PrintSettings.load();
  final printers = WinPrinter.list();
  s.printer ??= WinPrinter.defaultPrinter();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: StatefulBuilder(builder: (ctx, setS) {
        Widget sw(String t, bool v, ValueChanged<bool> f) => Row(children: [Expanded(child: Text(t)), Switch(value: v, onChanged: (x) => setS(() => f(x)))]);
        return AlertDialog(
          backgroundColor: ctx.cSurface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text('إعدادات الطباعة', style: ruqaa(size: 20, color: ctx.cTitle)),
          content: SizedBox(
            width: 440,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('الطابعة', style: TextStyle(fontSize: 12, color: ctx.cTextSub)),
              const SizedBox(height: 4),
              if (printers.isEmpty)
                Text('لا توجد طابعات مثبّتة في ويندوز.', style: TextStyle(color: ctx.cTextSub))
              else
                DropdownButtonFormField<String>(
                  initialValue: printers.contains(s.printer) ? s.printer : null,
                  isExpanded: true,
                  decoration: const InputDecoration(isDense: true),
                  items: [for (final p in printers) DropdownMenuItem(value: p, child: Directionality(textDirection: TextDirection.ltr, child: Text(p, overflow: TextOverflow.ellipsis)))],
                  onChanged: (v) => setS(() => s.printer = v),
                ),
              const SizedBox(height: 12),
              Text('عرض الورق', style: TextStyle(fontSize: 12, color: ctx.cTextSub)),
              const SizedBox(height: 4),
              Row(children: [
                for (final (w, t) in [(576, 'ورق 80 ملم'), (384, 'ورق 58 ملم')]) ...[
                  ChoiceChip(label: Text(t), selected: s.paper == w, onSelected: (_) => setS(() => s.paper = w)),
                  const SizedBox(width: 8),
                ],
              ]),
              const SizedBox(height: 8),
              sw('قص الورق بعد الطباعة', s.cut, (v) => s.cut = v),
              sw('فتح درج النقود بعد الطباعة', s.drawer, (v) => s.drawer = v),
              sw('معاينة الإيصال قبل الطباعة', s.preview, (v) => s.preview = v),
              sw('تحسين وضوح الإيصال (خط أسمك ونصوص أكبر)', s.clear, (v) => s.clear = v),
            ]),
          ),
          actions: [
            if (onTest != null)
              TextButton(
                onPressed: () async {
                  try {
                    await s.save();
                    await onTest(s);
                  } catch (e) {
                    if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e')));
                  }
                },
                child: const Text('طباعة تجريبية'),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text('إلغاء', style: TextStyle(color: ctx.cTextSub))),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(96, 44), backgroundColor: DiwanColors.navy),
              onPressed: () async {
                await s.save();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حفظ'),
            ),
          ],
        );
      }),
    ),
  );
}
