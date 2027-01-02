// «الإدخال السريع» on the two item forms (quick.js qkInit, qkApply): what it
// fills as the name is typed, and this phone's switches for it.
import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/new_item.dart';
import '../../core/quick.dart';
import '../app_state.dart';
import '../web/css.dart';
import '../web/switch.dart';

const _labels = {
  'form': ('الشكل الدوائي تلقائياً', 'من الاسم والعبوة، مثل Tablet أو Gummies'),
  'dept': ('القسم والتصنيف تلقائياً', 'يُقترحان من اسم الدواء (للصنف الجديد)'),
  'like': ('تعبئة الشركة والمادة الفعالة', 'من مادة مشابهة بالاسم'),
  'prrev': ('مراجعة السعر عند الوارد', 'إذا تغيّر سعر مادة لها مخزون قديم يُسأل: يبقى القديم بسعره أم يُستبدل'),
};

typedef QuickFill = ({String? form, String? department, String? category, String? active, String? brand});

class QuickEntry {
  Map<String, bool> config = quickConfig(null);

  /// What the pharmacist set by hand is never changed.
  bool userForm = false, userDepartment = false, userBrand = false, userActive = false;
  bool _formWasOurs = false;
  String done = '';

  QuickFill apply(AppState s, {required String name, required String meta, required String brand, required String active, required bool isNew}) {
    String? form, department, category, newActive, newBrand;
    final said = <String>[];
    if (config['form']! && !userForm) {
      final f = detectForm('$name $meta $brand');
      if (f != null) {
        form = f.id;
        said.add(f.txt);
      } else if (_formWasOurs) {
        form = '';
      }
      _formWasOurs = f != null;
    }
    if (isNew && name.trim().length >= 3) {
      if (config['dept']! && !userDepartment) {
        final x = suggestShelf(name);
        if (x != null && deptList(s.engine.settings, s.products).contains(x.department)) {
          department = x.department;
          if (subsFor(s.engine.settings, x.department).contains(x.category)) category = x.category;
          said.add('${x.department}${category != null ? ' › $category' : ''}');
        }
      }
      if (config['like']!) {
        final like = sameName(name, s.products);
        if (like != null) {
          if (!userActive && active.trim().isEmpty && str(like['activeIngredient']).isNotEmpty) {
            newActive = str(like['activeIngredient']);
            said.add('المادة الفعالة');
          }
          if (!userBrand && brand.trim().isEmpty && str(like['brand']).isNotEmpty) {
            newBrand = str(like['brand']);
            said.add('الشركة');
          }
        }
      }
    }
    done = said.join(' · ');
    return (form: form, department: department, category: category, active: newActive, brand: newBrand);
  }
}

class QuickBox extends StatefulWidget {
  const QuickBox({super.key, required this.entry});
  final QuickEntry entry;
  @override
  State<QuickBox> createState() => _QuickBoxState();
}

class _QuickBoxState extends State<QuickBox> {
  var _open = false;

  @override
  Widget build(BuildContext context) {
    final q = widget.entry, on = q.config['form']! || q.config['dept']! || q.config['like']!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(12), border: Border.all(color: wLine)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            key: const Key('qk-box'),
            onTap: () => setState(() => _open = !_open),
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const WebIc('lu_zap', size: 18, color: wNavy),
                Text('الإدخال السريع', style: css(13.76, FontWeight.w800, wNavy, 21)),
                Text('إعدادات هذا الجهاز', style: css(12, FontWeight.w600, wMute, 18)),
              ]),
            ),
          ),
          if (_open)
            for (final e in _labels.entries)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: wLine))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(e.value.$1, style: css(13.5, FontWeight.w800, wNavy, 20)),
                      Text(e.value.$2, style: css(11.5, FontWeight.w400, wMute, 18)),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  WebSwitch(
                    key: Key('qk-${e.key}'),
                    on: q.config[e.key]!,
                    onTap: () {
                      setState(() => q.config[e.key] = !q.config[e.key]!);
                      AppScope.read(context).setPref('qk', '{${[for (final c in q.config.entries) '"${c.key}":${c.value}'].join(',')}}');
                    },
                  ),
                ]),
              ),
        ]),
      ),
      if (on && q.done.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('اختير تلقائياً: ${q.done}', key: const Key('qk-hint'), style: css(12, FontWeight.w600, wMute, 19))),
    ]);
  }
}
