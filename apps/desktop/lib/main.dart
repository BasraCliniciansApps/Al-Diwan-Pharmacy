import 'dart:convert';
import 'dart:io';

import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'diagnostics.dart';
import 'screens/login_screen.dart';
import 'providers.dart';

final _selftest = Platform.environment['DIWAN_SELFTEST'] == '1';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (_selftest) {
    // وضع فحص آلي بلا واجهة: يكتب النتيجة في ملف ثم يخرج.
    final out = Platform.environment['SELFTEST_OUT'] ?? '${Directory.systemTemp.path}\\diwan_selftest.json';
    final golden = Platform.environment['SELFTEST_GOLDEN'];
    final res = await runDiagnostics(goldenPath: golden);
    await File(out).writeAsString(const JsonEncoder.withIndent('  ').convert(res));
    exit(res['ok'] == true ? 0 : 1);
  }
  runApp(const ProviderScope(child: DiwanDesktopApp()));
}

class DiwanDesktopApp extends ConsumerWidget {
  const DiwanDesktopApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'صيدلية الديوان (Beta)',
      debugShowCheckedModeBanner: false,
      theme: buildDiwanTheme(Brightness.light),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: diwanAppBuilder,
      home: const _Gate(),
    );
  }
}

class _Gate extends ConsumerWidget {
  const _Gate();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(profileProvider);
    return p.when(
      loading: () => const LoginScreen(),
      error: (_, _) => const LoginScreen(),
      data: (u) => u == null ? const LoginScreen() : DiagnosticsScreen(profile: u),
    );
  }
}

