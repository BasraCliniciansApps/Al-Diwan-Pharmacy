import 'package:diwan_next/core/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("arCompare: as String.localeCompare(b, 'ar') in Chrome", () {
    // node: [...names].sort((a, b) => a.localeCompare(b, 'ar'))
    const web = ['123', '٣ نجوم', '3 نجوم', 'ءا', 'ؤاد', 'آسيا', 'آمال', 'ابراهيم', 'أحمد', 'احمد', 'إسراء', 'اسراء', 'اسيا', 'الرازي', 'الرافدين', 'ئيل', 'باسم', 'ةا', 'تا', 'زينة', 'زينه', 'عباس', 'عبّاس', 'مؤسسة', 'محمد', 'مُحمّد', 'مذخر الأمل', 'مذخر الامل', 'مذخر تجريبي', 'مكتب', 'ها', 'ى', 'ي', 'ali', 'Ali', 'Sample Store'];
    for (var k = 0; k < 5; k++) {
      final shuffled = [...web]..shuffle();
      expect(shuffled..sort(arCompare), web);
    }
  });
}
