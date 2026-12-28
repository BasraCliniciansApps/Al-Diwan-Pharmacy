import 'package:flutter/material.dart';

import '../app_state.dart';
import '../selling.dart';
import '../web/tools.dart' show leaveToHome;
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';
import 'print.dart';

/// dd/mm/yyyy h:mm ص/م (the web's unified format).
String stamp(int ms) {
  if (ms <= 0) return 'لم يُحمَّل بعد';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${two(d.day)}/${two(d.month)}/${d.year} $h:${two(d.minute)} ${d.hour < 12 ? 'ص' : 'م'}';
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          Text(k, maxLines: 1, style: ts(14, FontWeight.w700, textSub)),
          const SizedBox(width: 12),
          Expanded(child: Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: ts(14, FontWeight.w800, navy))),
        ]),
      );

  Widget _box(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _switch(String label, Key key, bool value, ValueChanged<bool> onChanged) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(children: [
          Expanded(child: Text(label, style: ts(13.5, FontWeight.w700, navy))),
          Switch(key: key, value: value, onChanged: onChanged),
        ]),
      );

  Future<void> _reload(BuildContext context) async {
    final s = AppScope.read(context);
    if (!await appConfirm(context, title: 'تحديث كامل؟', text: 'ستُقرأ كل الأصناف من السحابة من جديد.', confirm: 'تحديث')) return;
    final ok = await s.fullReload();
    if (context.mounted) appToast(context, ok ? 'تم التحديث' : 'تعذر التحديث، بقيت البيانات المحفوظة');
  }

  Future<void> _logout(BuildContext context) async {
    final s = AppScope.read(context);
    final n = s.outbox.pendingCount;
    final text = n == 0 ? null : '${opsCount(n)} لم تُرسل بعد. ستبقى على هذا الهاتف وتُرسل عندما يسجّل صاحبها الدخول من جديد.';
    if (!await appConfirm(context, title: 'تسجيل الخروج؟', text: text, confirm: 'نعم، خروج') || !context.mounted) return;
    // a form left open under this page asks before it is thrown away
    if (await leaveToHome(Navigator.of(context))) await s.logout();
  }

  Future<void> _selling(BuildContext context, bool on) async {
    final s = AppScope.read(context);
    final ok = on
        ? await appConfirm(context, title: 'تفعيل البيع وتعديل المخزون؟', text: 'سيكتب هذا التطبيق فواتير حقيقية ويخصم من مخزن الصيدلية الفعلي.\nويسمح للمدير ولمن يملك تعديل المخزون باستلام الكميات وتصحيح الأرصدة وتعديل السعر والباركود، ويسمح للمدير بتسديد المذاخر وإدخال قوائم الشراء.\nلا تحتاج مبيعاته إلى ملف واتساب، فلا تُدخلها مرة ثانية في التطبيق الحالي، وإلا خُصمت مرتين.\nلا تفعّله على هاتف يعمل بوضع واتساب أو المزامنة عبر الحاسوب، ولا على هاتف بلا إنترنت.\nفعّله على هذا الهاتف؟', confirm: 'تفعيل')
        : await appConfirm(context, title: 'إيقاف البيع وتعديل المخزون؟', text: 'لن يُصدر هذا الهاتف فواتير جديدة ولن يعدّل المخزون. ما صدر وينتظر الإرسال يُرسل كالمعتاد.', confirm: 'إيقاف');
    if (!ok) return;
    try {
      await s.busy(() => s.setSelling(on));
    } on Refused catch (e) {
      if (context.mounted) await appNotice(context, title: 'تعذّر التغيير', text: e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.role;
    final e = s.engine;
    final state = e.errors.isNotEmpty ? 'خطأ في المزامنة' : (e.offline ? 'بدون إنترنت' : (e.loading ? 'جاري التحميل' : 'متزامن'));
    return Scaffold(
      body: Column(children: [
        const AppHeader(title: 'الإعدادات', icon: 'lu_settings'),
        Expanded(
          child: ListView(padding: EdgeInsets.fromLTRB(16, 14, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
            _box([
              _row('الحساب', r == null ? '' : (r.owner ? 'المدير' : r.name)),
              _row('الدور', r == null ? '' : (r.owner ? 'صاحب الصيدلية' : 'موظف')),
            ]),
            _box([
              Row(children: [const SyncDot(), const SizedBox(width: 8), Text(state, style: ts(14, FontWeight.w800, navy))]),
              _row('آخر تحديث كامل', stamp(e.lastFull)),
              _row('عدد الأصناف', '${s.products.length}'),
              const SizedBox(height: 6),
              AppButton('تحديث كامل', icon: 'lu_refresh_cw', onTap: e.loading ? null : () => _reload(context)),
            ]),
            if (r != null && r.owner)
              _box([
                SizedBox(
                  height: 44,
                  child: Row(children: [
                    Expanded(child: Text('البيع وتعديل المخزون', maxLines: 1, style: ts(15, FontWeight.w800, navy))),
                    Switch(key: const Key('selling-switch'), value: s.sellingOn, onChanged: (v) => _selling(context, v)),
                  ]),
                ),
                Text('خاص بهذا الهاتف. تصل مبيعاته إلى المدير عبر الإنترنت، ولا يرسل ملفات واتساب. ويشمل ذلك تسجيل دفعات الآجل وتسديد القوائم والمذاخر وإدخال القوائم واستلام الكميات وتصحيح الأرصدة.', style: ts(12.5, FontWeight.w700, textSub, 1.6)),
              ]),
            if (r != null && r.owner)
              _box([
                Text('البيع فوق المتوفر (لهذا الهاتف)', style: ts(15, FontWeight.w800, navy)),
                _switch('منع البيع فوق المتوفر للمواد المجرودة', const Key('sg-on'), s.sgOn, (v) => s.setGuard(on: v)),
                _switch('السماح للمدير بالتجاوز بتأكيد', const Key('sg-own'), s.sgOwnOver, (v) => s.setGuard(ownOver: v)),
                const SizedBox(height: 6),
                Text('تنبيه النفاد عند بقاء هذا العدد أو أقل', style: ts(13, FontWeight.w700, textSub)),
                const SizedBox(height: 6),
                TextFormField(
                  key: const Key('sg-alert'),
                  initialValue: '${s.sgAlert}',
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  onChanged: (v) {
                    final n = int.tryParse(v.trim());
                    if (n != null && n >= 0) s.setGuard(alert: n);
                  },
                  style: ts(16, FontWeight.w800, navy),
                  decoration: InputDecoration(isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                ),
              ]),
            _box([
              AppButton('إعدادات الطباعة', key: const Key('print-settings'), color: soft, textColor: navy, onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PrintSettingsScreen()))),
            ]),
            _box([
              Text('حذف المواد وتعديل قوائم الشراء ومردودها وقوائم الجرد تبقى في التطبيق الحالي.', style: ts(13, FontWeight.w700, textSub, 1.6)),
            ]),
            AppButton('تسجيل الخروج', icon: 'lu_log_out', color: const Color(0xFFFEE2E2), textColor: const Color(0xFFB91C1C), onTap: () => _logout(context)),
            const SizedBox(height: 14),
            Text('الإصدار ${s.version}', textAlign: TextAlign.center, style: ts(12, FontWeight.w500, textSub)),
          ]),
        ),
      ]),
    );
  }
}
