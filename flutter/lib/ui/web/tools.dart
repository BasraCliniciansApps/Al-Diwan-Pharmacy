// hdtools.js: the four header buttons of every page (search, scan, bell, «⋯»),
// the search panel and the «⋯» menu.
import '../screens/register.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/stock.dart';
import '../app_state.dart';
import '../screens/calc.dart';
import '../screens/issued.dart';
import '../screens/item_sheet.dart';
import '../screens/purchases.dart';
import '../screens/sale.dart';
import '../screens/sale_missed.dart';
import '../screens/scanner.dart';
import '../screens/settings.dart';
import '../screens/stock.dart';
import 'css.dart';
import 'header.dart';
import 'overlays.dart';
import '../screens/alerts.dart';

void _go(BuildContext context, Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));

void notBuilt(BuildContext context, String name) => webToast(context, '«$name» لم تُبنَ بعد في التطبيق', kind: SheetKind.warning);

/// The buttons in the order of the brand row, right to left.
List<Widget> headerTools(BuildContext context) {
  final s = AppScope.of(context);
  if (s.role == null) return const [];
  return [
    if (s.can('stockView')) WebHeaderButton(icon: 'hd_search', label: 'بحث شامل', onTap: () => showGlobalSearch(context)),
    if (s.can('scan')) WebHeaderButton(icon: 'hd_scan', label: 'مسح باركود', onTap: () => openInspector(context)),
    if (s.can('stockView')) WebHeaderButton(icon: 'hd_bell', label: 'التنبيهات', badge: s.ready ? s.kpis().alerts : 0, onTap: () => openAlerts(context)),
    WebHeaderButton(icon: 'hd_more', label: 'القائمة', onTap: () => showHeaderMenu(context)),
  ];
}

/// «الرئيسية» and signing out leave page by page, so that each form's own guard
/// has its say: the walk stops at the first page that will not go at once (it
/// asks, or it is saving). Returns true when the home page is reached.
Future<bool> leaveToHome(NavigatorState navigator) async {
  while (true) {
    Route<dynamic>? top;
    navigator.popUntil((r) {
      top = r;
      return true;
    });
    final route = top!;
    if (route.isFirst) return true;
    if (route.popDisposition != RoutePopDisposition.doNotPop) {
      navigator.pop();
    } else {
      await navigator.maybePop();
      if (route.isActive) return false;
    }
  }
}

/// hdMore: the pages this account may open, and signing out.
Future<void> showHeaderMenu(BuildContext context) {
  final s = AppScope.read(context);
  final navigator = Navigator.of(context);
  final owner = s.isOwner;
  bool can(String p) => s.can(p);
  return webMenu(context, [
    MenuItem('الرئيسية', 'hd_home', () => unawaited(leaveToHome(navigator))),
    if (can('sell')) MenuItem('الفواتير', 'hd_bill', () => _go(context, const IssuedScreen())),
    if (can('stockView')) MenuItem('المخزن', 'hd_box', () => _go(context, const StockScreen())),
    if (can('purchases')) MenuItem('الوارد', 'hd_cart', () => _go(context, const PurchasesScreen())),
    if (can('catalog')) MenuItem('سجل الأدوية', 'hd_list', () => _go(context, const RegisterScreen())),
    if (can('sell')) MenuItem('بيع سريع', 'hd_flash', () => _go(context, const SaleScreen())),
    if (can('sell') || owner) MenuItem('تبادل واتساب', 'hd_share', () => notBuilt(context, 'تبادل واتساب')),
    if (owner || can('invList')) MenuItem('الجرد', 'hd_inv', () => notBuilt(context, 'الجرد')),
    if (can('stockEdit')) MenuItem('حاسبة الأسعار', 'hd_calc', () => showPriceCalc(context)),
    if (owner || can('doseCalc')) MenuItem('حاسبة الجرعات', 'hd_calc', () => notBuilt(context, 'حاسبة الجرعات')),
    if (can('sell')) MenuItem('طلب غير متوفر', 'hd_search', () => _go(context, MissedPage(actions: const []))),
    if (owner) MenuItem('لوحة المبيعات', 'hd_bill', () => notBuilt(context, 'لوحة المبيعات')),
    // the web hides it from staff; here it holds this phone's printer
    MenuItem('الإعدادات', 'hd_gear', () => _go(context, const SettingsScreen())),
    MenuItem('مركز المعلومات', 'hd_info', () => notBuilt(context, 'مركز المعلومات')),
  ], onSignOut: () async {
    if (await webSheet(context, kind: SheetKind.danger, title: 'تسجيل الخروج؟', confirm: 'تسجيل الخروج', cancel: 'رجوع') != 'ok') return;
    if (await leaveToHome(navigator)) await s.logout();
  });
}

/// hdSearch: the panel that drops from the top.
Future<void> showGlobalSearch(BuildContext context) async {
  final id = await showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'إغلاق',
    barrierColor: const Color(0x73000000),
    transitionDuration: const Duration(milliseconds: 200),
    transitionBuilder: (c, a, _, child) => SlideTransition(position: Tween(begin: const Offset(0, -1), end: Offset.zero).animate(a), child: child),
    pageBuilder: (c, _, _) => const _SearchPanel(),
  );
  if (id != null && context.mounted) await showItemSheet(context, id);
}

class _SearchPanel extends StatefulWidget {
  const _SearchPanel();
  @override
  State<_SearchPanel> createState() => _SearchPanelState();
}

class _SearchPanelState extends State<_SearchPanel> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Widget _hint(String text) => Padding(padding: const EdgeInsets.all(14), child: Text(text, textAlign: TextAlign.center, style: css(13, FontWeight.w400, wMute, 22)));

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final q = _q.text.trim();
    final found = q.isEmpty ? const <Json>[] : s.search(q).where((p) => p['arch'] != true).toList();
    final top = found.take(40).toList();
    return Align(
      alignment: Alignment.topCenter,
      child: Material(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .8),
          child: Padding(
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                height: 69,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEEEEE)))),
                child: Row(children: [
                  const WebIc('hd_search', size: 20, color: Color(0xFF222222)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const Key('global-q'),
                      controller: _q,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() {}),
                      style: css(16, FontWeight.w500, const Color(0xFF222222)),
                      decoration: InputDecoration(isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 10), border: InputBorder.none, hintText: 'اسم تجاري أو علمي أو باركود', hintStyle: css(16, FontWeight.w500, const Color(0xFF757575))),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Box(width: 30, height: 30, color: const Color(0xFFF1F1F1), radius: 15, label: 'إغلاق', onTap: () => Navigator.pop(context), child: const WebIc('lu_x', size: 16, color: Color(0xFF222222))),
                ]),
              ),
              Flexible(
                child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(8, 6, 8, 12), children: [
                  if (q.isEmpty) _hint('ابحث عن أي مادة ثم اضغط عليها لعرض تفاصيلها.') else if (top.isEmpty) _hint('لا توجد نتائج مطابقة.'),
                  for (final p in top)
                    GestureDetector(
                      key: Key('global-${jsStr(p['id'])}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.pop(context, jsStr(p['id'])),
                      child: Container(
                        height: 52,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFF0F0F0)))),
                        child: Row(children: [
                          Expanded(
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(str(p['name']), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: css(14, FontWeight.w700, Colors.black, 17)),
                              Text([str(p['activeIngredient']), str(p['brand'])].where((x) => x.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: css(12, FontWeight.w400, const Color(0xFF888888), 14)),
                            ]),
                          ),
                          const SizedBox(width: 10),
                          Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                            Text(fmtNum(p['price']), style: css(13.33, FontWeight.w700, Colors.black, 17)),
                            Text(isInStock(p) ? 'متوفر' : 'غير متوفر', style: css(12, FontWeight.w400, isInStock(p) ? const Color(0xFF1A8A4A) : const Color(0xFFC0392B), 14)),
                          ]),
                        ]),
                      ),
                    ),
                  if (found.length > top.length) _hint('يوجد ${fmtNum(found.length - top.length)} نتيجة إضافية، حدّد البحث أكثر.'),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
