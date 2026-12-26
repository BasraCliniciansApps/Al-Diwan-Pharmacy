import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';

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

  Future<void> _reload(BuildContext context) async {
    final s = AppScope.read(context);
    if (!await appConfirm(context, title: 'تحديث كامل؟', text: 'ستُقرأ كل الأصناف من السحابة من جديد.', confirm: 'تحديث')) return;
    final ok = await s.fullReload();
    if (context.mounted) appToast(context, ok ? 'تم التحديث' : 'تعذر التحديث، بقيت البيانات المحفوظة');
  }

  Future<void> _logout(BuildContext context) async {
    final s = AppScope.read(context);
    if (!await appConfirm(context, title: 'تسجيل الخروج؟', confirm: 'نعم، خروج')) return;
    await s.logout();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.role;
    final e = s.engine;
    final state = e.errors.isNotEmpty ? 'خطأ في المزامنة' : (e.offline ? 'بدون إنترنت' : (e.loading ? 'جاري التحميل' : 'متزامن'));
    return Scaffold(
      body: Column(children: [
        const AppHeader(title: 'الإعدادات', icon: 'lu_settings', brand: false),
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
            _box([
              Text('هذا الإصدار للاطلاع فقط على الأسعار والمخزون وتواريخ النفاذ.', style: ts(13.5, FontWeight.w700, navy, 1.6)),
              Text('البيع والتعديل يبقيان في التطبيق الحالي.', style: ts(13.5, FontWeight.w700, textSub, 1.6)),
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
