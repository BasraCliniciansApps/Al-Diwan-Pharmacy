import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';
import '../print/a4_render.dart';
import '../print/a4_view.dart';
import '../print/escpos.dart';
import '../print/print_service.dart';
import '../print/receipt_render.dart';
import '../print/win_printer.dart';
import 'pos_state.dart';

int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
num _num(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;
String _n(num v) => fmtNum(v, frac: v == v.roundToDouble() ? 0 : 2);

/// شاشة البيع: المواد على اليسار، والفاتورة على اليمين (التصميم المعتمد).
class PosPage extends ConsumerStatefulWidget {
  const PosPage({super.key, this.scan, this.scanT});
  final String? scan, scanT;
  @override
  ConsumerState<PosPage> createState() => _PosPageState();
}

class _PosPageState extends ConsumerState<PosPage> {
  final _q = TextEditingController();
  final _focus = FocusNode();
  Timer? _deb;
  List<int> _ids = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if ((Platform.environment['DIWAN_POSDEMO'] ?? '').isEmpty) {
        ref.read(posProvider.notifier).restoreDraft();
      }
      ref.read(posProvider.notifier).refresh();
      if (widget.scan != null) _scan(widget.scan!);
      if ((Platform.environment['DIWAN_POSDEMO'] ?? '').isNotEmpty) _demo();
    });
  }

  /// للتطوير فقط: يملأ الفاتورة بمواد تركيبية لالتقاط صورة للشاشة.
  Future<void> _demo() async {
    final st = ref.read(catalogProvider).value;
    if (st == null) {
      Future.delayed(const Duration(milliseconds: 500), () => mounted ? _demo() : null);
      return;
    }
    final c = ref.read(posProvider.notifier);
    final ids = st.engine.query(const StockQuery(inStock: true)).take(3).toList();
    for (final id in ids) {
      c.add(id);
    }
    c.step(0, 1);
    if (Platform.environment['DIWAN_POSDEMO'] == 'a4') {
      c.setCredit(true, '10000');
      c.setDiscount('1500');
      final bill = {...c.billMap(id: 'demo', no: 'INV-1ABC-0042'), 'customer': 'أحمد علي', 'doctor': 'د. سعد', 'issuedTs': DateTime.now().toUtc().toIso8601String(), 'notes': 'ملاحظة تجريبية'};
      final data = await receiptData(st.engine, ref.read(dbProvider), bill);
      if (!mounted) return;
      final pages = await renderA4(context, data);
      final dir = Platform.environment['DIWAN_A4_OUT'] ?? '';
      if (dir.isNotEmpty) {
        final png = await (await _toImg(pages.first)).toByteData(format: ui.ImageByteFormat.png);
        await File('$dir\\a4.png').writeAsBytes(png!.buffer.asUint8List());
        await File('$dir\\a4.pdf').writeAsBytes(buildPdf(pages));
        final pr = Platform.environment['DIWAN_A4_PRINTER'];
        if (pr != null && pr.isNotEmpty) {
          try {
            WinPrinter.printPages(pr, [for (final p in pages) (w: p.w, h: p.h, rgba: p.rgba)], outputFile: '$dir\\a4_printed.pdf');
            await File('$dir\\a4_print.ok').writeAsString('ok');
          } catch (e) {
            await File('$dir\\a4_print.err').writeAsString('$e');
          }
        }
      }
      return;
    }
    if (Platform.environment['DIWAN_POSDEMO'] == 'receipt') {
      c.setCredit(true, '10000');
      c.setDiscount('1500');
      final bill = {...c.billMap(id: 'demo', no: 'INV-1ABC-0042'), 'issuedTs': DateTime.now().toUtc().toIso8601String(), 'notes': 'ملاحظة تجريبية'};
      final data = await receiptData(st.engine, ref.read(dbProvider), bill);
      if (!mounted) return;
      final bmp = await renderReceipt(context, data, width: 576, clear: Platform.environment['DIWAN_CLEAR'] == '1');
      if (!mounted) return;
      final out = Platform.environment['DIWAN_RECEIPT_PNG'];
      if (out != null && out.isNotEmpty) {
        final png = await (await bmp.toImage()).toByteData(format: ui.ImageByteFormat.png);
        await File(out).writeAsBytes(png!.buffer.asUint8List());
      }
      if (!mounted) return;
      unawaited(showReceiptPreview(context, bmp));
      return;
    }
    final q = 'pan';
    _q.text = q;
    _search();
  }

  Future<ui.Image> _toImg(A4Page p) {
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(p.rgba, p.w, p.h, ui.PixelFormat.rgba8888, c.complete);
    return c.future;
  }

  @override
  void didUpdateWidget(PosPage old) {
    super.didUpdateWidget(old);
    if (widget.scanT != old.scanT && widget.scan != null) _scan(widget.scan!);
  }

  @override
  void dispose() {
    _deb?.cancel();
    _q.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _search() {
    final st = ref.read(catalogProvider).value;
    if (st == null) return;
    final t = _q.text.trim();
    setState(() => _ids = t.isEmpty ? const [] : st.engine.search(t).take(60).toList());
  }

  /// باركود: مطابقة واحدة تُضاف مباشرة.
  void _scan(String code) {
    final st = ref.read(catalogProvider).value;
    if (st == null) return;
    final ids = st.engine.search(code);
    if (ids.length == 1) {
      ref.read(posProvider.notifier).add(ids.first);
      _toast('أُضيف: ${st.byId[ids.first]?['name'] ?? ''}');
    } else {
      _q.text = code;
      _search();
      _toast(ids.isEmpty ? 'لا توجد مادة بهذا الباركود' : 'أكثر من مادة تطابق الباركود');
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Directionality(textDirection: TextDirection.rtl, child: Text(m)), duration: const Duration(milliseconds: 1800), behavior: SnackBarBehavior.floating, width: 420));
  }

  void _addFromSearch(int id) {
    ref.read(posProvider.notifier).add(id);
    _q.clear();
    setState(() => _ids = const []);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(catalogProvider).value;
    if (st == null) return const Center(child: CircularProgressIndicator(color: DiwanColors.gold));
    final pos = ref.watch(posProvider);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): () => _focus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => _focus.requestFocus(),
      },
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(flex: 11, child: _InvoicePanel(st: st, pos: pos, onToast: _toast)),
          const SizedBox(width: 14),
          Expanded(flex: 10, child: _searchPanel(st)),
        ]),
      ),
    );
  }

  Widget _searchPanel(CatalogState st) {
    return DCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _q,
          focusNode: _focus,
          autofocus: true,
          onChanged: (_) {
            _deb?.cancel();
            _deb = Timer(const Duration(milliseconds: 100), _search);
          },
          onSubmitted: (_) {
            if (_ids.isNotEmpty) _addFromSearch(_ids.first);
          },
          decoration: InputDecoration(
            hintText: 'بحث بالاسم أو امسح الباركود   (F2)',
            prefixIcon: const Icon(LucideIcons.search, size: 18),
            suffixIcon: _q.text.isEmpty ? null : IconButton(icon: const Icon(LucideIcons.x, size: 16), onPressed: () { _q.clear(); _search(); }),
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        Text(_ids.isEmpty ? '' : '${_ids.length} نتيجة', style: TextStyle(fontSize: 12, color: context.cTextSub)),
        const SizedBox(height: 6),
        Expanded(
          child: _ids.isEmpty
              ? Center(child: Text(_q.text.trim().isEmpty ? 'ابدأ بالكتابة أو امسح الباركود لإضافة مادة' : 'لا توجد نتائج', style: TextStyle(color: context.cTextSub)))
              : ListView.separated(
                  itemCount: _ids.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, k) => _ResultRow(st: st, id: _ids[k], first: k == 0, onTap: () => _addFromSearch(_ids[k])),
                ),
        ),
        Text('Enter: إضافة أول نتيجة · الباركود يضيف مباشرة', style: TextStyle(fontSize: 11, color: context.cTextSub)),
      ]),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.st, required this.id, required this.first, required this.onTap});
  final CatalogState st;
  final int id;
  final bool first;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final r = st.rowById[id];
    final p = st.byId[id];
    if (r == null || p == null) return const SizedBox.shrink();
    final out = !r.inStock;
    return Material(
      color: context.cSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: first ? DiwanColors.gold : context.cBorder, width: first ? 1.5 : 1)),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(children: [
            Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: out ? DiwanColors.danger : DiwanColors.success)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)))),
                Text([r.brand, r.pack].where((x) => x.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: context.cTextSub)),
              ]),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(_n((p['price'] as num?) ?? 0), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: out ? context.cTextSub : context.cText)),
              Text(out ? 'نافد' : r.qtyLabel, style: TextStyle(fontSize: 11, color: out ? DiwanColors.danger : context.cTextSub)),
            ]),
          ]),
        ),
      ),
    );
  }
}

// ======================= الفاتورة =======================

class _InvoicePanel extends ConsumerWidget {
  const _InvoicePanel({required this.st, required this.pos, required this.onToast});
  final CatalogState st;
  final PosState pos;
  final void Function(String) onToast;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctl = ref.read(posProvider.notifier);
    final user = ref.watch(sessionProvider).value;
    final plan = {for (final p in pos.plan) _i(p['pid']): p};
    final expired = [for (final e in (pos.ev?['expired'] as List? ?? const [])) '$e'];
    return DCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text(pos.editBase != null ? 'تعديل الفاتورة ${pos.editBase!['no'] ?? ''}' : 'فاتورة جديدة', style: ruqaa(size: 20, color: pos.editBase != null ? DiwanColors.gold : context.cTitle)),
          if (pos.editBase != null)
            TextButton.icon(
              onPressed: pos.busy ? null : () => _abortEdit(context, ref),
              icon: const Icon(LucideIcons.undo2, size: 15),
              label: const Text('تراجع عن التعديل'),
            ),
          const Spacer(),
          if (pos.lastNo != null && pos.items.isEmpty) ...[
            Text('آخر فاتورة: ${pos.lastNo}', style: TextStyle(fontSize: 12, color: DiwanColors.success)),
            if (pos.lastBill != null) TextButton.icon(onPressed: () => _printBill(context, ref, pos.lastBill!, force: true), icon: const Icon(LucideIcons.printer, size: 15), label: const Text('إعادة طباعة')),
            if (pos.lastBill != null) TextButton.icon(onPressed: () => _printBill(context, ref, pos.lastBill!, pdf: true), icon: const Icon(LucideIcons.fileText, size: 15), label: const Text('PDF')),
          ],
          IconButton(tooltip: 'فتح درج النقود', visualDensity: VisualDensity.compact, icon: Icon(LucideIcons.vault, size: 17, color: context.cTextSub), onPressed: () => _openDrawer(context)),
          IconButton(tooltip: 'إعدادات الطباعة', visualDensity: VisualDensity.compact, icon: Icon(LucideIcons.settings, size: 17, color: context.cTextSub), onPressed: () => _printSettings(context, ref)),
          if (pos.items.isNotEmpty) ...[
            Text('${pos.items.length} مادة', style: TextStyle(fontSize: 12, color: context.cTextSub)),
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: pos.busy ? null : () async {
                if (await showDiwanConfirm(context, title: 'تفريغ الفاتورة', message: 'ستُحذف كل المواد من الفاتورة الحالية.', confirmLabel: 'تفريغ', danger: true)) ctl.clear();
              },
              icon: const Icon(LucideIcons.trash2, size: 15),
              label: const Text('تفريغ'),
            ),
          ],
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: pos.items.isEmpty
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(LucideIcons.shoppingCart, size: 40, color: context.cBorder),
                  const SizedBox(height: 8),
                  Text('الفاتورة فارغة', style: TextStyle(color: context.cTextSub)),
                ]))
              : ListView.separated(
                  itemCount: pos.items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, k) => _ItemCard(
                    key: ValueKey('${pos.items[k]['pid']}-${pos.items[k]['unit']}-$k'),
                    i: k,
                    it: pos.items[k],
                    st: st,
                    plan: plan[_i(pos.items[k]['pid'])],
                    expired: expired.contains('${pos.items[k]['name']}'),
                    canCost: user?.isOwner ?? false,
                  ),
                ),
        ),
        const SizedBox(height: 8),
        const Divider(height: 1),
        const SizedBox(height: 8),
        _line(context, 'المجموع', _n(pos.sub)),
        if (pos.disc > 0) _line(context, 'الخصم', '− ${_n(pos.disc)}', color: DiwanColors.success),
        if (pos.credit) ...[
          _line(context, 'المدفوع', _n(num.tryParse(pos.paid) ?? 0)),
          _line(context, 'المتبقي (آجل)', _n((pos.total - (num.tryParse(pos.paid) ?? 0)).clamp(0, double.infinity)), color: DiwanColors.danger),
        ],
        const SizedBox(height: 2),
        Row(children: [
          Text('الصافي', style: ruqaa(size: 18, color: context.cTitle)),
          const Spacer(),
          Text('${_n(pos.total)} د.ع', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        ]),
        if ((pos.ev?['words'] ?? '').toString().isNotEmpty && pos.total > 0)
          Padding(padding: const EdgeInsets.only(top: 2), child: Text('${pos.ev!['words']} دينار عراقي فقط لا غير', style: TextStyle(fontSize: 11, color: context.cTextSub))),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _ghost(context, LucideIcons.badgePercent, pos.disc > 0 ? 'الخصم: ${_n(pos.disc)}' : 'خصم', pos.items.isEmpty || pos.busy ? null : () => _discountDialog(context, ref))),
          const SizedBox(width: 8),
          Expanded(child: _ghost(context, LucideIcons.clock, pos.credit ? 'آجل: مدفوع ${_n(num.tryParse(pos.paid) ?? 0)}' : 'بيع آجل', pos.items.isEmpty || pos.busy ? null : () => _creditDialog(context, ref), on: pos.credit)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: SizedBox(
              height: 46,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy),
                onPressed: pos.items.isEmpty || pos.busy ? null : () => _issue(context, ref, user, printAfter: true),
                icon: const Icon(LucideIcons.printer, size: 18),
                label: Text(pos.editBase != null ? 'حفظ التعديل وطباعة' : 'إصدار وطباعة', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SizedBox(
              height: 46,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: DiwanColors.navy, foregroundColor: DiwanColors.gold),
                onPressed: pos.items.isEmpty || pos.busy ? null : () => _issue(context, ref, user, printAfter: false),
                child: pos.busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: DiwanColors.gold)) : Text(pos.editBase != null ? 'حفظ التعديل' : 'إصدار فقط', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _line(BuildContext c, String l, String v, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [Text(l, style: TextStyle(color: c.cTextSub, fontSize: 13)), const Spacer(), Text(v, style: TextStyle(fontSize: 14, color: color))]),
      );

  Widget _ghost(BuildContext c, IconData ic, String t, VoidCallback? f, {bool on = false}) => SizedBox(
        height: 42,
        child: OutlinedButton.icon(
          onPressed: f,
          icon: Icon(ic, size: 16),
          label: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis),
          style: OutlinedButton.styleFrom(side: BorderSide(color: on ? DiwanColors.gold : c.cBorder, width: on ? 1.5 : 1)),
        ),
      );

  // ---------- الخصم ----------
  Future<void> _discountDialog(BuildContext context, WidgetRef ref) async {
    final ctl = ref.read(posProvider.notifier);
    final eng = st.engine;
    final user = ref.read(sessionProvider).value;
    final showLim = (user?.isOwner ?? false) || (user?.can('scanDisc') ?? false);
    final costChip = (user?.isOwner ?? false) || (user?.can('posCost') ?? false);
    final amount = TextEditingController(text: pos.discount);
    final pct = TextEditingController();
    String billJ() => jsonEncode(ctl.billMap());
    final S = pos.sub.floor();
    final priceSnap = [for (final it in pos.items) it['price']];
    var roundIdx = -1;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(builder: (ctx, setS) {
          final cur = ref.read(posProvider);
          final d = cur.disc;
          final allow = cur.allow;
          final own = cur.limits['own'] == true, unknown = cur.limits['unknown'] == true;
          final over = d > 0 && d > allow && !(own && unknown);
          void apply(int v, {bool fromPct = false}) {
            ctl.setDiscount(v > 0 ? '$v' : '');
            if (!fromPct) pct.text = S > 0 && v > 0 ? '${(v / S * 1000).round() / 10}' : '';
            amount.text = v > 0 ? '$v' : '';
            setS(() {});
          }

          final elig = eng.m2Eligible(billJ());
          if (elig.isNotEmpty && !elig.contains(roundIdx)) roundIdx = elig.first;
          final needRound = elig.isNotEmpty && cur.total.round() % 1000 != 0;
          void stepPrice(int dv) {
            final it = ref.read(posProvider).items[roundIdx];
            final np = (_num(it['price'])) + dv / (_num(it['qty']) == 0 ? 1 : _num(it['qty']));
            if (np <= 0) return;
            ctl.setPrice(roundIdx, np);
            setS(() {});
          }

          Widget chip(String t, int v, {bool on = false, bool enabled = true}) => ChoiceChip(label: Text(t), selected: on, onSelected: enabled ? (_) => apply(v) : null);
          final chips = (cur.ev?['chips'] as Map?) ?? const {};
          return AlertDialog(
            backgroundColor: ctx.cSurface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text('الخصم', style: ruqaa(size: 20, color: ctx.cTitle)),
            content: SizedBox(
              width: 420,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [Text('المجموع', style: TextStyle(color: ctx.cTextSub)), const Spacer(), Text('${_n(S)} د.ع', style: const TextStyle(fontWeight: FontWeight.w700))]),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: pct,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      decoration: const InputDecoration(labelText: 'نسبة الخصم ٪', isDense: true),
                      onChanged: (v) => apply(eng.m2Disc(billJ(), 'pct', double.tryParse(v) ?? 0), fromPct: true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: amount,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'مبلغ الخصم (د.ع)', isDense: true),
                      onChanged: (v) {
                        ctl.setDiscount((int.tryParse(v) ?? 0) > 0 ? '${int.parse(v)}' : '');
                        final nd = ref.read(posProvider).disc;
                        pct.text = S > 0 && nd > 0 ? '${(nd / S * 1000).round() / 10}' : '';
                        setS(() {});
                      },
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final pc in [5, 10, 15, 20])
                    chip('$pc٪', _i(chips['$pc']), on: _i(chips['$pc']) > 0 && d == _i(chips['$pc']), enabled: _i(chips['$pc']) > 0 && (own || _i(chips['$pc']) <= allow)),
                  if (costChip) chip('سعر الكلفة', eng.m2Disc(billJ(), 'cost'), enabled: eng.m2Disc(billJ(), 'cost') > 0),
                  chip('بدون خصم', 0, on: d == 0),
                ]),
                if (showLim) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () => apply(eng.m2Disc(billJ(), 'max')),
                    child: Text(own && unknown ? 'أعلى خصم غير محسوب لبعض المواد (لا كلفة)' : 'أعلى خصم بدون خسارة: ${S > 0 ? (allow / S * 1000).floor() / 10 : 0}٪ (${_n(allow)} د.ع)'),
                  ),
                ],
                if (d > 0) ...[
                  const SizedBox(height: 10),
                  Row(children: [
                    Icon(over ? LucideIcons.triangleAlert : LucideIcons.circleCheck, size: 16, color: over ? DiwanColors.danger : DiwanColors.success),
                    const SizedBox(width: 6),
                    Text(over ? (own ? 'خسارة: الخصم أعلى من الحد الآمن' : 'يتجاوز الحد المسموح') : 'خصم آمن', style: TextStyle(color: over ? DiwanColors.danger : DiwanColors.success)),
                  ]),
                ],
                if (needRound) ...[
                  const Divider(height: 22),
                  Text('تسوية المجموع إلى ألف كاملة', style: TextStyle(fontWeight: FontWeight.w700, color: ctx.cTitle)),
                  const SizedBox(height: 6),
                  for (final i in elig)
                    InkWell(
                      onTap: () => setS(() => roundIdx = i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(children: [
                          Icon(roundIdx == i ? LucideIcons.circleDot : LucideIcons.circle, size: 18, color: roundIdx == i ? DiwanColors.gold : ctx.cTextSub),
                          const SizedBox(width: 8),
                          Expanded(child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text('${cur.items[i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))))),
                          Text(_n(_num(cur.items[i]['price'])), style: const TextStyle(fontWeight: FontWeight.w800)),
                        ]),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Row(children: [
                    for (final dv in [250, 500, 750]) ...[
                      Expanded(
                        child: Column(children: [
                          OutlinedButton(onPressed: () => stepPrice(dv), child: const Icon(LucideIcons.plus, size: 16)),
                          Text('$dv', style: const TextStyle(fontWeight: FontWeight.w700)),
                          OutlinedButton(onPressed: () => stepPrice(-dv), child: const Icon(LucideIcons.minus, size: 16)),
                        ]),
                      ),
                      if (dv != 750) const SizedBox(width: 8),
                    ],
                  ]),
                ],
                const SizedBox(height: 10),
                Row(children: [Text('الصافي', style: ruqaa(size: 17, color: ctx.cTitle)), const Spacer(), Text('${_n(cur.total)} د.ع', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))]),
              ]),
            ),
            actions: [
              TextButton(onPressed: () { ctl.setDiscount(''); for (var k = 0; k < priceSnap.length && k < ref.read(posProvider).items.length; k++) { ctl.setPrice(k, _num(priceSnap[k])); } Navigator.pop(ctx); }, child: Text('إلغاء الخصم والتسوية', style: TextStyle(color: ctx.cTextSub))),
              FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 44), backgroundColor: DiwanColors.navy), onPressed: () => Navigator.pop(ctx), child: const Text('تم')),
            ],
          );
        }),
      ),
    );
  }

  // ---------- البيع الآجل ----------
  Future<void> _creditDialog(BuildContext context, WidgetRef ref) async {
    final ctl = ref.read(posProvider.notifier);
    final paid = TextEditingController(text: pos.paid);
    var on = pos.credit;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(builder: (ctx, setS) {
          return AlertDialog(
            backgroundColor: ctx.cSurface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text('بيع آجل', style: ruqaa(size: 20, color: ctx.cTitle)),
            content: SizedBox(
              width: 380,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [const Expanded(child: Text('بيع آجل (دفع جزء من المبلغ)')), Switch(value: on, onChanged: (v) => setS(() => on = v))]),
                if (on) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: paid,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(labelText: 'المبلغ المدفوع (0 إن لم يُدفع شيء)', isDense: true),
                  ),
                  const SizedBox(height: 8),
                  Text('الصافي: ${_n(pos.total)} د.ع', style: TextStyle(color: ctx.cTextSub)),
                ],
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text('إلغاء', style: TextStyle(color: ctx.cTextSub))),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(96, 44), backgroundColor: DiwanColors.navy),
                onPressed: () {
                  final pd = (num.tryParse(paid.text) ?? 0).clamp(0, pos.total);
                  ctl.setCredit(on, '${pd.toInt()}');
                  Navigator.pop(ctx);
                },
                child: const Text('حفظ'),
              ),
            ],
          );
        }),
      ),
    );
  }

  // ---------- الإصدار ----------
  Future<void> _issue(BuildContext context, WidgetRef ref, UserProfile? user, {required bool printAfter}) async {
    final ctl = ref.read(posProvider.notifier);
    final cat = ref.read(catalogProvider.notifier);
    if (user == null) return;
    final cur = ref.read(posProvider);
    if ((cur.ev?['expired'] as List? ?? const []).isNotEmpty) {
      await showDiwanConfirm(context, title: 'دفعة منتهية الصلاحية', message: 'لا يمكن بيع دفعة منتهية:\n${(cur.ev!['expired'] as List).join('\n')}\nاحذف السطر أو غيّر الدفعة.', confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
      return;
    }
    final lim = cur.limits;
    final own = lim['own'] == true, unknown = lim['unknown'] == true;
    if (cur.disc > 0 && !user.isOwner && cur.disc > cur.allow) {
      onToast(cur.allow > 0 ? 'الخصم يتجاوز الحد المسموح' : 'لا يُسمح بخصم على هذه المواد');
      return;
    }
    if (cur.disc > 0 && own && !unknown && cur.disc > cur.allow) {
      final ok = await showDiwanConfirm(context,
          title: 'تحذير: بيع بخسارة',
          message: 'الخصم ${_n(cur.disc)} د.ع أعلى من الحد الآمن ${_n(cur.allow)} د.ع.\nستُباع الفاتورة بخسارة تقارب ${_n(cur.disc - cur.allow)} د.ع.',
          confirmLabel: 'متابعة البيع',
          danger: true);
      if (!ok || !context.mounted) return;
    }
    if (cur.editBase != null) return _saveEdit(context, ref, user, printAfter: printAfter);
    final short = cur.plan.where((p) => p['short'] == true).toList();
    final ok = await showDiwanConfirm(context,
        title: 'إصدار الفاتورة',
        message: 'المبلغ الكلي: ${_n(cur.total)} د.ع\nسيتم خصم الكميات من المخزن (${cur.plan.length} مادة).${short.isEmpty ? '' : '\n\nكميات غير كافية في المخزن:\n${short.map((p) => p['name']).join('\n')}\nستصبح الكمية صفراً.'}',
        confirmLabel: 'إصدار');
    if (!ok || !context.mounted) return;

    ctl.setBusy(true);
    final db = ref.read(dbProvider);
    try {
      final id = ctl.ensureId();
      final no = await _nextNo(db, user);
      final billJ = jsonEncode({...ctl.billMap(id: id, no: no), 'issuedAt': todayIso(), 'issuedTs': DateTime.now().toUtc().toIso8601String()});
      late Map<String, dynamic> issue;
      SaleOutcome out = SaleOutcome.committed;
      await DiwanBusy.instance.run(() async {
        issue = jsonDecode(st.engine.m2IssueJson(billJ)) as Map<String, dynamic>;
        out = await SaleService(ref.read(restProvider), user).issue(issue);
      });
      await _bumpSeq(db, no);
      final issued = Map<String, dynamic>.from(issue['bill'] as Map);
      ctl.clear(lastNo: no, lastBill: issued);
      if (kFixtureDir == null || kEmulator) {
        unawaited(cat.sync());
      }
      onToast(out == SaleOutcome.alreadyDone ? 'الفاتورة $no مسجّلة سابقاً (لم يُخصم شيء إضافي)' : 'صدرت الفاتورة $no');
      if (printAfter && context.mounted) await _printBill(context, ref, issued);
    } on SaleException catch (e) {
      await cat.reload(); // المحرك طبّق الخطة محلياً: أعده لحالة القاعدة
      ctl.refresh();
      if (context.mounted) await showDiwanConfirm(context, title: 'لم تصدر الفاتورة', message: e.message, confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
    } finally {
      ctl.setBusy(false);
    }
  }

  /// نبضة فتح الدرج إلى الطابعة الحرارية (الدرج موصول بها).
  Future<void> _openDrawer(BuildContext context) async {
    final s = await PrintSettings.load();
    final name = s.printer ?? WinPrinter.defaultPrinter();
    try {
      if (name == null) throw PrinterError('لم تُحدَّد طابعة. افتح إعدادات الطباعة واخترها.');
      WinPrinter.sendRaw(name, EscPos.drawerPulse(), docName: 'Drawer');
      onToast('أُرسلت إشارة فتح الدرج');
    } on PrinterError catch (e) {
      if (context.mounted) await showDiwanConfirm(context, title: 'تعذّر فتح الدرج', message: e.message, confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
    }
  }

  Future<void> _abortEdit(BuildContext context, WidgetRef ref) async {
    final ok = await showDiwanConfirm(context, title: 'التراجع عن التعديل؟', message: 'ستُهمل التغييرات وتبقى الفاتورة كما كانت.', confirmLabel: 'تراجع عن التعديل', cancelLabel: 'متابعة التعديل', danger: true);
    if (ok) await ref.read(posProvider.notifier).endEdit();
  }

  static dynamic _canon(dynamic v) {
    if (v is Map) return {for (final k in (v.keys.map((e) => '$e').toList()..sort())) k: _canon(v[k])};
    if (v is List) return [for (final e in v) _canon(e)];
    return v;
  }

  /// حفظ تعديل فاتورة صادرة: يتحقق من آخر نسخة في السحابة ثم commit واحد (فرق المخزون + حركة edit + السجل).
  Future<void> _saveEdit(BuildContext context, WidgetRef ref, UserProfile? user, {required bool printAfter}) async {
    final ctl = ref.read(posProvider.notifier);
    final cat = ref.read(catalogProvider.notifier);
    if (user == null) return;
    final cur = ref.read(posProvider);
    final base = cur.editBase!;
    final ok = await showDiwanConfirm(context, title: 'حفظ تعديل الفاتورة ${base['no']}؟', message: 'المبلغ الكلي: ${_n(cur.total)} د.ع\nسيُصحَّح المخزن بالفرق عن الفاتورة السابقة.', confirmLabel: 'حفظ التعديل');
    if (!ok || !context.mounted) return;
    ctl.setBusy(true);
    try {
      Map<String, dynamic> plain(Object? o) => jsonDecode(jsonEncode(o, toEncodable: (x) => x is DateTime ? x.toUtc().toIso8601String() : '$x')) as Map<String, dynamic>;
      late Map<String, dynamic> res;
      var stopped = '';
      await DiwanBusy.instance.run(() async {
        final fresh = await ref.read(restProvider).getDoc('pharmacy_invoices/${base['id']}');
        if (fresh == null) {
          stopped = 'الفاتورة غير موجودة في السحابة.';
          return;
        }
        final f = plain(fresh);
        if (f['cancelled'] == true) {
          stopped = 'الفاتورة ملغاة. لم يُحفظ تعديلك حتى لا تتكرر حركة المخزون.';
          return;
        }
        if (jsonEncode(_canon(f['deductedLines'] ?? const [])) != jsonEncode(_canon(base['deductedLines'] ?? const []))) {
          stopped = 'الفاتورة معدَّلة من جهاز آخر. لم يُحفظ تعديلك حتى لا تتكرر حركة المخزون؛ افتحها من جديد وأعد التعديل.';
          return;
        }
        await cat.sync();
        final eng = ref.read(catalogProvider).value!.engine;
        final nb = {...ctl.billMap(), 'deducted': f['deducted'], 'deductedLines': f['deductedLines']};
        res = jsonDecode(eng.m2EditJson(jsonEncode(f), jsonEncode(nb))) as Map<String, dynamic>;
        final short = (res['short'] as List? ?? const []);
        if (short.isNotEmpty && context.mounted) {
          final go = await showDiwanConfirm(context, title: 'كميات غير كافية', message: 'كميات غير كافية في المخزن:\n${short.join('\n')}\nستصبح الكمية صفراً.', confirmLabel: 'متابعة');
          if (!go) {
            stopped = '-';
            return;
          }
        }
        await SaleService(ref.read(restProvider), user).edit(res);
      });
      await cat.reload(); // المحرك طُبّق محلياً: أعده لحالة القاعدة ثم زامن
      if (stopped.isNotEmpty) {
        ctl.refresh();
        if (stopped != '-') {
          await ctl.endEdit();
          if (context.mounted) await showDiwanConfirm(context, title: 'لم يُحفظ التعديل', message: stopped, confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
        }
        return;
      }
      if (kFixtureDir == null || kEmulator) unawaited(cat.sync());
      final saved = Map<String, dynamic>.from(res['bill'] as Map);
      await ctl.endEdit(lastNo: '${saved['no']}', lastBill: saved);
      onToast('حُفظ تعديل الفاتورة ${saved['no']}');
      if (printAfter && context.mounted) await _printBill(context, ref, saved);
    } on SaleException catch (e) {
      await cat.reload();
      ctl.refresh();
      if (context.mounted) await showDiwanConfirm(context, title: 'لم يُحفظ التعديل', message: e.message, confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
    } finally {
      ctl.setBusy(false);
    }
  }

  Future<void> _printSettings(BuildContext context, WidgetRef ref) =>
      showPrintSettings(context, onTest: (s) async {
        final bill = {
          'id': 'test', 'no': 'INV-TEST-0000', 'date': todayIso(), 'issuedTs': DateTime.now().toUtc().toIso8601String(),
          'items': [{'name': 'Test item | 10 tab', 'qty': 2, 'price': 2500, 'unit': 'pack'}], 'discount': '', 'paid': '', 'notes': 'طباعة تجريبية',
        };
        final data = await receiptData(st.engine, ref.read(dbProvider), bill);
        if (!context.mounted) return;
        await outputInvoice(context, data, s);
      });

  /// إخراج فاتورة: طباعة (حرارية صامتة أو A4 حسب الإعدادات) أو PDF. فشل الطباعة لا يلغي الفاتورة.
  Future<void> _printBill(BuildContext context, WidgetRef ref, Map<String, dynamic> bill, {bool force = false, bool pdf = false}) async {
    final s = await PrintSettings.load();
    if (!context.mounted) return;
    try {
      if (!pdf && (s.mode == 'a4' ? s.a4Printer : s.printer) == null && WinPrinter.defaultPrinter() == null) {
        await _printSettings(context, ref);
        return;
      }
      final data = await receiptData(st.engine, ref.read(dbProvider), bill);
      if (!context.mounted) return;
      final msg = await outputInvoice(context, data, s, forcePdf: pdf);
      if (msg != null) onToast(msg);
    } on PrinterError catch (e) {
      if (context.mounted) await showDiwanConfirm(context, title: 'تعذّرت الطباعة', message: '${e.message}\nالفاتورة محفوظة. يمكنك إعادة الطباعة من زر «إعادة طباعة».', confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
    }
  }

  static const _alpha = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  Future<String> _prefix(LocalDb db, UserProfile u) async {
    var tag = await db.getKv('devTag');
    if (tag == null || !RegExp(r'^[A-Z2-9]{3}$').hasMatch(tag)) {
      final r = Random.secure();
      tag = String.fromCharCodes(List.generate(3, (_) => _alpha.codeUnitAt(r.nextInt(_alpha.length))));
      await db.setKv('devTag', tag);
    }
    final code = u.isOwner ? '1' : 'X${u.uid.substring(0, 2).toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), 'X')}';
    return 'INV-$code$tag-';
  }

  Future<String> _nextNo(LocalDb db, UserProfile u) async {
    final pre = await _prefix(db, u);
    final n = int.tryParse(await db.getKv('invSeq:$pre') ?? '') ?? 0;
    return '$pre${(n + 1).toString().padLeft(4, '0')}';
  }

  Future<void> _bumpSeq(LocalDb db, String no) async {
    final m = RegExp(r'^(.*?)(\d+)$').firstMatch(no);
    if (m == null) return;
    await db.setKv('invSeq:${m.group(1)}', '${int.parse(m.group(2)!)}');
  }
}

// ======================= سطر الفاتورة =======================

class _ItemCard extends ConsumerWidget {
  const _ItemCard({super.key, required this.i, required this.it, required this.st, required this.plan, required this.expired, required this.canCost});
  final int i;
  final Map<String, dynamic> it;
  final CatalogState st;
  final Map<String, dynamic>? plan;
  final bool expired, canCost;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctl = ref.read(posProvider.notifier);
    final pid = _i(it['pid']);
    final p = st.byId[pid];
    final unit = it['unit'] == 'part' ? 'part' : 'pack';
    final qty = (it['qty'] as num?) ?? 0, price = num.tryParse('${it['price']}') ?? 0;
    final hasRetail = _i(p?['subCount']) >= 2;
    final partLbl = (p?['subType'] ?? 'جزء').toString();
    final short = plan?['short'] == true;
    final lines = [for (final l in (plan?['lines'] as List? ?? const [])) (l as Map).cast<String, dynamic>()]..removeWhere((l) => _i(l['pid']) != pid);
    final auto = it['exp'] == null;
    final shown = auto ? (lines.isNotEmpty ? '${lines.first['exp'] ?? ''}' : '') : '${it['exp']}';
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(border: Border.all(color: short || expired ? DiwanColors.danger : context.cBorder), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text('${it['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))))),
          const SizedBox(width: 8),
          Text(_n(qty * price), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
          IconButton(
            tooltip: 'حذف السطر',
            visualDensity: VisualDensity.compact,
            icon: Icon(LucideIcons.x, size: 16, color: context.cTextSub),
            onPressed: () async {
              if (await showDiwanConfirm(context, title: 'حذف السطر', message: 'حذف هذا السطر من الفاتورة؟', confirmLabel: 'حذف', danger: true)) ctl.remove(i);
            },
          ),
        ]),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
         Expanded(child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          _batchChip(context, ctl, pid, shown, auto),
          if (hasRetail) _unitToggle(context, ctl, unit, partLbl),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () async {
              final v = await _askNum(context, 'سعر الوحدة (د.ع)', price);
              if (v != null && v >= 0) ctl.setPrice(i, v);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(border: Border.all(color: context.cBorder), borderRadius: BorderRadius.circular(8)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [Text('${_n(price)} للوحدة', style: const TextStyle(fontSize: 12)), const SizedBox(width: 4), Icon(LucideIcons.pencil, size: 12, color: context.cTextSub)]),
            ),
          ),
         ])),
         const SizedBox(width: 8),
          Row(mainAxisSize: MainAxisSize.min, children: [
            _sq(context, LucideIcons.plus, () => ctl.step(i, 1)),
            InkWell(
              onTap: () async {
                final v = await _askNum(context, 'الكمية', qty);
                if (v != null && v > 0) ctl.setQty(i, v);
              },
              child: Container(width: 46, alignment: Alignment.center, padding: const EdgeInsets.symmetric(vertical: 4), child: Text(_n(qty), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
            ),
            _sq(context, LucideIcons.minus, () => ctl.step(i, -1)),
          ]),
        ]),
        if (short || expired)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(expired ? 'دفعة منتهية الصلاحية' : 'المتوفر في المخزن أقل من المطلوب', style: const TextStyle(fontSize: 11, color: DiwanColors.danger)),
          ),
      ]),
    );
  }

  Widget _sq(BuildContext c, IconData ic, VoidCallback f) => SizedBox(
        width: 30,
        height: 30,
        child: OutlinedButton(onPressed: f, style: OutlinedButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(30, 30), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))), child: Icon(ic, size: 14)),
      );

  Widget _unitToggle(BuildContext c, PosController ctl, String unit, String partLbl) {
    Widget seg(String u, String t) {
      final on = unit == u;
      return InkWell(
        onTap: on ? null : () => ctl.setUnit(i, u),
        child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), color: on ? DiwanColors.navy : null, child: Text(t, style: TextStyle(fontSize: 12, color: on ? DiwanColors.gold : c.cText))),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: c.cBorder), borderRadius: BorderRadius.circular(8)), child: Row(mainAxisSize: MainAxisSize.min, children: [seg('pack', 'علبة'), seg('part', partLbl)])),
    );
  }

  Widget _batchChip(BuildContext context, PosController ctl, int pid, String shown, bool auto) {
    final batches = st.engine.batches(pid);
    final label = shown.isEmpty ? (batches.isEmpty ? 'بلا دفعات' : 'دفعة تلقائية') : 'دفعة $shown';
    return PopupMenuButton<int>(
      tooltip: 'اختيار الدفعة',
      enabled: batches.isNotEmpty,
      onSelected: (k) {
        if (k < 0) {
          ctl.setBatch(i);
        } else {
          final b = batches[k];
          ctl.setBatch(i, exp: '${b['e'] ?? ''}', pr: b['pr'] as num?);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(value: -1, child: Text('تلقائي (الأقرب نفاذاً)${auto ? '  ✓' : ''}')),
        for (var k = 0; k < batches.length; k++)
          PopupMenuItem(value: k, child: Text('${(batches[k]['e'] ?? '').toString().isEmpty ? 'بلا تاريخ' : batches[k]['e']} — ${_i(batches[k]['q'])}${_i(batches[k]['l']) > 0 ? ' + ${_i(batches[k]['l'])}' : ''}')),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: auto ? context.cBorder.withValues(alpha: 0.4) : DiwanColors.goldSoft, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: TextStyle(fontSize: 12, color: auto ? context.cTextSub : DiwanColors.goldDark)),
          const SizedBox(width: 4),
          Icon(LucideIcons.chevronDown, size: 12, color: context.cTextSub),
        ]),
      ),
    );
  }

  Future<num?> _askNum(BuildContext context, String title, num init) async {
    final c = TextEditingController(text: init == init.roundToDouble() ? '${init.toInt()}' : '$init');
    final r = await showDialog<num>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: ctx.cSurface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(title, style: ruqaa(size: 18, color: ctx.cTitle)),
          content: SizedBox(
            width: 280,
            child: TextField(
              controller: c,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              onSubmitted: (v) => Navigator.pop(ctx, num.tryParse(v)),
              decoration: const InputDecoration(isDense: true),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text('إلغاء', style: TextStyle(color: ctx.cTextSub))),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 44), backgroundColor: DiwanColors.navy), onPressed: () => Navigator.pop(ctx, num.tryParse(c.text)), child: const Text('تم')),
          ],
        ),
      ),
    );
    return r;
  }
}
