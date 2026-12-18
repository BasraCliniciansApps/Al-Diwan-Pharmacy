import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_js/flutter_js.dart';

/// واجهة المنطق المالي. اليوم: ملفات الويب نفسها داخل QuickJS. لاحقاً: تنفيذ Dart بنفس الواجهة.
abstract class FinanceEngine {
  /// يشغّل ملف الحالات المرجعية ويعيد JSON نصياً.
  String runParityCases();
  void dispose();
}

class QuickJsFinanceEngine implements FinanceEngine {
  QuickJsFinanceEngine._(this._js);
  final JavascriptRuntime _js;

  static const logicFiles = ['_shim.js', 'seed.js', 'data.js', 'invoice.js', 'sellpop.js', 'pos.js', 'purchase.js', 'admin.js', 'expenses.js', 'ledger.js', 'ledger2.js', 'ledger3.js', 'ledger4.js', 'ledger5.js', 'blink.js', 'unify.js', 'pullrep.js', '_cases.js', '_m1.js', '_m2.js', '_m3.js', 'smartpo.js', 'needs.js', 'followups.js', 'catalog.js', 'taxonomy.js', 'count.js', 'labels.js', 'purchase-xlsx.js', 'customers.js', '_m4.js', '_m5.js', '_m6.js', '_m7.js', '_m8.js', '_m9.js', '_m10.js', '_m11.js'];

  /// يحمّل ملفات المنطق من أصول الحزمة كما هي (بلا أي تعديل).
  static Future<QuickJsFinanceEngine> load() async {
    final js = getJavascriptRuntime(forceJavascriptCoreOnAndroid: false);
    for (final f in logicFiles) {
      final src = await rootBundle.loadString('packages/diwan_core/assets/logic/$f');
      final r = js.evaluate(src, sourceUrl: f);
      if (r.isError) throw StateError('QuickJS: $f → ${r.stringResult}');
    }
    // المحرك على ويندوز لا يعرف المنطقة الزمنية للجهاز (انظر __tz في _shim.js).
    js.evaluate('__tz(${DateTime.now().timeZoneOffset.inMinutes})');
    return QuickJsFinanceEngine._(js);
  }

  @override
  String runParityCases() {
    final r = _js.evaluate('__runCases()');
    if (r.isError) throw StateError('QuickJS: ${r.stringResult}');
    return r.stringResult;
  }

  /// يقيّم تعبيراً ويعيد ناتجه نصاً (يرمي عند الخطأ).
  String eval(String code) {
    final r = _js.evaluate(code);
    if (r.isError) throw StateError('QuickJS: ${r.stringResult}');
    return r.stringResult;
  }

  /// ينفّذ مهام الوعود المعلّقة (async/await داخل منطق الويب) حتى تفرغ.
  void pump() {
    for (var i = 0; i < 200; i++) {
      final r = _js.executePendingJob();
      if (r == 0 || r == null) break;
    }
  }

  @override
  void dispose() => _js.dispose();
}
