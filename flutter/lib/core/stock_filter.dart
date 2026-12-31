// The stock list's filters: data.js getFiltered / renderFilterSheet /
// renderFilterChips and taxfilter.js (the tree of departments and categories).
import 'display.dart';
import 'js.dart';
import 'stock.dart';

/// data.js defaultDepartments / defaultSubCategories: what the web uses when
/// the settings have none.
const defaultDepartments = ['قسم الجلدية'];
const defaultSubCategories = [
  'واقيات الشمس',
  'العناية بالشعر والشامبو',
  'غسولات وعلاجات حب الشباب',
  'المرطبات والترميم',
  'التفتيح والتقشير',
  'المضادات الموضعية (بكتيريا/فطريات/طفيليات)',
  'الكورتيزونات والمراهم الموضعية',
  'الأدوية الفموية والشرابات',
];

List<String> _strings(Object? v) => v is List ? [for (final x in v) if (x is String && x.isNotEmpty) x] : [];

/// data.js brandOf.
String brandOf(Map p) => (truthy(p['brand']) ? jsStr(p['brand']) : 'GENERIC').trim();

/// One department of the tree, with its categories (taxfilter.js tree).
class TaxDept {
  TaxDept(this.k, this.n, this.cats, {this.virtual = false});
  final String k, n;
  final List<String> cats;
  final bool virtual;
}

/// data.js tfAdminTree: the departments (old empty ones hidden) with their
/// categories, then «تصنيفات أخرى» for the categories under no department.
List<TaxDept> taxTree(Json settings, Iterable<Map> products) {
  final departments = settings['departments'] is List ? _strings(settings['departments']) : defaultDepartments;
  final subCategories = settings['subCategories'] is List ? _strings(settings['subCategories']) : defaultSubCategories;
  final deptSubs = settings['deptSubs'] is Map ? settings['deptSubs'] as Map : const {};
  final legacy = settings['taxLegacy'] is Map ? settings['taxLegacy'] as Map : const {};
  final legD = _strings(legacy['d']), legC = _strings(legacy['c']);
  final usedD = <String>{}, used = <String>{}, placed = <String>{};
  for (final p in products) {
    if (truthy(p['department'])) usedD.add(jsStr(p['department']));
    usedD.addAll(extrasOf(p['extraDepartments']));
    used.addAll(catsOf(p));
  }
  final depts = [for (final d in departments) if (!legD.contains(d) || usedD.contains(d)) d];
  final list = depts.isEmpty ? departments : depts;
  final tree = <TaxDept>[];
  for (final dp in list) {
    final cats = [for (final c in _strings(deptSubs[dp])) if (subCategories.contains(c) && (!legC.contains(c) || used.contains(c))) c];
    placed.addAll(cats);
    tree.add(TaxDept(dp, dp, cats));
  }
  final orphans = [for (final c in used) if (!placed.contains(c)) c];
  if (orphans.isNotEmpty) tree.add(TaxDept('__other', 'تصنيفات أخرى', orphans, virtual: true));
  return tree;
}

/// taxfilter.js norm, for the tree's own search.
String taxNorm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[\u064B-\u065F]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه');

/// What the stock list is filtered by. It stays while the app is open, as the
/// web's does while its page is.
class StockFilters {
  final cats = <String>{}, depts = <String>{}, brands = <String>{}, forms = <String>{};
  bool inStock = false, noCost = false;

  /// data.js activeFilterCount (the badge on the filter button).
  int get count => cats.length + depts.length + brands.length + forms.length + (inStock ? 1 : 0) + (noCost ? 1 : 0);

  /// The filters shown as chips under the search row (not the tree's).
  bool get hasChips => brands.length + forms.length + (inStock ? 1 : 0) + (noCost ? 1 : 0) > 0;

  void clear() {
    cats.clear();
    depts.clear();
    brands.clear();
    forms.clear();
    inStock = false;
    noCost = false;
  }

  /// data.js getFiltered's filter part. [form] is the item's dosage form badge.
  bool matches(Map p, {required String form, required bool owner}) {
    if ((cats.isNotEmpty || depts.isNotEmpty) && !(deptsOf(p).any(depts.contains) || catsOf(p).any(cats.contains))) return false;
    if (brands.isNotEmpty && !brands.contains(brandOf(p))) return false;
    if (forms.isNotEmpty && !forms.contains(form)) return false;
    if (inStock && !isInStock(p)) return false;
    if (noCost && owner && num0(p['costPrice']) > 0) return false;
    return true;
  }

  /// taxfilter.js dState: 'on', 'part' or ''.
  String deptState(TaxDept d) {
    if (!d.virtual && depts.contains(d.k)) return 'on';
    final n = d.cats.where(cats.contains).length;
    if (n == 0) return '';
    return n == d.cats.length ? 'on' : 'part';
  }

  /// taxfilter.js: the department's own box.
  void tapDept(TaxDept d) {
    final s = deptState(d);
    if (s == 'on') {
      depts.remove(d.k);
      cats.removeAll(d.cats);
    } else if (d.virtual) {
      cats.addAll(d.cats);
    } else {
      depts.add(d.k);
      cats.removeAll(d.cats);
    }
  }

  /// taxfilter.js: a category's box.
  void tapCat(TaxDept d, String c) {
    if (!d.virtual && depts.contains(d.k)) {
      depts.remove(d.k);
      cats.addAll(d.cats.where((x) => x != c));
    } else if (!cats.remove(c)) {
      cats.add(c);
    }
  }

  bool catOn(TaxDept d, String c) => (!d.virtual && depts.contains(d.k)) || cats.contains(c);
}

/// data.js renderFilterSheet's lists: each value with how many items have it.
/// Forms: the most items first; brands: by name.
List<(String, int)> countsBy(Iterable<Map> items, String Function(Map) key, {bool byCount = false}) {
  final m = <String, int>{};
  for (final p in items) {
    final k = key(p);
    if (k.isEmpty) continue;
    m[k] = (m[k] ?? 0) + 1;
  }
  final out = [for (final e in m.entries) (e.key, e.value)];
  return byCount ? stableSorted(out, (a, b) => b.$2 - a.$2) : stableSorted(out, (a, b) => a.$1.compareTo(b.$1));
}
