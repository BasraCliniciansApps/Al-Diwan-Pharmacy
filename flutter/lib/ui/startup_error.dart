// Shown when Firebase or the local database cannot be opened.
import 'package:flutter/material.dart';

import 'theme.dart';

class StartupError extends StatelessWidget {
  const StartupError(this.error, {super.key});
  final String error;

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling), child: child!),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: navy,
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('تعذّر تشغيل التطبيق', textAlign: TextAlign.center, style: ts(20, FontWeight.w800, gold)),
                    const SizedBox(height: 12),
                    Text('أغلق التطبيق ثم افتحه من جديد. وإذا تكرر الخطأ فأرسل صورة هذه الشاشة.', textAlign: TextAlign.center, style: ts(15, FontWeight.w500, Colors.white, 1.7)),
                    const SizedBox(height: 16),
                    Text(error, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: ts(11, FontWeight.w400, const Color(0xFFCBD5E1), 1.5)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}
