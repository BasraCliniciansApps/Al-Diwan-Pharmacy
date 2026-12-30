// The incoming section's «الفواتير» tab: a copy of the web's #puPane-log
// (purchase.js renderPuLog, puCardHtml, puOpen and their dialogs). The tabs of
// the section are at the bottom of the phone (Saad, 29/12); the rest is the web's.
import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/list_pay.dart' show owingLists, maxPayLists;
import '../../data/list_pay.dart' show ListSent;
import '../../core/purchases.dart';
import '../../core/purchase_entry.dart' show draftItems;
import '../app_state.dart';
import '../list_edits.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/header.dart' show WebOrnament;
import '../web/overlays.dart';
import 'list_pay_form.dart' show showListPayOutcome;
import 'purchase_return_new.dart' show showReturnNew;

const _ink = Color(0xFF111111), _mute = Color(0xFF5B6B82), _line = Color(0xFFCBD5E1), _navy = Color(0xFF0F1C38);
const _payGold = Color(0xFFF4B73F);
const _gold = Color(0xFFF9A825), _red = Color(0xFFB91C1C), _green = Color(0xFF16A34A);

/// fmtDateDMY: 20/12/2026.
String dmy(Object? iso) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(str(iso));
  return m == null ? str(iso) : '${m.group(3)}/${m.group(2)}/${m.group(1)}';
}

/// puSeqCmp: by the list's number in its month, then as entered.
int puSeqCmp(Json a, Json b) {
  // parseInt(seq) || 1e9: none, or 0, goes last
  int seq(Json r) {
    final n = int.tryParse(str(r['seq'])) ?? 0;
    return n == 0 ? 1000000000 : n;
  }
  final c = seq(a) - seq(b);
  if (c != 0) return c.sign;
  String at(Json r) => str(r['createdTs']).isNotEmpty ? str(r['createdTs']) : str(r['date']);
  return at(a).compareTo(at(b));
}

/// puMonthRecs: the month's numbered lists (not cash, not bonus only).
List<Json> puMonthRecs(PurData d, String m) => [for (final r in d.purchases) if (!puIsBonusOnly(r) && !truthy(r['cash']) && puMonthOf(r) == m) r];

/// puNextSeq.
int puNextSeq(PurData d, String m, [String? except]) =>
    puMonthRecs(d, m).where((r) => jsStr(r['id']) != except).fold(0, (a, r) => (int.tryParse(str(r['seq'])) ?? 0) > a ? int.parse(str(r['seq'])) : a) + 1;

class PurchaseLog extends StatefulWidget {
  const PurchaseLog({super.key, this.onEdit});

  /// «تعديل الفاتورة»: the draft to edit is written, «وارد جديد» opens it.
  final VoidCallback? onEdit;
  @override
  State<PurchaseLog> createState() => _PurchaseLogState();
}

class _PurchaseLogState extends State<PurchaseLog> {
  /// «المستحقات»: told when a payment starts and ends.
  /// A payment is on its way: Back waits, and no second one starts.
  bool _sending = false;

  final _q = TextEditingController();
  String? _month;
  bool _selMode = false;
  final _sel = <String>{};

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  // ---- renderPuLog ----

  List<String> _months(PurData d) => {for (final r in d.purchases) if (!puIsBonusOnly(r)) puMonthOf(r)}.where((m) => m.isNotEmpty).toList()..sort((a, b) => b.compareTo(a));

  List<Json> _shown(PurData d, String m) {
    final q = puKey(_q.text);
    final arr = [
      for (final r in d.purchases)
        if (!puIsBonusOnly(r) &&
            (m.isEmpty || puMonthOf(r) == m) &&
            (q.isEmpty || puKey(r['supplier']).contains(q) || puKey(r['no']).contains(q) || puLines(r).any((l) => puKey(l['name']).contains(q))))
          r
    ];
    if (m.isNotEmpty) {
      arr.sort(puSeqCmp);
    } else {
      arr.sort((a, b) {
        final c = puMonthOf(b).compareTo(puMonthOf(a));
        return c != 0 ? c : puSeqCmp(a, b);
      });
    }
    return arr;
  }

  Future<void> _pickMonth(PurData d, List<String> months, String m) async {
    final options = [('', 'كل الأشهر'), for (final x in months) (x, '$x (${puMonthRecs(d, x).length})')];
    final v = await showModalBottomSheet<(String,)>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .7),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 8), children: [
            for (final (k, label) in options)
              InkWell(
                key: Key('lg-month-$k'),
                onTap: () => Navigator.pop(c, (k,)),
                child: Container(
                  height: 48,
                  alignment: AlignmentDirectional.centerStart,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  color: k == m ? const Color(0xFFEEF2F8) : null,
                  child: Text(label, style: css(16, FontWeight.w400, Colors.black, 24)),
                ),
              ),
          ]),
        ),
      ),
    );
    if (v != null && mounted) setState(() => _month = v.$1);
  }

  // ---- pieces ----

  static const _lift = Color(0x140F1C38);

  /// A gold «تسديد» of «المستحقات»: as wide as its words and its padding.
  Widget _payBtn(String label, {required Key key, VoidCallback? onTap}) => IntrinsicWidth(
        child: Box(
          key: key,
          height: 48,
          color: _payGold,
          radius: 12,
          border: _payGold,
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(label, maxLines: 1, style: css(13.6, FontWeight.w800, _navy, 20.4)),
        ),
      );

  Widget _btn(String label, {String? icon, Key? key, VoidCallback? onTap, double height = 44, double? width, double size = 13.6, Color bg = Colors.white, Color fg = _navy, Color border = _line, bool enabled = true, double pad = 6}) => Opacity(
        opacity: enabled ? 1 : .45,
        child: Box(
          key: key,
          height: height,
          width: width,
          color: bg,
          radius: 12,
          border: border,
          onTap: enabled ? onTap : null,
          padding: EdgeInsets.symmetric(horizontal: pad),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[WebIc(icon, size: size * 1.2, color: fg), const SizedBox(width: 6)],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(size, FontWeight.w800, fg, size * 1.5))),
          ]),
        ),
      );

  Widget _tag(String text, {Color bg = Colors.transparent, Color fg = _ink, String? icon}) => Container(
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          // the icon, then a space of the web's text before the word
          if (icon != null) ...[WebIc(icon, size: 14.4, color: fg), const SizedBox(width: 5)],
          Text(text, style: css(12, FontWeight.w800, fg, 18)),
        ]),
      );

  Widget _selBar(PurData d, List<Json> shown) {
    if (!_selMode) {
      return _btn('تحديد قوائم للطباعة أو Excel', icon: 'lu_square_check', key: const Key('lg-sel-start'), onTap: () => setState(() => _selMode = true));
    }
    final recs = [for (final r in d.purchases) if (_sel.contains(jsStr(r['id']))) r];
    final net = recs.fold(0.0, (s, r) => s + (truthy(r['cancelled']) ? 0 : d.netOf(r)));
    final none = recs.isEmpty;
    final bold = css(14.08, FontWeight.w900, _navy);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: fmtNum(recs.length), style: bold),
            const TextSpan(text: ' قائمة محددة'),
            if (!none) ...[const TextSpan(text: ' · الصافي '), TextSpan(text: fmtNum(net), style: bold), const TextSpan(text: ' د.ع')],
          ]),
          key: const Key('lg-sel-info'),
          textAlign: TextAlign.center,
          style: css(14.08, FontWeight.w800, _navy, 21.1),
        ),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _btn('تحديد المعروض (${fmtNum(shown.length)})', icon: 'lu_square_check', key: const Key('lg-sel-all'), size: 13.12, onTap: () => setState(() => _sel.addAll(shown.map((r) => jsStr(r['id'])))))),
        const SizedBox(width: 8),
        Expanded(child: _btn('مسح التحديد', icon: 'lu_brush_cleaning', key: const Key('lg-sel-clear'), size: 13.12, enabled: !none, onTap: () => setState(_sel.clear))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _btn('Excel', icon: 'lu_download', key: const Key('lg-sel-csv'), size: 13.12, enabled: !none, onTap: () => _selOut('csv', recs))),
        const SizedBox(width: 8),
        Expanded(child: _btn('طباعة', icon: 'lu_printer', key: const Key('lg-sel-print'), size: 13.12, bg: _gold, border: _gold, enabled: !none, onTap: () => _selOut('print', recs))),
      ]),
      const SizedBox(height: 8),
      GestureDetector(
        key: const Key('lg-sel-end'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() {
          _selMode = false;
          _sel.clear();
        }),
        child: SizedBox(
          height: 27.8,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const WebIc('lu_x', size: 16, color: _red),
            const SizedBox(width: 4),
            Text('إنهاء التحديد', style: css(13.333, FontWeight.w400, _red, 19.7)),
          ]),
        ),
      ),
    ]);
  }

  /// puCardHtml(r, undefined, true); [pay]: puCardHtml(r, «تسديد») of «المستحقات».
  Widget _card(AppState s, PurData d, Json r, {VoidCallback? pay}) {
    final id = jsStr(r['id']), cancelled = truthy(r['cancelled']), rem = d.remaining(r), ret = puNum(r['returnAmt']);
    final on = _sel.contains(id);
    final tags = <Widget>[
      if (cancelled) _tag('ملغى', bg: const Color(0xFFFEE2E2), fg: _red),
      if (rem > 0) _tag('متبقي ${fmtNum(rem)}', bg: const Color(0xFFFFEDD5), fg: const Color(0xFFC2410C)),
      if (ret > 0) _tag('استرجاع ${fmtNum(ret)}'),
      if (truthy(r['stmt'])) _tag('كشف', icon: 'lu_check'),
      if (truthy(r['cash'])) _tag('نقدي'),
    ];
    final main = Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(str(r['supplier']), style: css(14.72, FontWeight.w700, _ink, 22.1)),
      Text(str(r['no']), textDirection: TextDirection.ltr, style: css(14.4, FontWeight.w400, _ink, 21.6)),
      ...tags,
      SizedBox(width: double.infinity, child: Text('${dmy(r['date'])} • ${puLines(r).length} مادة', style: css(12, FontWeight.w400, _mute, 18))),
    ]);
    final seq = truthy(r['cash']) ? '—' : (r['seq'] == null || jsStr(r['seq']).isEmpty ? '؟' : jsStr(r['seq']));
    return Opacity(
      opacity: cancelled ? .6 : 1,
      child: Container(
        key: Key('lg-card-$id'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [cssShadow(_lift, 0, 1, 3)]),
        child: Row(children: [
          if (_selMode) ...[
            Box(
              key: Key('lg-ck-$id'),
              width: 30,
              height: 30,
              radius: 8,
              color: on ? const Color(0xFF0F766E) : Colors.white,
              border: on ? const Color(0xFF0F766E) : const Color(0xFF94A3B8),
              borderWidth: 2,
              onTap: () => setState(() => on ? _sel.remove(id) : _sel.add(id)),
              child: on ? const WebIc('lu_check', size: 16, color: Colors.white) : null,
            ),
            const SizedBox(width: 8),
          ],
          if (pay == null) Box(
            key: Key('lg-seq-$id'),
            width: 30,
            height: 30,
            radius: 10,
            color: _navy,
            onTap: () => _seqEdit(s, d, r),
            child: Text(seq, style: css(12.8, FontWeight.w800, Colors.white, 19.2)),
          ),
          if (pay == null) const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              key: Key('lg-open-$id'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _selMode ? setState(() => on ? _sel.remove(id) : _sel.add(id)) : _open(s, id),
              child: main,
            ),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            Text(fmtNum(d.netOf(r)), key: Key('lg-net-$id'), style: css(16.32, FontWeight.w900, _navy, 24.5)),
            Text('د.ع', style: css(12, FontWeight.w700, _mute, 18)),
          ]),
          const SizedBox(width: 8),
          if (pay != null)
            _payBtn('تسديد', key: Key('dt-pay-$id'), onTap: pay)
          else if (!cancelled)
            Box(
              key: Key('lg-stmt-$id'),
              width: 46,
              height: 48,
              radius: 12,
              color: truthy(r['stmt']) ? _green : Colors.white,
              border: truthy(r['stmt']) ? _green : _line,
              borderWidth: 2,
              onTap: () => _stmt(s, r),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (truthy(r['stmt'])) const WebIc('lu_check', size: 16, color: Colors.white),
                Text('كشف', style: css(12, FontWeight.w800, truthy(r['stmt']) ? const Color(0xFFDCFCE7) : _mute, 14)),
              ]),
            )
          else
            _btn('حذف', key: Key('lg-del-$id'), height: 48, width: 59, bg: const Color(0xFFFFF5F5), fg: _red, border: const Color(0xFFFECACA), onTap: () => _delete(s, r)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data;
    if (d == null) {
      final p = s.purchases;
      final text = p.denied ? 'رفض الخادم القراءة.' : (p.offline ? 'لا يوجد اتصال بالإنترنت.' : (p.failed ? 'تعذّرت القراءة.' : 'جاري التحميل'));
      return Center(child: Text(text, style: css(16, FontWeight.w700, _mute, 24)));
    }
    final months = _months(d);
    final m = _month == null ? (months.isEmpty ? '' : months.first) : (_month == '' || months.contains(_month) ? _month! : (months.isEmpty ? '' : months.first));
    final shown = _shown(d, m);
    final label = m.isEmpty ? 'كل الأشهر' : '$m (${puMonthRecs(d, m).length})';
    return ListView(
      key: const Key('lg-list'),
      // below the last card, as far as the web page runs on
      padding: EdgeInsets.fromLTRB(10, 10, 10, 55.9 + MediaQuery.paddingOf(context).bottom),
      children: [
        Box(
          key: const Key('lg-month'),
          height: 38,
          radius: 12,
          color: Colors.white,
          border: const Color(0xFF718096),
          onTap: () => _pickMonth(d, months, m),
          padding: const EdgeInsets.symmetric(horizontal: 9),
          child: Row(children: [
            Expanded(child: Text(label, maxLines: 1, style: css(16, FontWeight.w400, Colors.black, 24))),
            const WebIc('lu_chevron_down', size: 16, color: Colors.black),
          ]),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 48,
          child: TextField(
            key: const Key('lg-search'),
            controller: _q,
            onChanged: (_) => setState(() {}),
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.center,
            style: css(16, FontWeight.w400, _ink),
            decoration: InputDecoration(
              isDense: true,
              // a placeholder is cut where the box ends, mid-word
              hint: Text('ابحث باسم المذخر أو رقم الفاتورة أو اسم المادة...', maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: css(16, FontWeight.w400, const Color(0xFF757575))),
              contentPadding: const EdgeInsets.symmetric(horizontal: 15.5),
              filled: true,
              fillColor: Colors.white,
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line, width: 1.5)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy, width: 1.5)),
            ),
          ),
        ),
        const SizedBox(height: 18),
        _selBar(d, shown),
        const SizedBox(height: 18),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.all(30),
            child: Text('لا توجد واردات مسجّلة بعد.', key: const Key('lg-none'), textAlign: TextAlign.center, style: css(16, FontWeight.w700, _mute, 24)),
          ),
        for (final r in shown) ...[_card(s, d, r), const SizedBox(height: 8)],
      ],
    );
  }

  // ---- the actions; writes go through list_edits.dart ----

  /// True when written.
  Future<bool> _done(Future<String?> Function() write) async {
    final s = AppScope.read(context);
    final why = await s.busy(write);
    if (!mounted) return false;
    if (why != null) await webAlert(context, why);
    if (mounted) setState(() {});
    return why == null;
  }

  Future<void> _seqEdit(AppState s, PurData d, Json r) async {
    final m = puMonthOf(r), id = jsStr(r['id']);
    final v = await webInput(context,
        title: 'رقم القائمة في شهر $m',
        text: const TextSpan(text: 'يتطابق مع ترقيم القوائم الورقية'),
        value: (int.tryParse(str(r['seq'])) ?? 0) > 0 ? str(r['seq']) : '${puNextSeq(d, m, id)}',
        confirm: 'حفظ',
        keyPrefix: 'lg-seqd');
    if (v == null || !mounted) return;
    final n = int.tryParse(v.trim()) ?? 0;
    if (n <= 0) return;
    final dup = puMonthRecs(d, m).where((x) => jsStr(x['id']) != id && (int.tryParse(str(x['seq'])) ?? -1) == n).firstOrNull;
    if (dup != null) {
      final ok = await webSheet(context, kind: SheetKind.question, title: 'الرقم $n مستخدم', text: 'مستخدم لقائمة ${str(dup['supplier'])} (${str(dup['no'])}). المتابعة تعطي الرقمين نفسه.', confirm: 'متابعة', cancel: 'إلغاء');
      if (ok != 'ok' || !mounted) return;
    }
    await _done(() => s.listEdit(id, {'seq': n}));
  }

  Future<void> _stmt(AppState s, Json r) => _done(() => s.listEdit(jsStr(r['id']), {'stmt': !truthy(r['stmt'])}));

  Future<void> _delete(AppState s, Json r) async {
    if (!truthy(r['cancelled'])) {
      await webAlert(context, 'الحذف النهائي للوارد الملغى فقط', text: 'ألغِ الوارد أولاً ثم احذفه.', info: true);
      return;
    }
    final ok = await webSheet(context,
        kind: SheetKind.danger,
        title: 'حذف وارد ${str(r['supplier'])} (${str(r['no'])}) نهائياً؟',
        text: 'سيُحذف من هذا الجهاز ومن السحابة ولا يمكن استرجاعه.\nلا يتأثر المخزون ولا مستحقات المذاخر (فهو ملغى أصلاً).',
        confirm: 'احذف نهائياً',
        cancel: 'تراجع');
    if (ok != 'ok' || !mounted) return;
    if (await _done(() => s.listDelete(jsStr(r['id']))) && mounted) webToast(context, 'حُذف الوارد نهائياً', kind: SheetKind.info, ms: 2200);
  }

  Future<void> _selOut(String kind, List<Json> recs) async {
    if (recs.isEmpty) return;
    final v = await webSheet(context,
        kind: SheetKind.question,
        icon: false,
        title: kind == 'csv' ? 'شكل جدول Excel' : 'شكل الطباعة',
        body: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
          child: Text.rich(TextSpan(children: [TextSpan(text: fmtNum(recs.length), style: const TextStyle(fontWeight: FontWeight.w700)), const TextSpan(text: ' قائمة محددة. اختر شكل الجدول:')]),
              style: css(14.4, FontWeight.w400, wSub, 25.2)),
        ),
        confirm: 'سطر لكل قائمة',
        confirmIcon: 'lu_file_text',
        deny: 'سطر لكل مادة',
        denyIcon: 'lu_clipboard_list',
        cancel: 'إلغاء');
    if (v == null || !mounted) return;
    await webAlert(context, 'الطباعة وملف Excel لم يُبنيا بعد في التطبيق الجديد', info: true);
  }

  // ---- puOpen ----

  Future<void> _open(AppState s, String id) async {
    final what = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (c, _, _) => _ListSheet(id: id),
    );
    if (what == null || !mounted) return;
    final d = s.purchases.data;
    final r = d?.list(id);
    if (d == null || r == null) return;
    switch (what) {
      case 'pay':
        await _pay(s, d, r);
      case 'return':
        await _setReturn(s, d, r);
      case 'cancel':
        await _cancel(s, r);
      case 'delete':
        await _delete(s, r);
      case 'apply':
        await _apply(s, r);
      case 'edit':
        await _edit(s, r);
      case 'goods':
        // lgOpenReturn({listId}): over this page
        await showReturnNew(context, listId: id);
      default:
        await webAlert(context, switch (what) {
          _ => 'الطباعة وملف Excel لم يُبنيا بعد في التطبيق الجديد',
        }, info: true);
    }
  }

  /// puEdit: the list in «وارد جديد», in place of what was being typed there.
  Future<void> _edit(AppState s, Json r) async {
    if (await puEditDraft(context, s, r)) widget.onEdit?.call();
  }

  /// puPay: one list, with the safe payment of list_pay.dart.
  Future<void> _pay(AppState s, PurData d, Json r) async {
    final rem = d.remaining(r);
    if (rem <= 0) return webAlert(context, 'لا يوجد مبلغ متبقٍ', info: true);
    // the app's own: asked before the amount, not after it is typed
    final why = _payWhy(s);
    if (why != null) return webAlert(context, why);
    final v = await webInput(context,
        title: 'تسديد للمذخر — ${str(r['no'])}',
        text: TextSpan(children: [const TextSpan(text: 'المتبقي: '), TextSpan(text: '${fmtNum(rem)} د.ع', style: const TextStyle(fontWeight: FontWeight.w700))]),
        value: jsStr(tidy(rem)),
        confirm: 'تسجيل الدفعة',
        keyPrefix: 'lg-payd');
    final amt = double.tryParse((v ?? '').trim()) ?? 0;
    if (v == null || !(amt > 0) || !mounted) return;
    await _send(s, () => s.payOneList(r, amt < rem ? amt : rem));
  }

  /// Why no payment can start now, or null.
  String? _payWhy(AppState s) =>
      s.listPay.blocked ?? (s.listPay.sending ? 'يُرسَل تسديد الآن. انتظر حتى ينتهي.' : (s.listPay.pending != null ? 'يوجد تسديد لم يتأكد بعد. تحقّق منه من تبويب المستحقات أولاً.' : null));

  /// Sends one payment, Back held until it is answered; the lists are read
  /// again by the app itself once it is (list_edits.dart).
  Future<void> _send(AppState s, Future<ListSent?> Function() pay) async {
    if (_sending) return;
    setState(() => _sending = true);
    ListSent? sent;
    try {
      sent = await s.busy(pay);
    } on StateError {
      sent = null;
    } finally {
      if (mounted) setState(() => _sending = false);
    }
    if (!mounted) return;
    if (sent == null) return webAlert(context, 'تعذّر التسديد. أعد المحاولة.');
    await showListPayOutcome(context, sent);
  }

  /// puSetReturn.
  Future<void> _setReturn(AppState s, PurData d, Json r) async {
    final total = puTotalOf(r);
    final v = await webInput(context,
        title: 'مبلغ الاسترجاع',
        text: TextSpan(children: [const TextSpan(text: 'مجموع الفاتورة: '), TextSpan(text: '${fmtNum(total)} د.ع', style: const TextStyle(fontWeight: FontWeight.w700))]),
        value: puNum(r['returnAmt']) > 0 ? jsStr(r['returnAmt']) : '',
        confirm: 'حفظ',
        keyPrefix: 'lg-retd');
    if (v == null || !mounted) return;
    if (!await _closedOk(d, r)) return;
    var ret = double.tryParse(v.trim()) ?? 0;
    ret = ret < 0 ? 0 : (ret > total ? total : ret);
    await _done(() => s.listSetReturn(jsStr(r['id']), ret));
  }

  /// lgGuardClosed.
  Future<bool> _closedOk(PurData d, Json r) async {
    final m = puMonthOf(r);
    if (!d.closed.contains(m)) return true;
    final p = m.split('-');
    final ok = await webSheet(context,
        kind: SheetKind.warning, title: 'الشهر مُغلق', text: 'شهر ${p.length == 2 ? '${p[1]}/${p[0]}' : m} مُغلق (أُرسل للحسابات). تعديله يغيّر ما أُرسل. هل تريد المتابعة؟', confirm: 'متابعة', cancel: 'إلغاء');
    return ok == 'ok' && mounted;
  }

  /// puCancel.
  Future<void> _cancel(AppState s, Json r) async {
    if (truthy(r['cancelled'])) return;
    final ok = await webSheet(context, kind: SheetKind.danger, title: 'إلغاء الوارد؟', text: 'ستُنقص الكميات المضافة من المخزن ويُلغى مبلغها من المستحقات.', confirm: 'نعم، إلغاء', cancel: 'رجوع');
    if (ok != 'ok' || !mounted) return;
    // writesAllowed, then lgGuardClosed, as the web asks them
    final blocked = s.listEditBlocked;
    if (blocked != null) return webAlert(context, blocked);
    final d = s.purchases.data;
    if (d == null || !await _closedOk(d, r)) return;
    await _done(() => s.listCancel(jsStr(r['id'])));
  }

  /// puApplyDialog.
  Future<void> _apply(AppState s, Json r) async {
    final lines = puLines(r);
    final can = [for (var i = 0; i < lines.length; i++) lines[i]['applied'] == false && !truthy(lines[i]['covered']) && s.product(jsStr(lines[i]['pid'])) != null];
    final pick = [for (var i = 0; i < lines.length; i++) can[i] && !truthy(lines[i]['setupSkip'])];
    final picked = await showGeneralDialog<List<int>>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (c, _, _) => _ApplySheet(r: r, can: can, pick: pick, exists: (pid) => s.product(pid) != null, tag: (l) => lineTag(s, l)),
    );
    if (picked == null || !mounted) return;
    final why = await s.busy(() => s.listApply(jsStr(r['id']), picked));
    if (!mounted) return;
    if (why != null) return webAlert(context, why);
    setState(() {});
    webToast(context, 'تم تحديث المخزن (${picked.where((i) => can[i]).length} مادة)', kind: SheetKind.info, ms: 2200);
    // puOpen: the list again, with its lines updated
    await _open(s, jsStr(r['id']));
  }
}

/// puLineTag: why a line is not in the stock.
String lineTag(AppState s, Json l) {
  if (truthy(l['covered'])) return 'مشمول بالجرد';
  if (truthy(l['expOnly'])) return 'الكمية مؤجَّلة — الانتهاء مضاف';
  final p = s.product(jsStr(l['pid']));
  return truthy(l['setupSkip']) || (p != null && s.engine.setupMode && p['counted'] != true) ? 'مؤجَّل — التأسيس' : 'لم يُحدَّث';
}

/// <em class="tg …">: a small tag inside a line.
Widget _tagBox(String t, Color bg, Color fg) => Container(
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Text(t, style: css(12, FontWeight.w800, fg, 18)),
    );

/// puNameHtml: the item's full name while the line's name follows it, else the
/// name typed; «|» in grey between the parts (dispNameHtml).
List<InlineSpan> _nameSpans(AppState s, Json it, TextStyle base) {
  final p = s.product(jsStr(it['pid']));
  final n = str(it['name']).trim();
  final auto = p != null && (n.isEmpty || n == str(p['name']) || n == s.forms.dispName(p) || n == s.forms.dispName(p, part: true));
  if (!auto) return [TextSpan(text: str(it['name']))];
  final d = s.forms.dispParts(p);
  final parts = [d.name, d.mid.join(' '), d.brand].where((x) => x.isNotEmpty).toList();
  return [
    for (var i = 0; i < parts.length; i++) ...[
      // .dn-sep: a bold grey «|», 2 px clear on each side
      if (i > 0) ...[
        const TextSpan(text: ' '),
        WidgetSpan(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2), child: Text('|', style: base.copyWith(color: _mute, fontWeight: FontWeight.w700)))),
        const TextSpan(text: ' '),
      ],
      TextSpan(text: parts[i]),
    ]
  ];
}

/// puOpen: the list, its totals, payments and what can be done with it.
class _ListSheet extends StatelessWidget {
  const _ListSheet({required this.id});
  final String id;

  static const _th = TextStyle(fontWeight: FontWeight.w700);

  // border-collapse: each cell draws half of each 1 px line; th lines are navy
  Widget _cell(Widget child, {double? width, bool head = false}) => Container(
        width: width,
        decoration: BoxDecoration(border: Border.all(color: head ? _navy : const Color(0xFF94A3B8), width: 0.5)),
        padding: head ? const EdgeInsets.symmetric(horizontal: 2, vertical: 10) : const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
        // th keeps to the start, td in the middle
        alignment: head ? AlignmentDirectional.centerStart : Alignment.center,
        child: child,
      );

  Widget _button(BuildContext c, String label, String icon, String what, {Color bg = Colors.white, Color fg = _navy, Color border = _line}) => Box(
        key: Key('lg-do-$what'),
        height: 48,
        color: bg,
        radius: 12,
        border: border,
        onTap: () => Navigator.pop(c, what),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (icon.isNotEmpty) ...[WebIc(icon, size: 16.3, color: fg), const SizedBox(width: 6)],
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13.6, FontWeight.w800, fg, 20.4))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data, r = d?.list(id);
    if (d == null || r == null) return const SizedBox.shrink();
    final cancelled = truthy(r['cancelled']);
    final body = css(12, FontWeight.w400, const Color(0xFF5B6578), 21);
    final rows = <TableRow>[
      TableRow(
        decoration: const BoxDecoration(color: _navy),
        children: [
          for (final h in const ['المادة', 'العدد', 'السعر', 'الانتهاء', 'الدفعة', 'المجموع']) _cell(Text(h, maxLines: 1, style: css(12, FontWeight.w700, Colors.white, 12)), head: true),
        ],
      ),
      for (final it in puLines(r))
        TableRow(children: [
          _cell(Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text.rich(
              TextSpan(children: [
                ..._nameSpans(s, it, body),
                if (it['applied'] == false) ...[
                  const TextSpan(text: ' '),
                  // <em class="tg warn">
                  WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    // inline: its 2 px above and below spill over the line, as an <em>'s padding does
                    child: Stack(clipBehavior: Clip.none, children: [
                      Positioned.fill(top: -2, bottom: -2, child: DecoratedBox(decoration: BoxDecoration(color: const Color(0xFFFFEDD5), borderRadius: BorderRadius.circular(10)))),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(lineTag(s, it), style: css(12, FontWeight.w800, const Color(0xFFC2410C), 12))),
                    ]),
                  ),
                ],
              ]),
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.right,
              style: body,
              // every line 21 px, the tag's too
              strutStyle: StrutStyle.fromTextStyle(body, forceStrutHeight: true),
            ),
          )),
          _cell(Column(mainAxisSize: MainAxisSize.min, children: [
            Text(fmtNum(it['qty']), style: body),
            if (truthy(it['bonus'])) Text('+${fmtNum(it['bonus'])} بونص', style: css(12, FontWeight.w600, _mute, 21)),
          ])),
          _cell(Text(fmtNum(it['cost']), maxLines: 1, style: body)),
          _cell(Column(mainAxisSize: MainAxisSize.min, children: [
            Text(str(it['expiry']).isEmpty ? '—' : str(it['expiry']), maxLines: 1, textDirection: TextDirection.ltr, style: body),
            for (final b in puExtraBatches(it)) Text('${fmtNum(b['q'])} × ${str(b['expiry']).isEmpty ? '—' : str(b['expiry'])}', maxLines: 1, textDirection: TextDirection.ltr, style: css(12, FontWeight.w600, _mute, 21)),
          ])),
          _cell(Text(str(it['batch']).isEmpty ? '—' : str(it['batch']), maxLines: 1, textDirection: TextDirection.ltr, style: body)),
          _cell(Text(fmtNum(puNum(it['qty']) * puNum(it['cost'])), maxLines: 1, style: body)),
        ]),
    ];
    Widget total(String label, num v, String k) => Text.rich(key: Key('lg-sum-$k'), TextSpan(children: [TextSpan(text: '$label: '), TextSpan(text: fmtNum(v), style: const TextStyle(fontWeight: FontWeight.w900))]), style: css(13.6, FontWeight.w700, _ink, 23.8));
    final pays = puPayments(r);
    final linked = d.linkedReturns(r);
    final small = css(12.8, FontWeight.w400, const Color(0xFF475569), 22.4);
    final buttons = cancelled
        ? [
            _button(context, 'طباعة', 'lu_printer', 'print'),
            _button(context, 'Excel', 'lu_download', 'csv'),
            _button(context, 'حذف نهائي', '', 'delete', bg: const Color(0xFFFFF5F5), fg: _red, border: const Color(0xFFFECACA)),
          ]
        : [
            _button(context, 'طباعة', 'lu_printer', 'print'),
            _button(context, 'Excel', 'lu_download', 'csv'),
            _button(context, 'تعديل الفاتورة', 'lu_pencil', 'edit'),
            _button(context, 'تحديث المخزن', 'lu_package', 'apply'),
            _button(context, 'تسديد', 'lu_credit_card', 'pay', bg: const Color(0xFFF4B73F), border: const Color(0xFFF4B73F)),
            _button(context, 'إرجاع مواد', 'lu_package', 'goods'),
            _button(context, 'مبلغ الاسترجاع', 'lu_undo_2', 'return'),
            _button(context, 'إلغاء الوارد', 'lu_x', 'cancel', bg: const Color(0xFFFFF5F5), fg: _red, border: const Color(0xFFFECACA)),
          ];
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          key: const Key('lg-sheet-scroll'),
          padding: const EdgeInsets.all(16),
          child: Material(
            key: const Key('lg-sheet'),
            color: Colors.white,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                // box-shadow: inset 0 -3px 0 navy, inset 0 -4.5px 0 gold .85: a 1.5 px gold line 3 px above the edge
                decoration: const BoxDecoration(color: wNavy, border: Border(bottom: BorderSide(color: wNavy, width: 3))),
                child: DecoratedBox(position: DecorationPosition.foreground, decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xD9F4B73F), width: 1.5))), child: CustomPaint(
                  painter: const WebOrnament(),
                  child: Stack(clipBehavior: Clip.none, children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(70, 10, 12, 19.8),
                      child: Text('${str(r['supplier'])} — ${str(r['no'])}', style: cssRuqaa(19.2, Colors.white, 28.4)),
                    ),
                    // .swal2-close: 48 px at the popup's far corner
                    PositionedDirectional(
                      end: 10,
                      top: 14,
                      child: Box(key: const Key('lg-sheet-close'), width: 48, height: 48, onTap: () => Navigator.pop(context), child: Text('×', style: css(40, FontWeight.w400, const Color(0xFFCCCCCC), 46))),
                    ),
                  ]),
                )),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 18, 10, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: dmy(r['date'])),
                      if (cancelled) ...[const TextSpan(text: ' • '), const TextSpan(text: 'ملغى', style: TextStyle(color: _red, fontWeight: FontWeight.w900))],
                    ]),
                    style: css(13.6, FontWeight.w400, _ink, 23.8),
                  ),
                  const SizedBox(height: 14),
                  LayoutBuilder(builder: (c, box) {
                    // table-layout auto: each column as wide as its widest cell,
                    // the item's the rest (96 at least); wider than the popup, it scrolls
                    double w(String t, TextStyle st) => (TextPainter(text: TextSpan(text: t, style: st), textDirection: TextDirection.rtl, maxLines: 1)..layout()).width;
                    final head = css(12, FontWeight.w700, Colors.white, 12), cell = body, small = css(12, FontWeight.w600, _mute, 21);
                    final lines = puLines(r);
                    double col(String h, Iterable<(String, TextStyle)> cells) => [w(h, head) + 4, for (final (t, st) in cells) w(t, st) + 6].reduce((a, b) => a > b ? a : b) + 1;
                    final widths = [
                      col('العدد', [for (final it in lines) ...[(fmtNum(it['qty']), cell), if (truthy(it['bonus'])) ('+${fmtNum(it['bonus'])} بونص', small)]]),
                      col('السعر', [for (final it in lines) (fmtNum(it['cost']), cell)]),
                      col('الانتهاء', [for (final it in lines) ...[(str(it['expiry']).isEmpty ? '—' : str(it['expiry']), cell), for (final b in puExtraBatches(it)) ('${fmtNum(b['q'])} × ${str(b['expiry']).isEmpty ? '—' : str(b['expiry'])}', small)]]),
                      col('الدفعة', [for (final it in lines) (str(it['batch']).isEmpty ? '—' : str(it['batch']), cell)]),
                      col('المجموع', [for (final it in lines) (fmtNum(puNum(it['qty']) * puNum(it['cost'])), cell)]),
                    ];
                    final rest = box.maxWidth - widths.fold(0.0, (a, b) => a + b);
                    return SingleChildScrollView(
                      key: const Key('lg-sheet-table'),
                      scrollDirection: Axis.horizontal,
                      child: Table(
                        columnWidths: {0: FixedColumnWidth(rest > 96 ? rest : 96), for (var i = 0; i < widths.length; i++) i + 1: FixedColumnWidth(widths[i])},
                        defaultVerticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
                        children: rows,
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  Wrap(spacing: 16, runSpacing: 6, children: [
                    total('المجموع', puTotalOf(r), 'total'),
                    total('الاسترجاع', d.returnsOf(r), 'returns'),
                    total('الصافي', d.netOf(r), 'net'),
                    total('المدفوع', puNum(r['paid']), 'paid'),
                    total('المتبقي', d.remaining(r), 'remaining'),
                  ]),
                  const SizedBox(height: 8),
                  Text('الدفعات:', style: small.copyWith(fontWeight: FontWeight.w700)),
                  if (pays.isEmpty) Text('لا دفعات', style: small),
                  for (final p in pays) Text('${dmy(p['at'])} — ${fmtNum(p['amount'])} د.ع', style: small),
                  if (linked.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('مردود مرتبط بهذه القائمة:', style: small.copyWith(fontWeight: FontWeight.w700)),
                    // lgLinkedHtml
                    for (final e in linked)
                      Text.rich(
                          TextSpan(children: [
                            TextSpan(text: '${dmy(e['date'])} — ${fmtNum(e['amount'])} د.ع${str(e['reason']).isEmpty ? '' : ' — ${str(e['reason'])}'}'),
                            if (e['mode'] == 'unrec') ...[
                              const TextSpan(text: ' '),
                              WidgetSpan(alignment: PlaceholderAlignment.middle, child: _tagBox('غير مقطوع', const Color(0xFFFFEDD5), const Color(0xFFC2410C))),
                            ],
                            if (str(e['cnNo']).isNotEmpty) TextSpan(text: ' — فاتورة مردود ${str(e['cnNo'])}') else ...[
                              const TextSpan(text: ' — '),
                              const TextSpan(text: 'بانتظار فاتورة مردود', style: TextStyle(color: Color(0xFFB45309))),
                            ],
                          ]),
                          style: small),
                  ],
                  if (str(r['notes']).isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text.rich(TextSpan(children: [const TextSpan(text: 'ملاحظات: ', style: _th), TextSpan(text: str(r['notes']))]), style: small),
                  ],
                  const SizedBox(height: 10),
                  for (var i = 0; i < buttons.length; i += 2) ...[
                    if (i > 0) const SizedBox(height: 6),
                    Row(children: [
                      Expanded(child: buttons[i]),
                      const SizedBox(width: 6),
                      Expanded(child: i + 1 < buttons.length ? buttons[i + 1] : const SizedBox.shrink()),
                    ]),
                  ],
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// puApplyDialog: the lines not yet in stock, ticked; the others shown.
class _ApplySheet extends StatefulWidget {
  const _ApplySheet({required this.r, required this.can, required this.pick, required this.exists, required this.tag});
  final Json r;
  final List<bool> can, pick;
  final bool Function(String pid) exists;
  final String Function(Json line) tag;
  @override
  State<_ApplySheet> createState() => _ApplySheetState();
}

class _ApplySheetState extends State<_ApplySheet> {
  late final _on = List.of(widget.pick);
  String? _bad;

  @override
  Widget build(BuildContext context) {
    final lines = puLines(widget.r);
    const ink = Color(0xFF0F172A);
    return webDialogFrame(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
        child: Column(key: const Key('lg-apply'), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // .swal2-title: .8em above the words
          Padding(
            padding: const EdgeInsets.only(top: 13.44),
            child: Text('تحديث المخزن من هذه القائمة', textAlign: TextAlign.center, style: css(16.8, FontWeight.w600, ink, 25.2)),
          ),
          // .swal2-html-container: 1em 1.6em .3em
          Padding(
            padding: const EdgeInsets.fromLTRB(28.8, 18, 28.8, 5.4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text.rich(TextSpan(children: [TextSpan(text: '${str(widget.r['supplier'])} — '), TextSpan(text: str(widget.r['no']))]), textAlign: TextAlign.center, style: css(18, FontWeight.w400, ink, 24)),
              // <small> under a <br>: three lines of the 18 px box's height
              Text('اختر المواد التي تريد إضافة كمياتها إلى المخزن. أما المعلَّمة «محدَّث» فلا تحدّثها مرة أخرى حتى لا تتكرر الكمية.', textAlign: TextAlign.center, style: css(15, FontWeight.w400, ink, 21.33)),
              for (var i = 0; i < lines.length; i++) ...[
                if (i > 0) const SizedBox(height: 6),
                _row(lines[i], i),
              ],
            ]),
          ),
          if (_bad != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_bad!, textAlign: TextAlign.center, style: css(13.6, FontWeight.w700, wRed, 20))),
          const SizedBox(height: 20),
          SizedBox(
            height: 53.4,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Box(
                key: const Key('lg-apply-ok'),
                height: 43.4,
                radius: 4,
                color: wNavy,
                padding: const EdgeInsets.symmetric(horizontal: 17.6),
                onTap: () {
                  final sel = [for (var i = 0; i < _on.length; i++) if (_on[i] && widget.can[i]) i];
                  if (sel.isEmpty) return setState(() => _bad = 'اختر مادة واحدة على الأقل');
                  Navigator.pop(context, sel);
                },
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const WebIc('lu_package', size: 19.2, color: Colors.white),
                  const SizedBox(width: 6),
                  // the words sit on the icon's baseline, 2 px under the middle
                  Padding(padding: const EdgeInsets.only(top: 4.4), child: Text('حدّث المخزن', style: css(16, FontWeight.w500, Colors.white, 24))),
                ]),
              ),
              const SizedBox(width: 10),
              Box(
                key: const Key('lg-apply-back'),
                height: 39,
                radius: 4,
                color: const Color(0xFF6E7881),
                padding: const EdgeInsets.symmetric(horizontal: 17.6),
                onTap: () => Navigator.pop(context),
                child: Text('إلغاء', style: css(16, FontWeight.w500, Colors.white, 24)),
              ),
            ]),
          ),
        ]),
      ),
      vw: .94,
    );
  }

  Widget _row(Json l, int i) {
    final exists = widget.exists(jsStr(l['pid'])), un = l['applied'] == false;
    final can = widget.can[i];
    return GestureDetector(
      key: Key('lg-apply-$i'),
      behavior: HitTestBehavior.opaque,
      onTap: can ? () => setState(() => _on[i] = !_on[i]) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE2E8F0)), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          // an updated line: off and locked
          _Switch(on: _on[i] && can),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: str(l['name']), style: const TextStyle(fontWeight: FontWeight.w900)),
                TextSpan(text: ' — ${fmtNum(puNum(l['qty']))}${truthy(l['bonus']) ? ' + ${fmtNum(puNum(l['bonus']))} بونص' : ''}'),
              ]),
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.right,
              style: css(13.12, FontWeight.w700, const Color(0xFF334155), 16),
            ),
          ),
          const SizedBox(width: 8),
          !exists
              ? _pill('المادة محذوفة', const Color(0xFFFEE2E2), _red)
              : un
                  ? _pill(widget.tag(l), const Color(0xFFFFEDD5), const Color(0xFFC2410C))
                  : _pill('محدَّث', Colors.transparent, const Color(0xFF334155)),
        ]),
      ),
    );
  }

  Widget _pill(String t, Color bg, Color fg) => Container(
        height: 18,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: Text(t, style: css(12, FontWeight.w800, fg, 18)),
      );
}

class _Switch extends StatelessWidget {
  const _Switch({required this.on});
  final bool on;
  @override
  Widget build(BuildContext context) => Container(
        width: 52,
        height: 32,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: on ? _green : const Color(0xFF718096), borderRadius: BorderRadius.circular(99)),
        // the web's switch: off at the start, on at the end
        alignment: on ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Container(
          width: 26,
          height: 26,
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: on ? const WebIc('lu_check', size: 16, color: _green) : null,
        ),
      );
}

/// puEdit: the list written as the draft of «وارد جديد», in place of what was
/// being typed there (asked first); true when it was.
Future<bool> puEditDraft(BuildContext context, AppState s, Json r) async {
  if (truthy(r['cancelled'])) return false;
  // what was being typed in «وارد جديد» goes: asked first
  final was = await s.purchases.readDraft();
  if (!context.mounted) return false;
  final typed = was != null && str(was['editId']) != jsStr(r['id']) && (draftItems(was).isNotEmpty || str(was['supplier']).trim().isNotEmpty || str(was['no']).trim().isNotEmpty);
  if (typed && await webSheet(context, kind: SheetKind.question, title: 'تعديل الفاتورة؟', text: 'سيتم مسح البيانات الحالية في «وارد جديد».', confirm: 'نعم', cancel: 'إلغاء') != 'ok') return false;
  if (!context.mounted) return false;
  String blank(Object? v) => truthy(v) ? jsStr(v) : '';
  final draft = <String, dynamic>{
    'editId': r['id'],
    if (truthy(r['gift'])) 'gift': true,
    'stmt': truthy(r['stmt']),
    'useEntry': truthy(r['useEntry']),
    'cash': truthy(r['cash']),
    'supplier': str(r['supplier']),
    'no': str(r['no']),
    'date': str(r['date']),
    'returnAmt': blank(r['returnAmt']),
    'paid': blank(r['paid']),
    'paidWas': puNum(r['paid']),
    'notes': str(r['notes']),
    'items': [
      for (final l in puLines(r))
        {
          'pid': l['pid'],
          'name': l['name'],
          'qty': l['qty'],
          'bonus': blank(l['bonus']),
          'bc': truthy(l['bc']),
          'cost': l['cost'],
          'expiry': str(l['expiry']),
          'batch': str(l['batch']),
          if (l['xb'] is List && (l['xb'] as List).isNotEmpty) ...{
            'xb': [for (final b in l['xb'] as List) Map<String, dynamic>.from(b as Map)],
            'q0': intOf(l['qty']) - (l['xb'] as List).fold<int>(0, (t, b) => t + intOf((b as Map)['q'])),
          },
        }
    ],
  };
  await s.purchases.writeDraft(draft);
  return true;
}

// ---------------------------------------------------------------------------
// «المستحقات»: a copy of the web's #puPane-debt (purchase.js renderPuDebt,
// puPay, puPaySupplier): what each supplier is still owed, its lists with
// «تسديد», and «تسديد للمذخر» spread over them, the oldest first.

class PurchaseDebt extends PurchaseLog {
  const PurchaseDebt({super.key, super.onEdit, this.alerts = const []});

  /// What is still unanswered from an earlier payment (the app's own, first).
  final List<Widget> alerts;
  @override
  State<PurchaseLog> createState() => _PurchaseDebtState();
}

class _PurchaseDebtState extends _PurchaseLogState {
  /// A payment on its way: Back waits for its answer.

  /// renderPuDebt's groups: by supplier, the most owed first; lists by date.
  static List<({String name, List<Json> list, double owed})> debtGroups(PurData d) {
    final by = <String, ({String name, List<Json> list})>{};
    for (final r in d.purchases) {
      if (!(d.remaining(r) > 0)) continue;
      by.putIfAbsent(puKey(r['supplier']), () => (name: str(r['supplier']), list: <Json>[])).list.add(r);
    }
    final out = [for (final g in by.values) (name: g.name, list: g.list, owed: g.list.fold(0.0, (t, r) => t + d.remaining(r)))];
    // Array.sort is stable: equal ones keep their order
    final ix = List.generate(out.length, (i) => i)..sort((a, b) {
        final c = out[b].owed.compareTo(out[a].owed);
        return c != 0 ? c : a.compareTo(b);
      });
    // each supplier's lists in the order the money goes to them, the oldest first
    return [for (final i in ix) (name: out[i].name, owed: out[i].owed, list: owingLists(d, puKey(out[i].name)))];
  }

  /// puPaySupplier.
  Future<void> _paySupplier(AppState s, PurData d, String name) async {
    final owed = owingLists(d, puKey(name)).fold(0.0, (t, r) => t + d.remaining(r));
    if (owed <= 0) return;
    final why = _payWhy(s);
    if (why != null) return webAlert(context, why);
    final v = await webInput(context,
        title: 'تسديد للمذخر $name',
        text: TextSpan(children: [
          const TextSpan(text: 'إجمالي المستحق: '),
          TextSpan(text: '${fmtNum(owed)} د.ع', style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
        // <br><small>: a block of its own (21.22 px), at the start edge
        note: SizedBox(height: 21.22, child: Text('يُوزَّع المبلغ على الفواتير الأقدم أولاً', maxLines: 1, style: css(12.48, FontWeight.w600, _mute, 21.22))),
        value: jsStr(tidy(owed)),
        confirm: 'تسجيل',
        keyPrefix: 'dt-payd');
    final amt = double.tryParse((v ?? '').trim()) ?? 0;
    if (v == null || !(amt > 0) || !mounted) return;
    // one payment writes at most 100 lists (one transaction): more is asked for in parts
    final lists = owingLists(d, puKey(name));
    if (lists.length > maxPayLists) {
      final room = lists.take(maxPayLists).fold(0.0, (t, r) => t + d.remaining(r));
      if (amt > room + 1e-6) return webAlert(context, 'سدّد مبلغاً أصغر (بحدود $maxPayLists قائمة في المرة).');
    }
    await _send(s, () => s.paySupplierLists(name, amt < owed ? amt : owed));
  }


  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data;
    if (d == null) return super.build(context);
    final groups = debtGroups(d);
    final total = groups.fold(0.0, (t, g) => t + g.owed);
    return PopScope(canPop: !_sending, child: ListView(
      key: const Key('dt-list'),
      padding: EdgeInsets.fromLTRB(10, 10, 10, 55.9 + MediaQuery.paddingOf(context).bottom),
      children: [
        for (final w in (widget as PurchaseDebt).alerts) w,
        // .bill-sum-card: the words, the amount, the count pushed to the end
        Container(
          key: const Key('dt-sum'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(16)),
          child: _ShrinkRow([
            ('إجمالي مستحقات المذاخر', css(16, FontWeight.w400, Colors.white, 24), null),
            ('${fmtNum(total)} د.ع', css(22.4, FontWeight.w700, _payGold, 33.6), const Key('dt-total')),
            ('${groups.length} مذخر', css(40 / 3, FontWeight.w400, Colors.white.withValues(alpha: .8), 20), null),
          ]),
        ),
        const SizedBox(height: 10),
        if (groups.isEmpty)
          Padding(
            padding: const EdgeInsets.all(30),
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'لا توجد مستحقات للمذاخر '),
                // 🎉, the web's icon in its place (1.2em)
                const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsets.symmetric(horizontal: 1.28), child: WebIc('lu_party_popper', size: 19.2, color: _mute))),
              ]),
              key: const Key('dt-none'),
              textAlign: TextAlign.center,
              style: css(16, FontWeight.w700, _mute, 24),
            ),
          ),
        for (final g in groups)
          Padding(
            key: Key('dt-group-${puKey(g.name)}'),
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  Expanded(child: Text(g.name, style: css(16, FontWeight.w700, Colors.white, 24))),
                  const SizedBox(width: 10),
                  Text('${fmtNum(g.owed)} د.ع', style: css(16, FontWeight.w900, _payGold, 24)),
                  const SizedBox(width: 10),
                  _payBtn('تسديد للمذخر', key: Key('dt-paysup-${puKey(g.name)}'), onTap: () => _paySupplier(s, d, g.name)),
                ]),
              ),
              for (final r in g.list) ...[const SizedBox(height: 6), _card(s, d, r, pay: () => _pay(s, d, r))],
            ]),
          ),
      ],
    ));
  }
}


/// The web's .bill-sum-card row (flex, gap 12, baseline, the last pushed to the end
/// by margin-inline-start: auto): where the three do not fit on one line (360 px),
/// each shrinks by its share of its own width, as CSS's flex-shrink does, no less than
/// its longest word, and its words go on to a second line as the web's do.
class _ShrinkRow extends StatelessWidget {
  const _ShrinkRow(this.parts);
  final List<(String, TextStyle, Key?)> parts;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final dir = Directionality.of(context);
        final scaler = MediaQuery.textScalerOf(context);
        double measure(String t, TextStyle st) {
          final tp = TextPainter(text: TextSpan(text: t, style: st), textDirection: dir, textScaler: scaler)..layout();
          final w = tp.width;
          tp.dispose();
          return w;
        }

        final want = [for (final p in parts) measure(p.$1, p.$2)];
        // no box narrower than its longest word: words are never cut
        final least = [for (final p in parts) p.$1.split(' ').map((w) => measure(w, p.$2)).fold(0.0, (a, b) => a > b ? a : b).ceilToDouble()];
        final room = c.maxWidth - 12.0 * (parts.length - 1);
        // CSS's flex-shrink: the overflow taken from each by its share of its own width;
        // one held at its longest word hands what is left of it to the others
        final w = [...want];
        final frozen = List.filled(parts.length, false);
        final over = want.fold(0.0, (a, b) => a + b) - room;
        for (var pass = 0; pass < parts.length && over > 0; pass++) {
          final freeSum = [for (var i = 0; i < parts.length; i++) if (!frozen[i]) want[i]].fold(0.0, (a, b) => a + b);
          final fixed = [for (var i = 0; i < parts.length; i++) if (frozen[i]) w[i]].fold(0.0, (a, b) => a + b);
          final left = freeSum - (room - fixed);
          var clamped = false;
          for (var i = 0; i < parts.length; i++) {
            if (frozen[i]) continue;
            w[i] = want[i] - (freeSum > 0 ? left * want[i] / freeSum : 0);
            if (w[i] < least[i]) {
              w[i] = least[i];
              frozen[i] = true;
              clamped = true;
            }
          }
          if (!clamped) break;
        }
        // even their longest words do not fit side by side (a very large text size):
        // one under another, at the start, rather than past the card's edge
        if (least.fold(0.0, (a, b) => a + b) > room) {
          return Wrap(spacing: 12, children: [for (final p in parts) Text(p.$1, key: p.$3, style: p.$2)]);
        }
        // whole px where they fit (a fraction short would wrap a word that fits)
        final up = [for (final x in w) x.ceilToDouble()].fold(0.0, (a, b) => a + b) <= room;
        Widget cell(int i) => SizedBox(width: over > 0 ? (frozen[i] ? w[i] : w[i].floorToDouble()) : (up ? w[i].ceilToDouble() : w[i]), child: Text(parts[i].$1, key: parts[i].$3, style: parts[i].$2));
        return Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          for (var i = 0; i < parts.length - 1; i++) ...[cell(i), const SizedBox(width: 12)],
          const Spacer(),
          cell(parts.length - 1),
        ]);
      });
}
