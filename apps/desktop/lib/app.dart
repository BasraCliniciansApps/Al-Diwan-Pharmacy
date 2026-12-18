import 'dart:io';

import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'pages/alerts_page.dart';
import 'pages/compare_page.dart';
import 'pages/home_page.dart';
import 'pages/stock_page.dart';
import 'pages/bills_page.dart';
import 'pages/pos_page.dart';
import 'pages/purch_page.dart';
import 'pages/needs_page.dart';
import 'pages/count_page.dart';
import 'pages/customers_page.dart';
import 'pages/expenses_page.dart';
import 'pages/followups_page.dart';
import 'pages/registry_page.dart';
import 'providers.dart';
import 'screens/login_screen.dart';
import 'shell.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ValueNotifier<int>(0);
  ref.listen(sessionProvider, (_, _) => auth.value++);
  ref.onDispose(auth.dispose);
  return GoRouter(
    initialLocation: kFixtureDir != null ? (Platform.environment['DIWAN_ROUTE'] ?? '/home') : '/home',
    refreshListenable: auth,
    redirect: (context, state) {
      final s = ref.read(sessionProvider);
      if (s.isLoading) return '/splash';
      final loggedIn = s.value != null;
      if (!loggedIn && state.uri.path != '/login') return '/login';
      if (loggedIn && (state.uri.path == '/login' || state.uri.path == '/splash')) return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const Scaffold(backgroundColor: DiwanColors.navy, body: Center(child: CircularProgressIndicator(color: DiwanColors.gold)))),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      ShellRoute(
        builder: (context, state, child) => AppShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/home', builder: (_, _) => const HomePage()),
          GoRoute(
            path: '/stock',
            builder: (_, s) => StockPage(
              key: ValueKey(s.uri.queryParameters['t'] ?? ''),
              tab: s.uri.queryParameters['tab'] ?? 'all',
              query: s.uri.queryParameters['q'] ?? '',
              openId: int.tryParse(s.uri.queryParameters['id'] ?? ''),
            ),
          ),
          GoRoute(path: '/bills', builder: (_, _) => const BillsPage()),
          GoRoute(path: '/purch', builder: (_, s) => PurchPage(tab: int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0, records: s.uri.queryParameters['sec'] ?? 'month')),
          GoRoute(path: '/pos', builder: (_, s) => PosPage(scan: s.uri.queryParameters['b'], scanT: s.uri.queryParameters['t'])),
          GoRoute(path: '/alerts', builder: (_, s) => AlertsPage(filter: s.uri.queryParameters['f'] ?? 'all')),
          GoRoute(path: '/needs', builder: (_, s) => NeedsPage(tab: int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0)),
          GoRoute(path: '/count', builder: (_, s) => CountPage(open: int.tryParse(s.uri.queryParameters['open'] ?? ''))),
          GoRoute(path: '/registry', builder: (_, s) => RegistryPage(edit: int.tryParse(s.uri.queryParameters['edit'] ?? ''), labels: s.uri.queryParameters['labels'] != null)),
          GoRoute(path: '/followups', builder: (_, s) => FollowupsPage(tab: int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0)),
          GoRoute(path: '/expenses', builder: (_, s) => ExpensesPage(open: s.uri.queryParameters['tab'])),
          GoRoute(path: '/customers', builder: (_, s) => CustomersPage(open: int.tryParse(s.uri.queryParameters['open'] ?? ''))),
          GoRoute(path: '/compare', builder: (_, _) => const ComparePage()),
        ],
      ),
    ],
  );
});

class DiwanDesktopApp extends ConsumerWidget {
  const DiwanDesktopApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'صيدلية الديوان (Beta)',
      debugShowCheckedModeBanner: false,
      theme: buildDiwanTheme(Brightness.light),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: diwanAppBuilder,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
