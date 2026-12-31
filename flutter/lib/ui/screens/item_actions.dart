// The windows the item's sheet opens (catalog.js): the count of packs and
// parts (openCountDialog), the merge with another item (catMergeStart,
// catMergeConfirm), the picture (sheetImgTap), and the delete (data.js
// deleteItem).
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/services.dart';

import '../../core/barcode.dart';
import '../../core/display.dart';
import '../../core/js.dart';
import '../../data/image_upload.dart';
import '../../core/stock.dart';
import '../app_state.dart';
import '../stock_changes.dart';
import '../theme.dart' show navy;
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/tools.dart';
import '../widgets/common.dart';
import 'purchase_return_new.dart' show bidiDir;

const _mute = Color(0xFF5B6B82);
const _field = Color(0xFF718096);

/// What the app does not do yet: said plainly, nothing is changed.

// ---------------------------------------------------------------------------
// «تعديل العدد»

/// catalog.js openCountDialog: whole packs, and for an item sold in parts its
/// open parts and their total (a full page); saved as one difference.
Future<void> openCountDialog(BuildContext context, Json p) async {
  final s = AppScope.read(context);
  if (!s.canEditStock) return webToast(context, 'لا تملك صلاحية تعديل المخزون من هذا الهاتف', kind: SheetKind.warning);
  final retail = hasRetail(p);
  final q0 = intOf(p['qty']), l0 = intOf(p['loose']);
  final got = retail
      ? await Navigator.push<({int q, int l})>(context, PageRouteBuilder(opaque: true, pageBuilder: (c, _, _) => _CountPage(p: p, actions: headerTools(c))))
      : await showGeneralDialog<({int q, int l})>(
          context: context,
          barrierDismissible: true,
          barrierLabel: 'إغلاق',
          barrierColor: const Color(0x66000000),
          transitionDuration: const Duration(milliseconds: 150),
          pageBuilder: (c, _, _) => _CountDialog(p: p),
        );
  if (got == null || !context.mounted) return;
  final nq = got.q, nl = retail ? got.l : l0;
  if (nq == q0 && nl == l0) return;
  try {
    await s.saveStock(pid: intOf(p['id']), type: 'quick', body: {'dq': nq - q0, 'dl': nl - l0, 'win': true});
    if (context.mounted) webToast(context, 'تم تعديل العدد', kind: SheetKind.info);
  } on StockRefused catch (e) {
    if (context.mounted) webAlert(context, e.title, text: e.message);
  }
}

InputDecoration _deco() => InputDecoration(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _field)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: wNavy, width: 1.5)),
    );

Widget _box(TextEditingController c, Key key, {ValueChanged<String>? onChanged}) => SizedBox(
      height: 48,
      child: TextField(
        key: key,
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.left,
        textAlignVertical: TextAlignVertical.center,
        expands: true,
        maxLines: null,
        style: css(16, FontWeight.w400, wNavy),
        decoration: _deco(),
        onTap: () => c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length),
        onChanged: onChanged,
      ),
    );

Widget _qf(String label, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(label, style: css(12.48, FontWeight.w800, wSec, 21.8)),
      const SizedBox(height: 5),
      field,
    ]);

Widget _name(Json p) => Container(
      height: 41.2,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: AlignmentDirectional.centerStart,
      decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
      child: Text(str(p['name']), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: css(14.4, FontWeight.w700, wSub, 25.2)),
    );

/// The centred window of an item without parts.
class _CountDialog extends StatefulWidget {
  const _CountDialog({required this.p});
  final Json p;
  @override
  State<_CountDialog> createState() => _CountDialogState();
}

class _CountDialogState extends State<_CountDialog> {
  late final _q = TextEditingController(text: '${intOf(widget.p['qty'])}');

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => webDialogFrame(
        context,
        Column(key: const Key('count-dialog'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            decoration: const BoxDecoration(color: wNavy, border: Border(bottom: BorderSide(color: wNavy, width: 3))),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xD9F4B73F), width: 1.5))),
              child: CustomPaint(
                painter: const WebOrnament(),
                child: Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 19.8), child: Text('تعديل العدد', style: cssRuqaa(19.2, Colors.white, 28.4))),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _name(widget.p),
              const SizedBox(height: 12),
              _qf('علب كاملة', _box(_q, const Key('ct-box'))),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(child: webDialogButton('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context), key: const Key('ct-cancel'))),
                const SizedBox(width: 8),
                Expanded(child: webDialogButton('حفظ', wPop, Colors.white, () => Navigator.pop(context, (q: int.tryParse(_q.text) ?? 0, l: 0)), key: const Key('ct-save'))),
              ]),
            ]),
          ),
          const SizedBox(height: 14),
        ]),
      );
}

/// The full page of an item sold in parts: packs, open parts, and the total in
/// parts (typing it moves the packs and parts).
class _CountPage extends StatefulWidget {
  const _CountPage({required this.p, required this.actions});
  final Json p;
  final List<Widget> actions;
  @override
  State<_CountPage> createState() => _CountPageState();
}

class _CountPageState extends State<_CountPage> {
  late final int sc = subCountOf(widget.p);
  late final String ty = subTypeOf(widget.p).isEmpty ? 'جزء' : subTypeOf(widget.p);
  late final _q = TextEditingController(text: '${intOf(widget.p['qty'])}');
  late final _l = TextEditingController(text: '${intOf(widget.p['loose'])}');
  late final _t = TextEditingController(text: '${intOf(widget.p['qty']) * sc + intOf(widget.p['loose'])}');

  @override
  void dispose() {
    for (final c in [_q, _l, _t]) {
      c.dispose();
    }
    super.dispose();
  }

  int _n(TextEditingController c) => int.tryParse(c.text) ?? 0;

  void _fromParts(String _) => setState(() => _t.text = '${_n(_q) * sc + _n(_l)}');

  void _fromTotal(String _) => setState(() {
        final t = _n(_t);
        _q.text = '${t ~/ sc}';
        _l.text = '${t % sc}';
      });

  void _save() {
    // the open parts always stay under a pack
    final t = _n(_q) * sc + _n(_l);
    Navigator.pop(context, (q: t ~/ sc, l: t % sc));
  }

  @override
  Widget build(BuildContext context) {
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, Key key) =>
        Expanded(child: Box(key: key, height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    return Scaffold(
      key: const Key('count-page'),
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: 'تعديل العدد', titleTop: 57.5, actions: widget.actions, onClose: () => Navigator.pop(context)),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _name(widget.p),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: _qf('علب كاملة', _box(_q, const Key('ct-box'), onChanged: _fromParts))),
                const SizedBox(width: 10),
                Expanded(child: _qf('$ty مفتوحة', _box(_l, const Key('ct-part'), onChanged: _fromParts))),
              ]),
              const SizedBox(height: 12),
              _qf('المجموع بالأجزاء (العبوة = \u2068$sc $ty\u2069) — عدّله فتتحول العلب والأجزاء تلقائياً', _box(_t, const Key('ct-total'), onChanged: _fromTotal)),
              const SizedBox(height: 8),
              Text('= ${_n(_q)} عبوة + ${_n(_l)} $ty', key: const Key('ct-note'), style: css(12, FontWeight.w600, wSec, 19.2)),
            ]),
          ),
        ),
        Container(
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
          padding: EdgeInsets.fromLTRB(14, 11, 14, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            action('حفظ', wPop, Colors.white, _save, const Key('ct-save')),
            const SizedBox(width: 8),
            action('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context), const Key('ct-cancel')),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// «حذف الصنف»

/// data.js deleteItem: asked first; the item goes to the trash for 30 days.
Future<void> deleteItem(BuildContext context, Json p) async {
  final ok = await webSheet(context,
      kind: SheetKind.danger,
      symbol: 'lu_circle_x',
      title: 'هل أنت متأكد؟',
      text: 'سينتقل الصنف إلى «سلة المحذوفات» ويمكنك استعادته خلال 30 يوماً.',
      confirm: 'نعم، احذف!',
      cancel: 'إلغاء');
  if (ok != 'ok' || !context.mounted) return;
  final s = AppScope.read(context);
  final nav = Navigator.of(context);
  try {
    await s.busy(() => s.deleteItem(intOf(p['id'])));
  } on StockRefused catch (e) {
    if (context.mounted) webAlert(context, e.title == 'لم يُحفظ التعديل' ? 'لم يُحذف الصنف' : e.title, text: e.message);
    return;
  }
  // the web closes the sheet and says so (the toast is the screen's, not the sheet's)
  if (context.mounted) webToast(context, 'تم الحذف بنجاح', kind: SheetKind.info);
  if (nav.mounted) nav.pop();
}

// ---------------------------------------------------------------------------
// «ضم لمادة أخرى»

/// catalog.js catMergeStart: search for the item to merge into, then confirm.
Future<void> mergeStart(BuildContext context, Json src) async {
  final dst = await showGeneralDialog<Json>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'إغلاق',
    barrierColor: const Color(0x66000000),
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (c, _, _) => _MergePick(src: src),
  );
  if (dst == null || !context.mounted) return;
  await mergeConfirm(context, src, dst);
}

/// catMergeConfirm: what is deleted, what stays, and which name is kept.
Future<void> mergeConfirm(BuildContext context, Json s, Json d) async {
  final app = AppScope.read(context);
  final refs = [
    for (final r in app.purchases.data?.purchases ?? const <Json>[]) r,
    for (final e in app.purchases.data?.ledger ?? const <Json>[]) e,
    ...app.invoices.list,
  ].where((r) => (r['items'] is List ? r['items'] as List : const []).any((l) => l is Map && intOf(l['pid']) == intOf(s['id']))).length;
  var keep = 'dst';
  final ok = await webSheet(
    context,
    kind: SheetKind.warning,
    title: 'تأكيد الضم',
    body: StatefulBuilder(
      builder: (c, set) {
        Widget info(String small, Json p) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(small, textAlign: TextAlign.right, textDirection: TextDirection.ltr, style: css(12.48, FontWeight.w600, _mute, 21.2)),
                const SizedBox(height: 25.2),
                Text(str(p['name']), textAlign: TextAlign.right, textDirection: TextDirection.ltr, style: css(14.4, FontWeight.w700, wSub, 25.2)),
                Text('الكمية ${stockLabel(p)}', textAlign: TextAlign.right, style: css(14.4, FontWeight.w400, wSub, 25.2)),
              ]),
            );
        Widget radio(String v, Json p) => GestureDetector(
              key: Key('keep-$v'),
              behavior: HitTestBehavior.opaque,
              onTap: () => set(() => keep = v),
              child: SizedBox(
                height: 44,
                child: Row(children: [
                  // Chrome's own radio: 13px
                  Container(
                    key: Key('keep-$v-dot'),
                    width: 13,
                    height: 13,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: keep == v ? const Color(0xFF0075FF) : Colors.white, border: Border.all(color: keep == v ? const Color(0xFF0075FF) : const Color(0xFF767676))),
                    child: keep == v ? Center(child: Container(width: 5, height: 5, decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white))) : null,
                  ),
                  const SizedBox(width: 8),
                  Flexible(child: Text(str(p['name']), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: css(12.8, FontWeight.w800, wSec, 22.4))),
                ]),
              ),
            );
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          info('تُحذف:', s),
          const SizedBox(height: 12),
          info('وتبقى (تستلم الكمية والباركودات):', d),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('الاسم الذي يُحفظ في المخزن:', style: css(12.48, FontWeight.w600, _mute, 21.2)),
              radio('dst', d),
              radio('src', s),
            ]),
          ),
          const SizedBox(height: 12),
          Text('ينتقل إلى المادة الباقية: الكمية، الباركودات، تواريخ الانتهاء، وسجلاتها ($refs سجل وارد/مردود/فاتورة). تُحفظ المادة المحذوفة في سلة المحذوفات 30 يوماً.',
              style: css(12.48, FontWeight.w600, _mute, 21.2)),
        ]);
      },
    ),
    confirm: 'نعم، ضمّ',
    cancel: 'إلغاء',
  );
  if (ok != 'ok' || !context.mounted) return;
  // «src»: the name kept is the other's, so the other is merged into this one
  final gone = keep == 'src' ? d : s, stays = keep == 'src' ? s : d;
  final nav = Navigator.of(context);
  try {
    await app.busy(() => app.mergeItems(intOf(gone['id']), intOf(stays['id'])));
  } on StockRefused catch (e) {
    if (context.mounted) webAlert(context, 'تعذر إكمال الضم', text: e.message);
    return;
  }
  // the sheet of the item merged away closes (catMerge closeSheet)
  final now = app.product(jsStr(stays['id']));
  if (context.mounted) {
    if (intOf(gone['id']) == intOf(s['id']) && nav.mounted) nav.pop();
    await webAlert(nav.context, 'تم الضم', text: 'صارت الكمية في «${str(stays['name'])}»: ${stockLabel(now ?? stays)}', success: true);
  }
}

class _MergePick extends StatefulWidget {
  const _MergePick({required this.src});
  final Json src;
  @override
  State<_MergePick> createState() => _MergePickState();
}

class _MergePickState extends State<_MergePick> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final src = intOf(widget.src['id']);
    final q = _q.text.trim();
    final list = q.isEmpty ? const <Json>[] : s.search(q, archived: true, where: (p) => intOf(p['id']) != src).take(8).toList();
    final hint = Padding(
      padding: const EdgeInsets.fromLTRB(10, 22, 10, 22),
      child: Text(q.isEmpty ? 'ابحث عن المادة المطابقة. ستنتقل كمية وسجلات هذه المادة إليها ثم تُحذف هذه.' : 'لا توجد نتائج',
          textAlign: TextAlign.center, style: css(13.6, FontWeight.w400, _mute, 24.5)),
    );
    final w = MediaQuery.sizeOf(context).width;
    return Center(
      child: Container(
        key: const Key('merge-pick'),
        width: w * .94 > 480 ? 480 : w * .94,
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .9),
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 0),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
        child: Material(
          type: MaterialType.transparency,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 10),
              child: Text('ضم «${str(widget.src['name'])}» إلى مادة أخرى', textAlign: TextAlign.center, style: css(16.8, FontWeight.w800, wPop, 25.2)),
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28.8, 18, 28.8, 5.4),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFDBE3EF), width: 1.5)),
                    child: Row(children: [
                      const SizedBox(width: 24.5, child: WebIc('lu_search', size: 21.6, color: Color(0xFF545454))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SizedBox(
                        height: 19,
                        child: TextField(
                          key: const Key('merge-search'),
                          controller: _q,
                          autofocus: true,
                          // the typed name in its own direction (the web input's dir=auto)
                          textDirection: bidiDir(_q.text),
                          style: css(16, FontWeight.w400, const Color(0xFF545454)),
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                            border: InputBorder.none,
                            hintText: 'اكتب اسم المادة التي تريد الضم إليها...',
                            hintStyle: css(16, FontWeight.w400, const Color(0xFF757575)),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    // .bcp-res: max-height 48vh, scrolled inside
                    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .48),
                    child: list.isEmpty
                        ? Padding(padding: const EdgeInsets.all(2), child: hint)
                        : ListView.separated(
                            shrinkWrap: true,
                            padding: const EdgeInsets.all(2),
                            itemCount: list.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (c, i) => _BcpRow(list[i], onTap: () => Navigator.pop(context, list[i])),
                          ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 25),
            Center(
              child: Box(
                key: const Key('merge-cancel'),
                alignment: null,
                padding: const EdgeInsets.symmetric(horizontal: 17.5, vertical: 7.5),
                radius: 4,
                onTap: () => Navigator.pop(context),
                child: Text('إلغاء', style: css(16, FontWeight.w700, _mute, 24)),
              ),
            ),
            const SizedBox(height: 19),
          ]),
        ),
      ),
    );
  }
}

/// data.js bcpRowHtml, with «ضم» in place of «ربط».
class _BcpRow extends StatelessWidget {
  const _BcpRow(this.p, {required this.onTap});
  final Json p;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final n = barcodesOf(p).length, inS = isInStock(p);
    final meta = [str(p['brand']), fixMetaOrder(p['meta'])].where((x) => x.isNotEmpty).join(' · ');
    Widget tag(String t, Color bg, Color fg) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style: css(12, FontWeight.w700, fg, 14)),
        );
    return Box(
      key: Key('merge-row-${p['id']}'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      color: Colors.white,
      radius: 16,
      border: const Color(0xFFE5EAF2),
      onTap: onTap,
      child: Row(children: [
        Container(
          width: 56,
          height: 56,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE2E8F0))),
          child: str(p['img']).isNotEmpty ? ProductImage(p['img'], placeholder: 26.9) : const Center(child: WebIc('lu_pill', size: 26.9, color: Color(0xFF545454))),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(str(p['name']), textAlign: TextAlign.right, textDirection: TextDirection.ltr, style: css(14.4, FontWeight.w700, wNavy, 19.4)),
            const SizedBox(height: 3),
            Text(meta, textAlign: TextAlign.right, textDirection: TextDirection.ltr, style: css(12, FontWeight.w400, _mute, 14)),
            const SizedBox(height: 5),
            Wrap(spacing: 6, runSpacing: 6, children: [
              inS ? tag('متوفر ${stockLabel(p)}', wOkSoft, wGreen) : tag('غير متوفر', wRedSoft, wRed),
              tag(n == 0 ? 'بدون باركود' : '$n ${n == 1 ? 'باركود' : 'باركودات'}', const Color(0xFFF1F5F9), wSec),
            ]),
          ]),
        ),
        const SizedBox(width: 12),
        Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: wNavy, borderRadius: BorderRadius.circular(999)),
          child: Text('ضم', style: css(12.48, FontWeight.w800, Colors.white, 14)),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// the picture

/// catalog.js sheetImgTap: a picture is shown, none asks where to take one from.
Future<void> sheetImgTap(BuildContext context, Json p) async {
  if (str(p['img']).trim().isNotEmpty) return zoomImage(context, p);
  await sheetImgPick(context, p);
}

/// catalog.js sheetImgPick: from the phone, or found on the internet first.
Future<void> sheetImgPick(BuildContext context, Json p) async {
  final r = await webSheet(context,
      kind: SheetKind.question, icon: false, title: 'صورة المادة', text: str(p['name']), confirm: 'اختيار من الجهاز', deny: 'بحث عن صورة في الإنترنت', cancel: 'إلغاء');
  if (r == null || !context.mounted) return;
  if (r == 'deny') {
    // the web opens the image search itself; here it is the phone's browser
    final go = await webSheet(context,
        kind: SheetKind.info,
        title: 'بعد حفظ الصورة',
        text: 'ابحث عن صورة «${str(p['name'])}» في متصفح الهاتف، واضغط مطولاً على الصورة واختر «تنزيل الصورة»، ثم ارجع هنا واضغط «اختيار الصورة».',
        confirm: 'اختيار الصورة',
        cancel: 'إلغاء');
    if (go != 'ok' || !context.mounted) return;
  }
  await _imgFile(context, p);
}

const _keyName = 'diwan_gh_token';

/// catalog.js quickImgUpload: the key once on this phone, the picture made
/// small (600 px, JPEG), sent to the web's picture folder, then the item's
/// address saved. Needs a connection.
Future<void> _imgFile(BuildContext context, Json p) async {
  final s = AppScope.read(context);
  if (!s.canEditStock) return webToast(context, 'لا تملك صلاحية تعديل المخزون من هذا الهاتف', kind: SheetKind.warning);
  var key = await s.db.getDevice(_keyName) ?? '';
  if (!context.mounted) return;
  if (key.isEmpty) {
    final typed = await webInput(context,
        title: 'مفتاح GitHub (لأول مرة فقط)',
        text: const TextSpan(text: 'الصق المفتاح (يبدأ بـ ghp_) لحفظه في جهازك ورفع الصور:'),
        hint: 'ghp_...',
        number: false,
        dir: TextDirection.ltr,
        confirm: 'حفظ',
        check: (v) => imageKeyLooksRight(v) ? null : 'المفتاح غير صحيح');
    if (typed == null || !context.mounted) return;
    key = typed.trim();
    await s.db.setDevice(_keyName, key);
  }
  final XFile? f;
  try {
    f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 600, maxHeight: 600, imageQuality: 82);
  } catch (_) {
    if (context.mounted) webAlert(context, 'تعذر فتح الصور', text: 'اسمح للتطبيق بالوصول إلى الصور ثم أعد المحاولة.');
    return;
  }
  if (f == null || !context.mounted) return;
  final bytes = await f.readAsBytes();
  if (!context.mounted) return;
  final had = str(p['img']).trim().isNotEmpty;
  String? problem;
  var title = 'تعذر رفع الصورة';
  await s.busy(() async {
    try {
      final url = await uploadImage(key: key, path: imagePath(s.outbox.serverNow), jpeg: bytes);
      await s.images?.put(url, bytes);
      await s.saveStock(pid: intOf(p['id']), type: 'edit', body: {'edit': {'img': url}});
    } on ImageKeyRefused {
      await s.db.setDevice(_keyName, '');
      problem = 'مفتاح GitHub غير صالح، أعد إدخاله عند رفع صورة جديدة';
    } on ImageUploadFailed catch (e) {
      problem = e.offline ? 'رفع الصورة يحتاج اتصالاً بالإنترنت' : 'لم يقبل GitHub الصورة، أعد المحاولة';
    } on StockRefused catch (e) {
      title = 'لم يُحفظ رابط الصورة';
      problem = e.message;
    }
  });
  if (!context.mounted) return;
  if (problem != null) return webAlert(context, title, text: problem);
  webToast(context, had ? 'تم تبديل الصورة' : 'تمت إضافة الصورة', kind: SheetKind.info);
}

/// catalog.js sheetImgDelete: the item's picture taken off, after a question.
Future<void> sheetImgDelete(BuildContext context, Json p) async {
  final s = AppScope.read(context);
  final ok = await webSheet(context,
      kind: SheetKind.danger, title: 'حذف صورة المادة؟', text: 'ستُزال الصورة من «${str(p['name'])}» ويمكنك إضافة غيرها لاحقاً.', confirm: 'نعم، احذف', cancel: 'إلغاء');
  if (ok != 'ok' || !context.mounted) return;
  try {
    await s.busy(() => s.saveStock(pid: intOf(p['id']), type: 'edit', body: {'edit': {'img': ''}}));
  } on StockRefused catch (e) {
    if (context.mounted) webAlert(context, 'تعذر حذف الصورة', text: e.message);
  }
}

/// The picture, large; for whoever edits the stock, the web's bar under it:
/// «تبديل الصورة», «حذف الصورة», «إغلاق».
Future<void> zoomImage(BuildContext context, Json p) {
  final editor = AppScope.read(context).canEditStock;
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'إغلاق',
    barrierColor: const Color(0xE60A1428),
    pageBuilder: (c, _, _) => GestureDetector(
      onTap: () => Navigator.pop(c),
      child: SafeArea(minimum: const EdgeInsets.symmetric(vertical: 24), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Flexible(child: InteractiveViewer(child: ProductImage(p['img'], placeholder: 90))),
        if (editor) ...[
          const SizedBox(height: 14),
          GestureDetector(
            onTap: () {},
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
              Box(key: const Key('zoom-swap'), height: 48, radius: 12, color: const Color(0xFFF5A623), padding: const EdgeInsets.symmetric(horizontal: 14), onTap: () {
                Navigator.pop(c);
                sheetImgPick(context, p);
              }, child: Row(mainAxisSize: MainAxisSize.min, children: [const WebIc('lu_refresh_cw', size: 17, color: navy), const SizedBox(width: 6), Text('تبديل الصورة', style: css(15.2, FontWeight.w800, navy, 22.8))])),
              const SizedBox(width: 10),
              Box(key: const Key('zoom-del'), height: 48, radius: 12, color: const Color(0xFFB91C1C), padding: const EdgeInsets.symmetric(horizontal: 14), onTap: () {
                Navigator.pop(c);
                sheetImgDelete(context, p);
              }, child: Row(mainAxisSize: MainAxisSize.min, children: [const WebIc('lu_trash', size: 17, color: Colors.white), const SizedBox(width: 6), Text('حذف الصورة', style: css(15.2, FontWeight.w800, Colors.white, 22.8))])),
              const SizedBox(width: 10),
              Box(height: 48, radius: 12, color: Colors.white.withValues(alpha: .18), padding: const EdgeInsets.symmetric(horizontal: 14), onTap: () => Navigator.pop(c), child: Text('إغلاق', style: css(15.2, FontWeight.w800, Colors.white, 22.8))),
            ]))),
          ),
        ],
      ])),
    ),
  );
}

/// purchase.js puLastExpiry: the last receipt's expiry ([exp], or the month
/// typed when the receipt has none) onto the item's dates.
Future<void> lastExpiry(BuildContext context, Json p, String exp) async {
  final s = AppScope.read(context);
  if (!s.can('stockEdit') && !s.isOwner) return;
  if (exp.isNotEmpty && getProductExpiryDates(p).contains(exp)) return webToast(context, 'تاريخ النفاذ $exp مضاف أصلاً', kind: SheetKind.info);
  var e = exp;
  if (e.isEmpty) {
    final typed = await webInput(context,
        title: 'تاريخ نفاذ آخر وارد',
        text: TextSpan(text: str(p['name'])),
        label: 'الشهر والسنة',
        hint: '2027-06',
        number: false,
        dir: TextDirection.ltr,
        confirm: 'إضافة',
        check: (v) => RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(v.trim()) ? null : 'اختر الشهر');
    if (typed == null || !context.mounted) return;
    e = typed.trim();
  }
  try {
    await s.busy(() => s.saveStock(pid: intOf(p['id']), type: 'date', body: {'date': e}));
  } on StockRefused catch (x) {
    if (context.mounted) webAlert(context, x.title, text: x.message);
    return;
  }
  if (context.mounted) webToast(context, 'أُضيف تاريخ النفاذ $e', kind: SheetKind.info);
}
