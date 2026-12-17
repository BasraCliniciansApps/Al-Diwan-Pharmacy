import 'dart:convert';

import 'finance_engine.dart';

class CatalogRow {
  CatalogRow(this.j)
      : id = j['id'] as int,
        name = j['name'] as String,
        brand = (j['brand'] ?? '') as String,
        title = (j['title'] ?? '') as String,
        badgeText = (j['btxt'] ?? '') as String,
        badgeCls = (j['bcls'] ?? 'badge-other') as String,
        pack = (j['pack'] ?? '') as String,
        qtyShort = (j['qs'] ?? '0') as String,
        qtyLabel = (j['ql'] ?? '0') as String,
        arch = j['arch'] == true,
        inStock = j['inStock'] == true,
        low = j['low'] == true,
        days = j['days'] as int?,
        date = (j['date'] ?? '') as String,
        expired = j['expired'] == true,
        m1 = j['m1'] == true,
        m3 = j['m3'] == true,
        m6 = j['m6'] == true,
        any = j['any'] == true;
  final Map<String, dynamic> j;
  final int id;
  /// الاسم الموحّد (dispName) وأجزاؤه كما تعرضها بطاقة الويب.
  final String name, brand, title, badgeText, badgeCls, pack, qtyShort, qtyLabel, date;
  final bool arch, inStock, low, expired, m1, m3, m6, any;
  final int? days;
  factory CatalogRow.fromJson(Map<String, dynamic> j) => CatalogRow(j);
}

class CatalogSummary {
  CatalogSummary(this.raw)
      : n = raw['n'] as int,
        out = raw['out'] as int,
        low = raw['low'] as int,
        exp = raw['exp'] as int,
        alerts = raw['alerts'] as int,
        valueSale = (raw['valueSale'] as num).toDouble(),
        valueCost = (raw['valueCost'] as num).toDouble(),
        rows = [for (final r in raw['rows'] as List) CatalogRow.fromJson(r as Map<String, dynamic>)];
  final Map<String, dynamic> raw;
  final int n, out, low, exp, alerts;
  final double valueSale, valueCost;
  final List<CatalogRow> rows;
}

/// شروط صفحة المخزن (القسم والتبويب والفلاتر والبحث والفرز) كما يفهمها getFiltered في الويب.
class StockQuery {
  const StockQuery({this.q = '', this.tab = 'all', this.dept, this.cats = const {}, this.depts = const {}, this.brands = const {}, this.forms = const {}, this.inStock = false, this.noCost = false, this.sort = ''});
  final String q, tab, sort;
  final String? dept;
  final Set<String> cats, depts, brands, forms;
  final bool inStock, noCost;
  int get filterCount => cats.length + depts.length + brands.length + forms.length + (inStock ? 1 : 0) + (noCost ? 1 : 0);
  StockQuery copyWith({String? q, String? tab, Object? dept = _keep, Set<String>? cats, Set<String>? depts, Set<String>? brands, Set<String>? forms, bool? inStock, bool? noCost, String? sort}) => StockQuery(
        q: q ?? this.q, tab: tab ?? this.tab, dept: identical(dept, _keep) ? this.dept : dept as String?, cats: cats ?? this.cats, depts: depts ?? this.depts, brands: brands ?? this.brands, forms: forms ?? this.forms, inStock: inStock ?? this.inStock, noCost: noCost ?? this.noCost, sort: sort ?? this.sort);
  static const _keep = Object();
  String toJson() => jsonEncode({'q': q, 'tab': tab, 'dept': dept, 'cats': cats.toList(), 'depts': depts.toList(), 'brands': brands.toList(), 'forms': forms.toList(), 'inStock': inStock, 'noCost': noCost, 'sort': sort});
}

class TreeCat {
  TreeCat(this.k, this.n, this.count);
  final String k, n;
  final int count;
}

class TreeDept {
  TreeDept(this.k, this.n, this.count, this.cats);
  final String k, n;
  final int count;
  final List<TreeCat> cats;
}

/// قوائم شريط الأقسام ونافذة التصفية (من مصادر الويب نفسها).
class StockFacets {
  StockFacets(Map<String, dynamic> j)
      : depts = [for (final d in j['depts'] as List) d as String],
        forms = [for (final f in j['forms'] as List) ((f as List)[0] as String, (f[1] as num).toInt())],
        brands = [for (final f in j['brands'] as List) ((f as List)[0] as String, (f[1] as num).toInt())],
        tree = [for (final d in j['tree'] as List) TreeDept((d as Map)['k'] as String, d['n'] as String, (d['count'] as num?)?.toInt() ?? 0, [for (final c in d['cats'] as List) TreeCat((c as Map)['k'] as String, c['n'] as String, (c['count'] as num?)?.toInt() ?? 0)])],
        sorts = {for (final s in j['sorts'] as List) (s as List)[0] as String: s[1] as String},
        sortGroups = [for (final g in j['sortGroups'] as List) ((g as List)[0] as String, [for (final k in g[1] as List) k as String])];
  final List<String> depts;
  final List<(String, int)> forms, brands;
  final List<TreeDept> tree;
  final Map<String, String> sorts;
  final List<(String, List<String>)> sortGroups;
}

/// واجهة القراءة فقط فوق منطق الويب (QuickJS): الدمج والتنبيهات والبحث بدوال الويب نفسها.
class CatalogEngine {
  CatalogEngine._(this._e);
  final QuickJsFinanceEngine _e;

  static Future<CatalogEngine> load({int? fixMs}) async {
    final e = await QuickJsFinanceEngine.load();
    if (fixMs != null) e.eval('__m1FixDate($fixMs)');
    return CatalogEngine._(e);
  }

  /// [pub]/[stock]/[cost]: JSON كل وثيقة بمعرّفها كما خُزّنت محلياً.
  void setData({required Map<String, String> pub, required Map<String, String> stock, required Map<String, String> cost, required bool owner}) {
    final pubArr = '[${pub.values.join(',')}]';
    String mapOf(Map<String, String> m) => '{${m.entries.map((e) => '${jsonEncode(e.key)}:${e.value}').join(',')}}';
    _e.eval('__m1Set(${jsonEncode(pubArr)},${jsonEncode(mapOf(stock))},${jsonEncode(mapOf(cost))},$owner)');
  }

  // ---- M2: البيع (جسر _m2.js فوق دوال الويب) ----
  String m2ItemJson(int pid, String unit) => _e.eval('__m2Item($pid,${jsonEncode(unit)})');
  String m2DefUnit(int pid) => _e.eval('__m2DefUnit($pid)');
  /// مجاميع الفاتورة وحدود الخصم الآمن وخطة الدفعات كما تحسبها الويب (لا تغيّر المخزون).
  String m2EvalJson(String billJson) => _e.eval('__m2Eval(${jsonEncode(billJson)})');
  /// يطبّق الخطة على المواد داخل المحرك (كالإصدار في الويب) ويرجع سجل الفاتورة وتغيّرات المخزون. أعد setData بعد المزامنة.
  String m2IssueJson(String billJson) => _e.eval('__m2Issue(${jsonEncode(billJson)})');

  /// فهارس المواد التي يجوز تعديل سعرها لتسوية المجموع إلى ألف كاملة (qiEligible).
  List<int> m2Eligible(String billJson) => [for (final v in jsonDecode(_e.eval('__m2Eligible(${jsonEncode(billJson)})')) as List) (v as num).toInt()];

  /// تعديل فاتورة صادرة (يغيّر المحرك محلياً: أعد التحميل بعده).
  String m2EditJson(String oldBillJson, String newBillJson) => _e.eval('__m2Edit(${jsonEncode(oldBillJson)},${jsonEncode(newBillJson)})');

  /// إلغاء فاتورة صادرة: إرجاع السطور المخصومة للمخزن (مع الدفعات) كما يفعل cancelInvoiceRun. يغيّر المحرك محلياً.
  String m2CancelJson(String billJson) => _e.eval('__m2Cancel(${jsonEncode(billJson)})');

  /// نصوص الإيصال الجاهزة (أرقام بفواصل، تفقيط، بيانات الصيدلية) كما يبنيها rcHtml في الويب. [metaJson]: invMeta من السحابة إن وُجد.
  String m2ReceiptJson(String billJson, [String? metaJson]) => _e.eval('__m2Receipt(${jsonEncode(billJson)},${metaJson == null ? 'null' : jsonEncode(metaJson)})');

  /// مبلغ الخصم لنسبة [v] (kind=pct) أو أعلى خصم آمن (max) أو سعر الكلفة (cost) كما في نافذة إتمام البيع.
  int m2Disc(String billJson, String kind, [num v = 0]) => int.tryParse(_e.eval('__m2Disc(${jsonEncode(billJson)},${jsonEncode(kind)},$v)')) ?? 0;

  // ---- M3: الوارد (جسر _m3.js: puSave0/puCancel/puPay الحقيقية بحواف I/O معترضة) ----
  String m3NewItem(int pid, bool gift) => _e.eval('__m3NewItem($pid,$gift)');

  /// أرقام النموذج الحية (المجموع، الصافي، الكلفة الفعلية، سعر البيع) كما يحسبها puRecalc.
  String m3Calc(String draftJson) => _e.eval('__m3Calc(${jsonEncode(draftJson)})');

  /// مواد يتغير سعرها وبقي منها مخزون قديم (ما يسأل عنه puPriceReview).
  String m3Cand(String draftJson) => _e.eval('__m3Cand(${jsonEncode(draftJson)})');

  /// يحفظ وارداً (جديداً أو تعديلاً) في المحرك ويعيد ما كانت الويب ستكتبه (JSON): entries/rec/sup/op/asks/warn.
  String m3Save(String draftJson, String ctxJson) {
    _e.eval('__m3Start(${jsonEncode(draftJson)},${jsonEncode(ctxJson)})');
    return _m3Wait();
  }

  /// fn: puCancel | puPay | puPaySupplier
  String m3Go(String fn, String arg, String ctxJson) {
    _e.eval('__m3Go(${jsonEncode(fn)},${jsonEncode(arg)},${jsonEncode(ctxJson)})');
    return _m3Wait();
  }

  /// المجموع والصافي والمتبقي لكل وارد كما تحسبها قوائم الويب (يشمل المردود المربوط من السجلات).
  String m3Rows(String ctxJson) => _e.eval('__m3Rows(${jsonEncode(ctxJson)})');

  /// جسر السجلات (المردود/التسديد/الأرصدة): fn من _m4.js بوسائط نصية؛ wait للدوال غير المتزامنة (ترجع نتيجة الكتابة).
  String m4Call(String fn, List<String> args, {bool wait = false}) {
    final r = _e.eval('$fn(${args.map(jsonEncode).join(',')})');
    return wait ? _m4Wait() : r;
  }

  String _m4Wait() {
    for (var i = 0; i < 50; i++) {
      _e.pump();
      final r = _e.eval('__m4Result()');
      if (r.contains('"done":true')) return r;
    }
    return _e.eval('__m4Result()');
  }

  String _m3Wait() {
    for (var i = 0; i < 50; i++) {
      _e.pump();
      final r = _e.eval('__m3Result()');
      if (r.contains('"done":true')) return r;
    }
    return _e.eval('__m3Result()');
  }

  /// حقول pharmacy/metadata (الأقسام والتصنيفات وحدود التنبيه) كما يطبّقها الويب.
  void setMeta(String json) => _e.eval('__m1Meta(${jsonEncode(json)})');
  String queryJson(StockQuery q) => _e.eval('__m1Query(${jsonEncode(q.toJson())})');
  List<int> query(StockQuery q) => [for (final i in jsonDecode(queryJson(q)) as List) i as int];
  String facetsJson(StockQuery q) => _e.eval('__m1Facets(${jsonEncode(q.toJson())})');
  StockFacets facets(StockQuery q) => StockFacets(jsonDecode(facetsJson(q)) as Map<String, dynamic>);

  /// بيانات ورقة المادة كما تحسبها دوال الويب (openSheet وما تستدعيه).
  String sheetJson(int id) => _e.eval('__m1Sheet($id)');
  Map<String, dynamic>? sheet(int id) => jsonDecode(sheetJson(id)) as Map<String, dynamic>?;

  String summaryJson() => _e.eval('__m1All()');
  CatalogSummary summary() => CatalogSummary(jsonDecode(summaryJson()) as Map<String, dynamic>);
  String productsJson() => _e.eval('__m1Products()');
  List<Map<String, dynamic>> products() => [for (final p in jsonDecode(productsJson()) as List) p as Map<String, dynamic>];
  String searchJson(String q, {String tab = 'all'}) => _e.eval('__m1Search(${jsonEncode(q)},${jsonEncode(tab)})');
  List<int> search(String q, {String tab = 'all'}) => [for (final i in jsonDecode(searchJson(q, tab: tab)) as List) i as int];

  /// دفعات المادة كما يحسبها الويب (getBatches): e تاريخ، q علب، l أجزاء، pr سعر ملصق الدفعة.
  List<Map<String, dynamic>> batches(int id) => [for (final b in jsonDecode(_e.eval('__m1Batches($id)')) as List) b as Map<String, dynamic>];

  void dispose() => _e.dispose();
}
