import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'screens/home.dart';
import 'screens/login.dart';
import 'screens/purchase_import.dart' show ImportShare;
import 'screens/purchases.dart' show PurchasesScreen, PuTab;
import 'web/overlays.dart' show webToast;
import 'theme.dart';

class DiwanApp extends StatefulWidget {
  const DiwanApp(this.state, {super.key});
  final AppState state;
  @override
  State<DiwanApp> createState() => _DiwanAppState();
}

class _DiwanAppState extends State<DiwanApp> with WidgetsBindingObserver {
  final _nav = GlobalKey<NavigatorState>();
  String? _uid;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.state.addListener(_onState);
    _uid = widget.state.role?.uid;
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(widget.state.loadReference()));
    // «استيراد فاتورة المذخر»: a picture or PDF shared to the app (WhatsApp, files)
    ImportShare.listen(_sharedFile);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final p = await ImportShare.take();
      if (p != null) _sharedFile(p);
    });
  }

  void _sharedFile(String path) {
    ImportShare.file.value = path;
    _deliver();
  }

  /// The shared file to «وارد جديد»: the incoming section opened on it, or,
  /// when it is open under another page, a word to go back to it. It waits
  /// for a signed-in account that may see the incoming section.
  void _deliver() {
    final s = widget.state, nav = _nav.currentState;
    if (ImportShare.file.value == null || nav == null || s.role == null || !s.can('purchases')) return;
    if (ImportShare.screens > 0) {
      // the open section turns to «وارد جديد» by itself
      if (ImportShare.onScreen?.call() == false) {
        final ctx = nav.overlay?.context;
        if (ctx != null) webToast(ctx, 'وصلت فاتورة مشتركة: ارجع إلى «وارد جديد» لمراجعتها', ms: 3500);
      }
      return;
    }
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const PurchasesScreen(tab: PuTab.add))));
  }

  /// Signing out or changing account closes every open page and dialog.
  void _onState() {
    final uid = widget.state.role?.uid;
    if (uid != _uid) {
      if (_uid != null) _nav.currentState?.popUntil((r) => r.isFirst);
      _uid = uid;
      // signed in with a shared invoice waiting
      if (uid != null && ImportShare.file.value != null) WidgetsBinding.instance.addPostFrameCallback((_) => _deliver());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) {
      _paused = true;
      widget.state.pause();
    } else if (s == AppLifecycleState.resumed && _paused) {
      // only after a real trip to the background, not after a permission dialog
      _paused = false;
      unawaited(widget.state.resume());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.state.removeListener(_onState);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
        state: widget.state,
        child: MaterialApp(
          title: 'ديوان الجديد',
          debugShowCheckedModeBanner: false,
          theme: appTheme(),
          navigatorKey: _nav,
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light,
            child: MediaQuery(
              // The layout is fixed: the phone's font size does not change it.
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling, boldText: false),
              child: Directionality(textDirection: TextDirection.rtl, child: child!),
            ),
          ),
          home: const _Root(),
        ),
      );
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (s.booting) {
      return Scaffold(
        backgroundColor: navy,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ClipRRect(borderRadius: BorderRadius.circular(20), child: Image.asset('assets/images/logo.jpg', width: 96, height: 96)),
            const SizedBox(height: 12),
            Text('صيدلية الديوان', style: rq(30, gold)),
          ]),
        ),
      );
    }
    return s.role == null ? const LoginScreen() : const HomeScreen();
  }
}
