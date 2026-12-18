import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'providers.dart';

class NavItem {
  const NavItem(this.path, this.label, this.icon, {this.phase});
  final String path, label;
  final IconData icon;
  final String? phase; // عناصر لم تُبنَ بعد
}

const navItems = <NavItem>[
  NavItem('/home', 'الرئيسية', LucideIcons.house),
  NavItem('/pos', 'البيع', LucideIcons.shoppingCart),
  NavItem('/stock', 'المخزن', LucideIcons.package),
  NavItem('/alerts', 'التنبيهات', LucideIcons.bell),
  NavItem('/purch', 'الوارد', LucideIcons.truck),
  NavItem('/needs', 'النواقص', LucideIcons.shoppingBasket),
  NavItem('/followups', 'المتابعات', LucideIcons.bellRing),
  NavItem('/registry', 'سجل الأدوية', LucideIcons.clipboardList),
  NavItem('/count', 'الجرد', LucideIcons.listChecks),
  NavItem('/bills', 'الفواتير', LucideIcons.fileText),
  NavItem('/expenses', 'المصروفات والأرباح', LucideIcons.wallet),
  NavItem('/customers', 'الزبائن', LucideIcons.users),
  NavItem('/compare', 'مقارنة الأرقام', LucideIcons.scale),
];

String titleOf(String loc) {
  for (final n in navItems) {
    if (loc.startsWith(n.path)) return n.label;
  }
  return 'صيدلية الديوان';
}

/// الإطار الدائم: شريط جانبي (يمين) + ترويسة + المحتوى. يتكيّف مع 3:2 و16:9.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.child, required this.location});
  final Widget child;
  final String location;
  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final _buf = StringBuffer();
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// قارئ باركود USB (يكتب كلوحة مفاتيح): يلتقط التسلسل السريع المنتهي بـ Enter دون الحاجة لتركيز حقل.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final focus = FocusManager.instance.primaryFocus?.context?.widget;
    final typing = focus is EditableText;
    final now = DateTime.now();
    if (now.difference(_last).inMilliseconds > 120) _buf.clear();
    _last = now;
    if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final code = _buf.toString();
      _buf.clear();
      if (!typing && code.length >= 6) {
        final loc = GoRouterState.of(context).uri.path;
        if (loc.startsWith('/pos')) {
          context.go('/pos?b=${Uri.encodeQueryComponent(code)}&t=${now.millisecondsSinceEpoch}');
          return true;
        }
        final u = '/stock?q=${Uri.encodeQueryComponent(code)}&t=${now.millisecondsSinceEpoch}';
        loc.startsWith('/stock') ? context.go(u) : context.push(u);
        return true;
      }
      return false;
    }
    final ch = e.character;
    if (ch != null && ch.length == 1 && RegExp(r'[A-Za-z0-9\-]').hasMatch(ch)) _buf.write(ch);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).value;
    final cat = ref.watch(catalogProvider).value;
    final syncing = ref.watch(syncingProvider);
    final w = MediaQuery.sizeOf(context).width;
    final compact = w < 1180;
    return Scaffold(
      body: Row(children: [
        _Sidebar(location: widget.location, compact: compact, userName: user?.displayName ?? ''),
        Expanded(
          child: Column(children: [
            _Header(title: titleOf(widget.location), syncedAt: cat?.syncedAt, syncing: syncing, error: cat?.error),
            Expanded(child: widget.child),
          ]),
        ),
      ]),
    );
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.location, required this.compact, required this.userName});
  final String location, userName;
  final bool compact;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      width: compact ? 72 : 208,
      color: DiwanColors.navy,
      child: SafeArea(
        child: Column(children: [
          const SizedBox(height: 14),
          ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.asset('images/logo.jpg', package: 'diwan_ui', width: compact ? 40 : 52, height: compact ? 40 : 52)),
          if (!compact) ...[
            const SizedBox(height: 8),
            Text('صيدلية الديوان', style: ruqaa(size: 20, color: DiwanColors.gold)),
            Text('نسخة الحاسوب التجريبية', style: TextStyle(color: DiwanColors.darkTextSub, fontSize: 11)),
          ],
          const SizedBox(height: 12),
          Expanded(
            child: ListView(padding: const EdgeInsets.symmetric(horizontal: 8), children: [
              for (final n in navItems) _item(context, n),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => ref.read(sessionProvider.notifier).signOut(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                child: Row(mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
                  const Icon(LucideIcons.logOut, size: 18, color: DiwanColors.slateText),
                  if (!compact) ...[const SizedBox(width: 10), Expanded(child: Text(userName.isEmpty ? 'خروج' : 'خروج — $userName', overflow: TextOverflow.ellipsis, style: const TextStyle(color: DiwanColors.slateText, fontSize: 13)))],
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _item(BuildContext context, NavItem n) {
    final sel = location.startsWith(n.path);
    final disabled = n.phase != null;
    final fg = sel ? DiwanColors.gold : (disabled ? const Color(0xFF6C7A99) : DiwanColors.slateText);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Tooltip(
        message: disabled ? '${n.label} — تُبنى في ${n.phase}' : n.label,
        child: Material(
          color: sel ? DiwanColors.navySoft : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: disabled ? null : () => context.go(n.path),
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: sel ? const BoxDecoration(border: Border(right: BorderSide(color: DiwanColors.gold, width: 3))) : null,
              child: Row(mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
                Icon(n.icon, size: 19, color: fg),
                if (!compact) ...[
                  const SizedBox(width: 12),
                  Expanded(child: Text(n.label, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 14))),
                  if (disabled) Text(n.phase!, style: const TextStyle(color: Color(0xFF6C7A99), fontSize: 11)),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.title, required this.syncedAt, required this.syncing, this.error});
  final String title;
  final DateTime? syncedAt;
  final bool syncing;
  final String? error;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canBack = context.canPop();
    String ago() {
      if (syncing) return 'جارٍ التحديث...';
      if (syncedAt == null || syncedAt!.millisecondsSinceEpoch == 0) return 'من الكاش المحلي';
      final m = DateTime.now().difference(syncedAt!).inMinutes;
      return m < 1 ? 'حُدّثت الآن' : 'آخر تحديث قبل $m د';
    }

    return Container(
      decoration: const BoxDecoration(
        color: DiwanColors.navy,
        border: Border(bottom: BorderSide(color: DiwanColors.gold, width: 2)),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const DiwanProgressBar(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(children: [
            if (canBack) ...[
              IconButton(tooltip: 'رجوع', onPressed: () => context.pop(), icon: const Icon(LucideIcons.arrowRight, color: DiwanColors.slateText)),
              const SizedBox(width: 4),
            ],
            Text(title, style: ruqaa(size: 22, color: DiwanColors.slateText)),
            const Spacer(),
            if (error != null)
              Tooltip(message: error!, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(LucideIcons.wifiOff, size: 18, color: DiwanColors.gold))),
            Text(ago(), style: TextStyle(color: DiwanColors.darkTextSub, fontSize: 12)),
            const SizedBox(width: 6),
            IconButton(
              tooltip: 'تحديث البيانات',
              onPressed: syncing ? null : () => ref.read(catalogProvider.notifier).sync(manual: true),
              icon: const Icon(LucideIcons.refreshCw, size: 18, color: DiwanColors.gold),
            ),
          ]),
        ),
      ]),
    );
  }
}
