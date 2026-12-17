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
  final String name, brand, title, badgeText, badgeCls, pack, qtyShort, date;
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
