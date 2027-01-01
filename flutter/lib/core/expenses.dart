// «المصروفات»: the web's records (expenses.js, pharmacy_expenses) by category
// and year. Read only.
import 'js.dart';

/// EX_OWN: the owner's withdrawals are listed, never counted as an expense.
const exOwn = 'سحوبات المالك';
// the web's, with the generator, the internet and the syndicate's fees (Saad, 1/1/2027)
const exDefaultCats = ['إيجار', 'رواتب', 'كهرباء وماء', 'مولدة', 'إنترنت', 'نقل وتوصيل', 'صيانة', 'مستلزمات', 'رسوم نقابة وإجازة', 'أخرى', exOwn];

/// exCats: the defaults, then every category a record carries.
List<String> exCats(Iterable<Json> all) {
  final out = [...exDefaultCats];
  for (final e in all) {
    final c = str(e['cat']);
    if (!truthy(e['del']) && c.isNotEmpty && !out.contains(c)) out.add(c);
  }
  return out;
}

/// One category's records of a year, oldest first, and their total.
({List<Json> list, double total}) exYear(Iterable<Json> all, String cat, int year) {
  final list = [
    for (final e in all)
      if (!truthy(e['del']) && e['cat'] == cat && str(e['date']).startsWith('$year-')) e,
  ]..sort((a, b) {
      final d = str(a['date']).compareTo(str(b['date']));
      return d != 0 ? d : str(a['ts']).compareTo(str(b['ts']));
    });
  return (list: list, total: list.fold(0.0, (s, e) => s + floatOf(e['amount']).toDouble()));
}

/// What a year cost: the owner's withdrawals apart, never counted as expenses.
({double total, double own}) exYearTotals(Iterable<Json> all, int year) {
  var total = 0.0, own = 0.0;
  for (final e in all) {
    if (truthy(e['del']) || !str(e['date']).startsWith('$year-')) continue;
    final a = floatOf(e['amount']).toDouble();
    if (e['cat'] == exOwn) {
      own += a;
    } else {
      total += a;
    }
  }
  return (total: total, own: own);
}
