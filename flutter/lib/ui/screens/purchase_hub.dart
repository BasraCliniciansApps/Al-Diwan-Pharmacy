// The incoming section's «السجلات» tab: a copy of the web's #puPane-hub
// (ledger4.js lgRenderHub) and the registers it opens, one by one as Saad
// approves them: «سجل الطلبيات» first (ledger.js renderPuMonth). The tabs of
// the section are at the bottom of the phone (Saad, 29/12); the rest is the web's.
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/js.dart';
import '../../core/ledger.dart';
import '../app_state.dart';
import '../web/css.dart';
import 'purchase_month.dart';
import 'purchase_blink.dart';
import 'purchase_unify.dart';
import 'purchase_exp.dart';
import 'purchase_final.dart';
import 'purchase_sum.dart';
import 'purchase_xfer.dart';
import 'purchase_bonus.dart';
import 'purchase_pay.dart';
import 'purchase_returns.dart';

const _mute = Color(0xFF5B6B82), _navy = Color(0xFF0F1C38);

/// LG_HUB: the registers, with the web's icons (icons.js maps its symbols to these).
const hubRegisters = [
  ('month', 'lu_file_text', 'سجل الطلبيات', 'الكشف الشهري والسنوي للحسابات'),
  ('ret', 'lu_undo_2', 'المردود للمذاخر', 'متابعة فواتير المردود'),
  ('unrec', 'lu_pin', 'المردود غير المقطوع', 'ما لم يُقتطع من الكشوف'),
  ('pay', 'lu_credit_card', 'التسديد والحسابات', 'المقبوض والمسدَّد والخصم والأرصدة'),
  ('bonus', 'lu_gift', 'البونص', 'المواد المجانية وربحها'),
  ('blink', 'lu_link', 'سجل ربط البونص', 'ربط البونص المستلم بقوائمه'),
  ('unify', 'lu_puzzle', 'سجل توحيد الوارد', 'توحيد أسماء مواد الوارد وربطها بالمخزن'),
  ('xfer', 'lu_repeat', 'المناقلة بين الصيدليات', 'كشف لكل صيدلية'),
  ('exp', 'lu_trash', 'المنتهي والتالف', 'خسارة ما لم يُبَع'),
  ('sum', 'lu_chart_column', 'جداول الملخص المالي', 'الربح والنمو والحساب الختامي'),
];
const _groups = [
  ('الطلبيات والمردود', ['month', 'ret', 'unrec']),
  ('الحسابات والمناقلة', ['pay', 'xfer']),
  ('البونص والتوحيد', ['bonus', 'blink', 'unify']),
  ('الخسائر والتقارير', ['exp', 'sum']),
];

/// The app's own register, under «الملخص المالي»; not in the web.
const _finalCard = ('final', 'lu_clipboard_list', 'الحسابات الختامية السنوية', 'بيان الدخل: المبيعات والكلفة وصافي الربح');

/// The chevron of a hub card (the web's own path).
const _chevron = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000000" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M15 5l-7 7 7 7"/></svg>';

/// `.tg` / `.tg.warn` / `.tg.bad`.
Widget hubTag(String t, {String kind = 'warn', Key? key}) {
  final (bg, fg) = switch (kind) {
    'bad' => (const Color(0xFFFEE2E2), const Color(0xFFB91C1C)),
    'warn' => (const Color(0xFFFFEDD5), const Color(0xFFC2410C)),
    _ => (const Color(0xFFE2E8F0), const Color(0xFF334155)),
  };
  return Container(
    key: key,
    height: 18,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    alignment: Alignment.center,
    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
    child: Text(t, maxLines: 1, style: css(12, FontWeight.w800, fg, 14)),
  );
}

class PurchaseHub extends StatefulWidget {
  const PurchaseHub({super.key, this.onEdit, this.initial});

  /// The register open at first (puTab('bonus') after a gift list).
  final String? initial;

  /// A list opened from a register: «وارد جديد» with it.
  final VoidCallback? onEdit;

  @override
  State<PurchaseHub> createState() => _PurchaseHubState();
}

class _PurchaseHubState extends State<PurchaseHub> {
  String? _reg;
  int _days = 30;

  @override
  void initState() {
    super.initState();
    _reg = widget.initial;
    Future(() async {
      final n = int.tryParse(await AppScope.read(context).db.getDevice('ret_days') ?? '') ?? 0;
      if (mounted && n >= 1) setState(() => _days = n);
    });
  }

  void _open(String id) => setState(() => _reg = id);

  Widget _card(AppState s, HubBadges b, (String, String, String, String) r, {required bool last}) {
    final (id, icon, title, sub) = r;
    final tag = switch (id) {
      'ret' when b.pending > 0 => hubTag('${b.pending}${b.late > 0 ? ' • ${b.late} متأخر' : ''}', kind: b.late > 0 ? 'bad' : 'warn'),
      'unrec' when b.unrec != 0 => hubTag(fmtNum(b.unrec)),
      'blink' when b.blink > 0 => hubTag(fmtNum(b.blink)),
      'unify' when b.unify > 0 => hubTag(fmtNum(b.unify)),
      _ => null,
    };
    return Box(
      key: Key('hb-card-$id'),
      // 64 with the line under it
      height: last ? 64 : 63,
      color: Colors.white,
      onTap: () => _open(id),
      padding: const EdgeInsets.symmetric(horizontal: 11),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: const Color(0xFFEEF2F8), borderRadius: BorderRadius.circular(11)),
          child: WebIc(icon, size: 24, color: _navy),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(14.72, FontWeight.w700, _navy, 17)),
            const SizedBox(height: 2),
            Text(sub, style: css(12, FontWeight.w400, _mute, 16.8)),
          ]),
        ),
        if (tag != null) ...[const SizedBox(width: 12), tag],
        const SizedBox(width: 12),
        SvgPicture.string(_chevron, width: 18, height: 18, colorFilter: const ColorFilter.mode(_mute, BlendMode.srcIn)),
      ]),
    );
  }

  /// Android's back goes from a register to the list of registers.
  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _reg == null,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) setState(() => _reg = null);
        },
        child: _page(context),
      );

  Widget _page(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data;
    if (d == null) {
      final p = s.purchases;
      final text = p.denied ? 'رفض الخادم القراءة.' : (p.offline ? 'لا يوجد اتصال بالإنترنت.' : (p.failed ? 'تعذّرت القراءة.' : 'جاري التحميل'));
      return Center(child: Text(text, style: css(16, FontWeight.w700, _mute, 24)));
    }
    if (_reg == 'month') return PurchaseMonth();
    if (_reg == 'pay') return PurchasePay();
    if (_reg == 'blink') return PurchaseBlink();
    if (_reg == 'unify') return PurchaseUnify();
    if (_reg == 'xfer') return PurchaseXfer();
    if (_reg == 'exp') return PurchaseExp();
    if (_reg == 'sum') return PurchaseSum();
    if (_reg == 'final') return const PurchaseFinal();
    final owner = s.role?.owner == true && !PurchaseSum.webOnly;
    if (_reg == 'bonus') return PurchaseBonus(onEdit: widget.onEdit);
    if (_reg == 'ret' || _reg == 'unrec') return PurchaseReturns(key: ValueKey(_reg), kind: _reg!, );
    final b = hubBadges(d, now: s.today, days: _days, hasProduct: (id) => s.product(id) != null);
    return ListView(
      key: const Key('hb-list'),
      padding: EdgeInsets.fromLTRB(10, 18, 10, 71.3 + MediaQuery.paddingOf(context).bottom),
      children: [
        for (final (i, (title, ids)) in _groups.indexed) ...[
          if (i > 0) const SizedBox(height: 14),
          // the app's card joins the last group for the manager
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: SizedBox(height: 21, child: Text(title, style: css(14, FontWeight.w800, _mute, 21))),
          ),
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFF718096))),
            child: Column(children: [
              for (final (j, id) in ids.indexed) ...[
                if (j > 0) Container(height: 1, color: const Color(0xFFE5E9F0)),
                _card(s, b, hubRegisters.firstWhere((r) => r.$1 == id), last: j == ids.length - 1 && !(owner && id == 'sum')),
              ],
              if (owner && ids.contains('sum')) ...[
                Container(height: 1, color: const Color(0xFFE5E9F0)),
                _card(s, b, _finalCard, last: true),
              ],
            ]),
          ),
        ],
      ],
    );
  }
}
