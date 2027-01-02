// «تنبيهات الأطباء» (docpage.js docRenderAlertBox): the items doctors asked for.
import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../app_state.dart';
import '../web/css.dart';
import '../web/overlays.dart';
import '../widgets/common.dart' show appConfirm;

const _kinds = {'n': 'طلب توفر لمادة معروضة', 'q': 'طلب مادة غير موجودة في القائمة', 's': 'بحث دون نتيجة', 'x': 'دواء وصفه الطبيب وغير موجود في الصيدلية (عدد مرات الوصف)'};

/// dd/mm/yyyy, kept left to right.
String _day(String at) => RegExp(r'^\d{4}-\d\d-\d\d').hasMatch(at) ? '\u2066${at.substring(8, 10)}/${at.substring(5, 7)}/${at.substring(0, 4)}\u2069' : '';

class DoctorRequests extends StatefulWidget {
  const DoctorRequests({super.key});
  @override
  State<DoctorRequests> createState() => _DoctorRequestsState();
}

class _DoctorRequestsState extends State<DoctorRequests> {
  var _offline = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ok = await AppScope.read(context).docs.refreshRequests();
      if (mounted) setState(() => _offline = !ok);
    });
  }

  Future<void> _delete(List<String> ids, String title, String text) async {
    final docs = AppScope.read(context).docs;
    if (!await appConfirm(context, title: title, text: text, confirm: 'حذف')) return;
    if (!await docs.deleteRequests(ids) && mounted) webToast(context, 'تعذر الحذف: تحقق من الاتصال');
  }

  @override
  Widget build(BuildContext context) {
    final list = AppScope.of(context).docs.requests;
    return ListView(padding: const EdgeInsets.all(14), children: [
      if (_offline) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('لا يوجد اتصال: يُعرض آخر ما قُرئ.', style: css(12, FontWeight.w700, wMute, 18))),
      if (list.isEmpty)
        Padding(padding: const EdgeInsets.symmetric(vertical: 28), child: Text('لا توجد طلبات من الأطباء. تظهر هنا المواد التي يحتاجونها، مرتبة بالأكثر طلباً.', textAlign: TextAlign.center, style: css(14, FontWeight.w700, wMute, 22)))
      else ...[
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('طلبات الأطباء (${fmtNum(list.length)})', style: css(14, FontWeight.w800, wNavy, 21)),
          TextButton(key: const Key('dr-clear'), onPressed: () => _delete([for (final r in list) str(r['id'])], 'مسح كل طلبات الأطباء؟', 'ستُحذف ${fmtNum(list.length)} طلباً نهائياً.'), child: Text('مسح الكل', style: css(12.8, FontWeight.w800, const Color(0xFFB91C1C), 20))),
        ]),
        for (final r in list)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: wLine)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(str(r['name']), style: css(14.2, FontWeight.w800, wNavy, 21)),
                  Text([_kinds[r['kind']] ?? 'طلب', if (intOf(r['qty']) > 0) 'الكمية: ${fmtNum(r['qty'])}', str(r['note']), _day(str(r['at']))].where((x) => x.isNotEmpty).join(' · '), style: css(11.8, FontWeight.w500, wMute, 18)),
                ]),
              ),
              if (intOf(r['count']) > 1) Text('${fmtNum(r['count'])}×', style: css(14, FontWeight.w800, const Color(0xFF15803D), 20)),
              Semantics(
                label: 'حذف',
                button: true,
                child: InkWell(key: Key('dr-del-${r['id']}'), onTap: () => _delete([str(r['id'])], 'حذف هذا الطلب؟', 'سيُحذف الطلب من القائمة.'), child: const SizedBox(width: 40, height: 44, child: Center(child: WebIc('lu_trash', size: 18, color: Color(0xFFB91C1C))))),
              ),
            ]),
          ),
      ],
    ]);
  }
}
