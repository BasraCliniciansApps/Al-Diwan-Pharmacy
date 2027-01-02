// app.template.html #homeView: same tiles in the same order.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/customers.dart' show invTotalOf;
import '../../core/js.dart';
import '../../core/needs.dart' show isoDay;
import '../app_state.dart';
import '../theme.dart';
import '../web/overlays.dart';
import '../web/progress.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';
import 'calc.dart';
import 'customers.dart';
import 'doctors.dart';
import 'estimate.dart';
import 'expenses.dart';
import 'inventory.dart';
import 'issued.dart';
import 'labels_screen.dart';
import 'purchases.dart';
import 'register.dart';
import 'sale.dart';
import 'scanner.dart';
import 'settings.dart';
import 'stock.dart';
import 'alerts.dart';
import 'needs.dart';
import 'followups.dart';

class _Tile {
  const _Tile(this.id, this.icon, this.label, this.visible, {this.sub = '', this.colors = _navyTile, this.onTap, this.dark = false, this.badge = 0, this.live});
  /// A badge that counts by itself.
  final ValueListenable<int>? live;
  final int badge;
  final String id, icon, label, sub;
  final bool visible, dark;
  final List<Color> colors;
  final VoidCallback? onTap;
}

const _navyTile = [Color(0xFF2C437A), Color(0xFF172647)];
const _grey = [Color(0xFF9AA3B5), Color(0xFF747E92)];

/// salesTodayTotal; null while the invoices are still coming.
String? _salesToday(AppState s) {
  final day = isoDay(s.today), list = s.invoices.list;
  if (list.isEmpty && s.invoices.loading) return null;
  var total = 0.0;
  for (final b in list) {
    if (truthy(b['issued']) && !truthy(b['cancelled']) && str(b['date']) == day) total += invTotalOf(b);
  }
  return fmtNum(total.round());
}

/// homeSalesTap: the first touch fetches the figure again, a second one within
/// twenty seconds opens the reports.
DateTime _salesArmed = DateTime(0);
Future<void> _salesTap(BuildContext context, AppState s) async {
  if (DateTime.now().isBefore(_salesArmed)) {
    _salesArmed = DateTime(0);
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const IssuedScreen(tab: BillTab.reports)));
    return;
  }
  await s.invoices.refresh();
  _salesArmed = DateTime.now().add(const Duration(seconds: 20));
  if (s.invoices.offline && context.mounted) webToast(context, 'لا يوجد اتصال: يُعرض ما هو محفوظ على الجهاز', ms: 2600);
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static void _open(BuildContext context, Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.role!;
    final owner = r.owner;
    final can = r.can;
    final scanOn = s.scan['on'] != false;
    if (owner && (ModalRoute.of(context)?.isCurrent ?? true)) unawaited(refreshNeedBadge(s));
    if (owner) unawaited(zeroDaysSnapshot(s));
    if (can('followups') && (ModalRoute.of(context)?.isCurrent ?? true)) unawaited(refreshFuBadge(s).then((_) async {
      if (context.mounted) await fuRemind(context, s);
    }));
    void stock([StockFilter f = StockFilter.all, bool search = false]) => _open(context, StockScreen(filter: f, focusSearch: search));

    final main = [
      _Tile('pos', 'tile_pos', 'شاشة البيع', can('sell'), sub: 'بيع سريع', colors: const [Color(0xFFFBBF3C), Color(0xFFC9780F)], dark: true, onTap: r.canSell ? () => _open(context, const SaleScreen()) : null),
      _Tile('bill', 'tile_bill', 'فاتورة', can('sell'), sub: 'إصدار وإدارة الفواتير', colors: const [Color(0xFF26407A), Color(0xFF0E1B3C)], onTap: r.canSell ? () => _open(context, const IssuedScreen()) : null),
    ];
    final square = [
      _Tile('purch', 'tile_purch', 'الوارد', can('purchases'), sub: 'فواتير المذاخر', colors: const [Color(0xFF12968A), Color(0xFF0B5F58)], onTap: can('purchases') ? () => _open(context, const PurchasesScreen()) : null),
      _Tile('stock', 'tile_stock', 'مخزن', can('stockView'), sub: 'الأصناف والكميات', colors: const [Color(0xFF34508F), Color(0xFF1B2C52)], onTap: stock),
    ];
    final small = [
      _Tile('scan', 'tile_scan', 'فاحص المادة', scanOn && can('scan'), onTap: () => openInspector(context)),
      _Tile('cus', 'tile_cus', 'الزبائن', can('customers'), onTap: can('customers') ? () => _open(context, const CustomersScreen()) : null, badge: can('customers') ? s.owingCount(visible: ModalRoute.of(context)?.isCurrent ?? true) : 0),
      _Tile('rxh', 'tile_rxh', 'ركن الأطباء', owner, onTap: owner ? () => openDoctors(context) : null),
      _Tile('inv', 'tile_inv', 'الجرد', can('stockEdit') || can('invList'), onTap: can('stockEdit') || can('invList') ? () => openInventory(context) : null),
      _Tile('alert', 'tile_alert', 'التنبيهات', can('stockView'), onTap: can('stockView') ? () => openAlerts(context) : null, colors: const [Color(0xFFC4504B), Color(0xFF8F2A27)]),
      _Tile('gear', 'tile_gear', 'الإعدادات', owner, onTap: () => _open(context, const SettingsScreen())),
      _Tile('calc', 'tile_calc', 'حاسبة الأسعار', can('stockEdit'), onTap: () => showPriceCalc(context)),
      _Tile('cat', 'tile_cat', 'سجل الأدوية', can('catalog'), onTap: can('catalog') ? () => openRegister(context) : null),
      _Tile('exp', 'tile_exp', 'المصروفات والأرباح', owner, onTap: owner ? () => _open(context, const ExpensesScreen()) : null),
      _Tile('fu', 'tile_fu', 'المتابعات', can('followups'), onTap: can('followups') ? () => openFollowups(context) : null, live: can('followups') ? fuBadge : null),
      _Tile('po', 'tile_po', 'النواقص والطلبية', owner, onTap: owner ? () => openNeeds(context) : null, live: owner ? needBadge : null),
      _Tile('lbl', 'tile_lbl', 'الملصقات', can('stockEdit'), onTap: can('stockEdit') ? () => openLabels(context) : null),
      _Tile('need', 'tile_need', 'تقدير الاحتياج', owner, onTap: owner ? () => openEstimate(context) : null),
      _Tile('ndc', 'tile_ndc', 'حاسبة الاحتياج', owner, onTap: owner ? () => openNeedCalc(context) : null),
      _Tile('xf', 'tile_xf', 'الصلاحية والمناقلة', owner, onTap: owner ? () => openExpiryTransfer(context) : null),
    ];

    final kpi = s.ready ? s.kpis() : null;
    final grid = <Widget>[];
    if (owner) {
      grid.add(_row([for (final t in main) _TileView(t, height: 146, icon: 60, label: 24, radius: 28)], 14));
      grid.add(const SizedBox(height: 14));
      grid.add(_row([for (final t in square) _TileView(t, height: 152, icon: 62, label: 24, radius: 24)], 14));
      for (var i = 0; i < small.length; i += 3) {
        grid.add(const SizedBox(height: 10));
        grid.add(_row([for (final t in small.sublist(i, i + 3)) _TileView(t, height: 104, icon: 42, label: 19, radius: 24)], 10));
      }
    } else {
      // Staff: one square grid of what the role may use.
      final all = [...main, ...square, ...small].where((t) => t.visible).toList();
      grid.add(LayoutBuilder(builder: (context, box) {
        final w = (box.maxWidth - 20) / 3;
        return Wrap(spacing: 10, runSpacing: 10, children: [
          for (final t in all) SizedBox(width: w, child: _TileView(t, height: w, icon: 48, label: 19, radius: 24, showSub: false)),
        ]);
      }));
    }

    return Scaffold(
      body: Column(children: [
        AppHeader(
          title: owner ? 'الرئيسية' : r.name,
          icon: owner ? 'lu_house' : 'lu_user',
        ),
        const PendingBar(),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 28 + MediaQuery.paddingOf(context).bottom),
            children: [
              if (can('stockView')) ...[
                _row([
                  _Kpi('غير متوفر', kpi?.out, const Color(0xFFB91C1C), () => stock(StockFilter.out)),
                  _Kpi('كمية قليلة', kpi?.low, const Color(0xFFC2410C), () => stock(StockFilter.low)),
                  _Kpi('قريب الانتهاء', kpi?.expiring, const Color(0xFFA16207), () => stock(StockFilter.expiring)),
                  if (owner) _Kpi('مبيعات اليوم', _salesToday(s), const Color(0xFF15803D), () => _salesTap(context, s), busy: s.invoices.loading, k: 'kpi-sales'),
                ], 6),
                const SizedBox(height: 18),
              ],
              ...grid,
            ],
          ),
        ),
      ]),
    );
  }

  static Widget _row(List<Widget> children, double gap) => Row(children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(width: gap), Expanded(child: children[i])],
      ]);
}

class _Kpi extends StatelessWidget {
  const _Kpi(this.label, this.value, this.color, this.onTap, {this.busy = false, this.k});
  final String? k;
  final bool busy;
  final String label;
  final Object? value;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        key: k == null ? null : Key(k!),
        onTap: value == null ? null : onTap,
        child: CardRing(
          busy: busy || (value == null && onTap != null && AppScope.of(context).engine.loading),
          child: Opacity(
          opacity: onTap == null ? .5 : 1,
          child: Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE6EAF3)),
              boxShadow: const [BoxShadow(color: Color(0x1F0F1C38), blurRadius: 14, offset: Offset(0, 6))],
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              FittedBox(fit: BoxFit.scaleDown, child: Text(value == null ? '—' : '$value', maxLines: 1, style: ts(20.8, FontWeight.w800, color, 1.15))),
              const SizedBox(height: 2),
              FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: ts(12, FontWeight.w700, textSub, 1.2))),
            ]),
          ),
        ),
        ),
      );
}

class _TileView extends StatelessWidget {
  const _TileView(this.tile, {required this.height, required this.icon, required this.label, required this.radius, this.showSub = true});
  final _Tile tile;
  final double height, icon, label, radius;
  final bool showSub;

  @override
  Widget build(BuildContext context) {
    final on = tile.onTap != null;
    final colors = on ? tile.colors : _grey;
    final fg = on && tile.dark ? const Color(0xFF1A1200) : Colors.white;
    final iconColor = on && tile.colors == _navyTile ? const Color(0xFFF9C14A) : fg;
    return Semantics(
      button: true,
      enabled: on,
      child: GestureDetector(
        key: Key('tile-${tile.id}'),
        onTap: tile.onTap,
        child: Stack(children: [Container(
          width: double.infinity,
          height: height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: const Alignment(-.4, -1), end: const Alignment(.4, 1), colors: colors),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: Colors.white.withValues(alpha: .16)),
            boxShadow: [BoxShadow(color: colors.last.withValues(alpha: on ? .55 : .25), blurRadius: 18, spreadRadius: -6, offset: const Offset(0, 12))],
          ),
          child: CustomPaint(
            painter: _StarPattern(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(
                  width: icon,
                  height: icon,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: tile.dark ? .28 : .2),
                    border: Border.all(color: (on && tile.dark ? const Color(0xFF1A1200) : Colors.white).withValues(alpha: .35)),
                  ),
                  child: Ic(tile.icon, size: icon * .58, color: iconColor),
                ),
                const SizedBox(height: 4),
                FittedBox(fit: BoxFit.scaleDown, child: Text(tile.label, maxLines: 1, style: rq(label, fg))),
                if (showSub && tile.sub.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(tile.sub, maxLines: 1, style: ts(12, FontWeight.w700, fg, 1.3))),
                  ),
              ]),
            ),
          ),
        ),
          if (tile.live != null)
            PositionedDirectional(
              top: 6,
              end: 6,
              child: ValueListenableBuilder<int>(valueListenable: tile.live!, builder: (_, n, _) => n > 0 ? _count(n) : const SizedBox.shrink()),
            ),
          if (tile.badge > 0)
            PositionedDirectional(
              top: 6,
              end: 6,
              child: _count(tile.badge),
            ),
        ]),
      ),
    );
  }

  Widget _count(int n) => Container(
        key: Key('badge-${tile.id}'),
        height: 22,
        constraints: const BoxConstraints(minWidth: 22),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: danger, borderRadius: BorderRadius.circular(11)),
        child: Text('$n', maxLines: 1, style: ts(12, FontWeight.w800, Colors.white, 1.2)),
      );
}

/// Quiet eight-point star in two corners (.home-tile::after).
class _StarPattern extends CustomPainter {
  static const _pts = [Offset(22, 2), Offset(27.7, 10.3), Offset(38, 8), Offset(35.7, 18.3), Offset(42, 22), Offset(35.7, 25.7), Offset(38, 36), Offset(27.7, 33.7), Offset(22, 42), Offset(16.3, 33.7), Offset(6, 36), Offset(8.3, 25.7), Offset(2, 22), Offset(8.3, 18.3), Offset(6, 8), Offset(16.3, 10.3)];

  @override
  void paint(Canvas canvas, Size size) {
    final star = Path()..addPolygon(_pts, true);
    for (var x = 0.0; x < size.width; x += 44) {
      for (var y = 0.0; y < size.height; y += 44) {
        final c = Offset(x + 22, y + 22);
        final near = (c - Offset(size.width, 0)).distance < size.width * .7 || (c - Offset(0, size.height)).distance < size.width * .6;
        if (!near) continue;
        canvas.drawPath(
            star.shift(Offset(x, y)),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1
              ..color = Colors.white.withValues(alpha: .07));
      }
    }
  }

  @override
  bool shouldRepaint(_StarPattern oldDelegate) => false;
}
