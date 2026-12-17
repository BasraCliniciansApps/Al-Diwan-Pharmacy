// ignore_for_file: deprecated_member_use
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/legacy.dart';

import 'app.dart';
import 'diagnostics.dart';

final _selftest = Platform.environment['DIWAN_SELFTEST'] == '1';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (_selftest) {
    // وضع فحص آلي بلا واجهة: يكتب النتيجة في ملف ثم يخرج.
    final out = Platform.environment['SELFTEST_OUT'] ?? '${Directory.systemTemp.path}\\diwan_selftest.json';
    final res = await runDiagnostics(goldenPath: Platform.environment['SELFTEST_GOLDEN'], m1Dir: Platform.environment['SELFTEST_M1_DIR']);
    await File(out).writeAsString(const JsonEncoder.withIndent('  ').convert(res));
    exit(res['ok'] == true ? 0 : 1);
  }
  await windowManager.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final w = prefs.getDouble('win.w') ?? 1366, h = prefs.getDouble('win.h') ?? 820;
  final x = prefs.getDouble('win.x'), y = prefs.getDouble('win.y');
  await windowManager.waitUntilReadyToShow(
    WindowOptions(size: Size(w, h), minimumSize: const Size(1000, 640), center: x == null, title: 'صيدلية الديوان (Beta)', titleBarStyle: TitleBarStyle.normal),
    () async {
      if (x != null && y != null) await windowManager.setPosition(Offset(x, y));
      if (prefs.getBool('win.max') ?? false) await windowManager.maximize();
      await windowManager.show();
    },
  );
  windowManager.addListener(_WinSaver(prefs));
  runApp(const ProviderScope(child: DiwanDesktopApp()));
}

/// يحفظ حجم النافذة وموضعها وحالة التكبير.
class _WinSaver with WindowListener {
  _WinSaver(this.p);
  final SharedPreferences p;
  Future<void> _save() async {
    if (await windowManager.isMaximized()) {
      await p.setBool('win.max', true);
      return;
    }
    await p.setBool('win.max', false);
    final s = await windowManager.getSize(), o = await windowManager.getPosition();
    await p.setDouble('win.w', s.width);
    await p.setDouble('win.h', s.height);
    await p.setDouble('win.x', o.dx);
    await p.setDouble('win.y', o.dy);
  }

  @override
  void onWindowResized() => _save();
  @override
  void onWindowMoved() => _save();
  @override
  void onWindowMaximize() => _save();
  @override
  void onWindowUnmaximize() => _save();
}
