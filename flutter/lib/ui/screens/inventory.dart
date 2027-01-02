// «الجرد» (web count.js cnHub, cnIndexRender, cnListRender): the
// saved count lists, and entering counts into one. A change is kept on the phone
// first (data/count_store.dart); a count or price reaches the stock through
// ui/count_apply.dart.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/barcode.dart';
import '../../core/count_list.dart';
import '../../core/js.dart';
import '../../core/stock.dart';
import '../../data/count_lists.dart';
import '../app_state.dart';
import '../count_apply.dart';
import '../selling.dart';
import '../stock_changes.dart';
import '../web/dialogs.dart';
import '../web/drop_list.dart';
import '../web/css.dart';
import '../web/date_pick.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/tools.dart';
import '../widgets/common.dart';
import 'count_card.dart';
import 'count_line.dart';
import 'count_out.dart';
import 'count_pending.dart';
import 'count_snaps.dart';
import 'item_actions.dart' show mergeStart;
import 'scanner.dart' show scanCode;

const _line = Color(0xFFE2E8F0), _mute = Color(0xFF64748B), _page = Color(0xFFF8FAFC), _teal = Color(0xFF0F766E);

Future<void> openInventory(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const InventoryScreen()));

String _dmy(Object? v) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(str(v));
  return m == null ? str(v) : '${m[3]}/${m[2]}/${m[1]}';
}

List<Json> _maps(Object? v) => [for (final x in v is List ? v : const []) (x as Map).cast<String, dynamic>()];

/// cnRowTotal: a line that was not counted has none.
num? _total(Json r) => str(r['cnt']).isEmpty ? null : _n(r['cnt']) * _n(r['price']);
num _n(Object? v) {
  final n = double.tryParse(str(v)) ?? 0;
  return n < 0 ? 0 : (n == n.roundToDouble() ? n.round() : n);
}

num _sum(List<Json> rows) => rows.fold<num>(0, (a, r) => a + (_total(r) ?? 0));

/// cnHub has its title's icon and no way out but back; the pages under it have «←».
Widget _scaffold(BuildContext context, String title, List<Widget> children, {Key? listKey, Widget? foot, String? icon}) => Scaffold(
      backgroundColor: _page,
      body: Column(children: [
        WebHeader(title: title, icon: icon == null ? const SizedBox.shrink() : WebIc(icon, size: 20.16, color: wTitle), actions: headerTools(context), close: icon == null ? HeaderClose.back : null),
        Expanded(child: ListView(key: listKey, padding: const EdgeInsets.fromLTRB(12, 10, 12, 10), children: children)),
        if (foot != null) foot,
      ]),
    );

Widget _empty(String text) => Padding(padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 10), child: Text(text, textAlign: TextAlign.center, style: css(14.4, FontWeight.w400, _mute, 22)));

BoxDecoration _box(double radius) => BoxDecoration(color: Colors.white, border: Border.all(color: _line), borderRadius: BorderRadius.circular(radius));

class InventoryScreen extends StatelessWidget {
  const InventoryScreen({super.key});

  /// .cn-card; one with no [onTap] is not built yet.
  Widget _card(String key, String icon, String title, String text, [VoidCallback? onTap]) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Opacity(
          opacity: onTap == null ? .5 : 1,
          child: GestureDetector(
            key: Key(key),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: _box(14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                WebIc(icon, size: 25.6, color: wText),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: css(16, FontWeight.w800, wText, 24)),
                    const SizedBox(height: 4),
                    Text(text, style: css(12, FontWeight.w400, _mute, 18)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final lists = s.isOwner || s.can('invList');
    return _scaffold(context, 'الجرد', listKey: const Key('inventory'), icon: 'lu_clipboard_list', [
      if (lists) ...[
        _card('cn-lists', 'lu_clipboard_list', 'قوائم الجرد', 'قوائم بمجموعات (رفوف)، إدخال سريع، طباعة وExcel. الأعداد تحدّث المخزن.',
            () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CountListsScreen()))),
        _card('cn-pending', 'lu_archive', 'مواد لم تدخل قوائم الجرد', 'مواد المخزن غير الموجودة في أي قائمة: حذف، ضم، أو إضافة إلى قائمة جرد.',
            () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CountPendingScreen()))),
      ],
      if (s.isOwner) _card('cn-snaps', 'lu_folders', 'لقطات المخزن', 'قيمة المخزن بالكلفة وبسعر البيع محفوظة بتاريخها (نهاية الشهر أو السنة)، لا تتغير بعد حفظها.',
          () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CountSnapsScreen()))),
    ]);
  }
}

class CountListsScreen extends StatefulWidget {
  const CountListsScreen({super.key});
  @override
  State<CountListsScreen> createState() => _CountListsState();
}

class _CountListsState extends State<CountListsScreen> {
  List<Json>? _lists;
  bool _fresh = true, _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _show(SavedCounts got, {bool fresh = true}) {
    if (!mounted) return;
    setState(() {
      _lists = AppScope.read(context).counts.overlay(got.lists)..sort((a, b) {
          final d = str(b['date']).compareTo(str(a['date']));
          return d != 0 ? d : str(b['createdTs']).compareTo(str(a['createdTs']));
        });
      _fresh = fresh;
    });
  }

  /// The phone's copy first, then the server's.
  Future<void> _load() async {
    final s = AppScope.read(context);
    final kept = await cachedCounts(s.db);
    if (kept.lists.isNotEmpty || s.counts.unsent > 0) _show(kept);
    if (!mounted) return;
    final got = await s.busy(() => readCounts(s.db, s.remote));
    _show(got, fresh: got.fresh);
  }

  Future<void> _open(Json l) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CountListScreen(l)));
    if (!mounted) return;
    _show(await cachedCounts(AppScope.read(context).db), fresh: _fresh);
  }

  /// cnNewList.
  Future<void> _new() async {
    final s = AppScope.read(context);
    if (!s.sellingOn) return webToast(context, 'الحفظ غير مفعّل على هذا الهاتف', kind: SheetKind.warning);
    final name = await webInput(context, title: 'قائمة جرد جديدة', label: 'اسم القائمة', hint: 'مثال: جرد نهاية 2026', confirm: 'إنشاء', number: false, keyPrefix: 'cn-nl', check: (v) => v.trim().isEmpty ? 'اكتب اسم القائمة' : null);
    if (name == null || !mounted) return;
    final now = s.today;
    final l = <String, dynamic>{
      'id': countId(),
      'name': name.trim(),
      'date': '${now.year}-${'${now.month}'.padLeft(2, '0')}-${'${now.day}'.padLeft(2, '0')}',
      'groups': <Json>[],
      'rows': <Json>[],
      'apply': true,
      'createdTs': DateTime.now().toUtc().toIso8601String(),
      'upd': DateTime.now().toUtc().toIso8601String(),
      'by': s.actor().by,
    };
    await s.counts.put(l, create: true);
    if (mounted) await _open(l);
  }

  @override
  Widget build(BuildContext context) {
    final lists = _lists;
    return _scaffold(context, 'قوائم الجرد', listKey: const Key('count-lists'), [
      if (!_fresh) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('بدون اتصال: المعروض نسخة الهاتف.', style: css(12.5, FontWeight.w700, const Color(0xFFB45309), 20))),
      GestureDetector(
        key: const Key('cn-new'),
        onTap: _new,
        child: Container(
          height: 48,
          margin: const EdgeInsets.only(bottom: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: _teal, borderRadius: BorderRadius.circular(12)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const WebIc('lu_plus', size: 18, color: Colors.white),
            const SizedBox(width: 7),
            Text('قائمة جرد جديدة', style: css(16, FontWeight.w800, Colors.white, 24)),
          ]),
        ),
      ),
      if (lists == null) _empty('جارٍ تحميل القوائم...') else if (lists.isEmpty) _empty('لا توجد قوائم جرد بعد.'),
      for (final l in lists ?? const <Json>[])
        GestureDetector(
          key: Key('cn-li-${l['id']}'),
          onTap: () => _open(l),
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: _box(12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(str(l['name']), style: css(16, FontWeight.w800, wText, 24)),
                  const SizedBox(height: 3),
                  Text('${_dmy(l['date'])} • ${{for (final r in _maps(l['rows'])) r['pid']}.length} مادة • ${_maps(l['groups']).length} مجموعة', style: css(12.5, FontWeight.w400, _mute, 20)),
                ]),
              ),
              const SizedBox(width: 10),
              Text(fmtNum(_sum(_maps(l['rows']))), style: css(16, FontWeight.w800, wText, 24)),
              const SizedBox(width: 3),
              Text('د.ع', style: css(12, FontWeight.w400, _mute, 19)),
            ]),
          ),
        ),
    ]);
  }
}

class CountListScreen extends StatefulWidget {
  const CountListScreen(this.list, {super.key});
  final Json list;
  @override
  State<CountListScreen> createState() => _CountListState();
}

class _CountListState extends State<CountListScreen> {
  /// This screen's own copy; every change is kept through CountStore.
  late final Json _list = (jsonDecode(jsonEncode(widget.list)) as Map).cast<String, dynamic>();
  late AppState _s;

  /// The one group shown: null is all of them, '' the lines with none.
  String? _group;
  bool _open = false;

  /// Where a new product goes while all groups are shown.
  String _target = '';
  final _q = TextEditingController();
  final _scroll = ScrollController();
  final _keys = <String, GlobalKey>{};
  final _counts = <String, FocusNode>{};
  List<Json> _found = const [];
  Timer? _save;
  bool _dirty = false;

  /// Lines whose price is being typed.
  final _priceTyped = <String>{};
  int _n0 = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _s = AppScope.of(context);
    // a change of the stock or of what waits may let another count through
    if (_s.counts.toApply.isNotEmpty) scheduleMicrotask(_apply);
  }

  @override
  void dispose() {
    _save?.cancel();
    if (_dirty) unawaited(_put());
    _q.dispose();
    _scroll.dispose();
    for (final f in _counts.values) {
      f.dispose();
    }
    super.dispose();
  }

  Map<int, Json> get _items => {for (final p in _s.products) intOf(p['id']): p};

  bool get _mayEdit => _s.sellingOn && (_s.isOwner || _s.can('invList'));

  bool _refused() {
    if (_mayEdit) return false;
    webToast(context, _s.sellingOn ? 'لا تملك صلاحية الجرد' : 'الحفظ غير مفعّل على هذا الهاتف', kind: SheetKind.warning);
    return true;
  }

  Future<void> _put() async {
    _save?.cancel();
    _dirty = false;
    _list['upd'] = DateTime.now().toUtc().toIso8601String();
    try {
      await _s.counts.put(_list);
    } catch (_) {
      if (mounted) webToast(context, 'لم تُحفظ القائمة', kind: SheetKind.danger);
    }
  }

  /// A change made by a button: drawn and saved at once.
  void _change(void Function() f) {
    if (_refused()) return;
    setState(f);
    unawaited(_put());
  }

  /// cnSetCnt, cnSetPrice: kept while typing, saved after a pause.
  void _typed(String id, String what, String v) {
    if (_refused()) return;
    if (what == 'price') _priceTyped.add(id);
    setState(() => what == 'cnt' ? countSetCount(_list, id, v) : countSetPrice(_list, id, v));
    _dirty = true;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 800), () => unawaited(_put()));
  }

  /// cnCommit: the field was left, so the stock follows when the list says so.
  Future<void> _commit(String id, String what) async {
    final r = countRow(_list, id);
    if (r == null || !_mayEdit) return;
    if (_dirty) await _put();
    final v = str(r[what == 'cnt' ? 'cnt' : 'price']);
    if (v.isEmpty || _list['apply'] == false) return;
    if (!_s.canEditStock) {
      if (mounted) webToast(context, 'لا يمكن تعديل المخزن من هذا الحساب', kind: SheetKind.warning);
      return;
    }
    await _s.counts.queueApply({'list': _list['id'], 'row': id, 'pid': r['pid'], 'unit': r['unit'], 'what': what, 'value': v});
    // from here the waiting entry holds the price
    if (what == 'price') _priceTyped.remove(id);
    await _apply();
  }

  Future<void> _apply() async {
    final why = await _s.applyCounts();
    if (why != null && mounted) webToast(context, why, kind: SheetKind.warning, ms: 3500);
  }

  /// cnAddProduct.
  void _add(Json p) {
    if (_refused()) return;
    final gid = _group ?? _target;
    final got = countAdd(_list, p, gid, DateTime.now().millisecondsSinceEpoch);
    _q.clear();
    setState(() {
      _found = const [];
      if (!got.added) {
        if (_group != null && _group != str(got.row['gid'])) _group = null;
      }
    });
    if (got.added) {
      unawaited(_put());
    } else {
      webToast(context, 'المادة موجودة مسبقاً');
    }
    _show('${got.row['id']}');
  }

  /// Brings a line into view and puts the keyboard in its count.
  void _show(String id, [int tries = 0]) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final at = _keys[id]?.currentContext;
        if (at != null) {
          Scrollable.ensureVisible(at, alignment: .3);
          _counts['$id-cnt']?.requestFocus();
          return;
        }
        if (tries > 20) return;
        // not built yet: move towards it, a screen at a time
        final rows = countRows(_list).where((r) => _group == null || str(r['gid']) == _group).toList();
        final i = rows.indexWhere((r) => r['id'] == id);
        if (i < 0) return;
        _scroll.jumpTo((_scroll.position.maxScrollExtent * i / rows.length).clamp(0, _scroll.position.maxScrollExtent));
        _show(id, tries + 1);
      });

  void _search(String v) => setState(() => _found = v.trim().isEmpty ? const [] : _s.search(v).take(8).toList());

  bool _byCode(String code) {
    final hit = _s.barcodes.find(code);
    final p = hit == null ? null : _s.product(jsStr(hit['id']));
    if (p == null) return false;
    _add(p);
    return true;
  }

  /// cnEnter.
  void _enter(String raw) {
    final code = cleanBarcode(raw.trim());
    if (code.length >= 4 && RegExp(r'\d').hasMatch(code) && RegExp(r'^[0-9A-Za-z\-]+$').hasMatch(raw.trim()) && _byCode(code)) return;
    if (_found.isNotEmpty) _add(_found.first);
  }

  Future<void> _scan() async {
    if (_refused()) return;
    final raw = await scanCode(context);
    if (raw == null || !mounted) return;
    final gs1 = parseGS1(raw);
    if (!_byCode(gs1 != null ? str(gs1['gtin']) : cleanBarcode(raw))) webToast(context, 'باركود غير معروف', kind: SheetKind.warning, ms: 2200);
  }

  Future<String?> _name(String title, String value, String confirm) =>
      webInput(context, title: title, value: value, hint: 'مثال: رف الجلدية', confirm: confirm, number: false, keyPrefix: 'cn-gn', check: (v) => v.trim().isEmpty ? 'اكتب اسم المجموعة' : null);

  Future<void> _newGroup() async {
    if (_refused()) return;
    final v = await _name('مجموعة جديدة', '', 'إضافة');
    if (v == null || !mounted) return;
    _change(() => _group = _target = countAddGroup(_list, v));
  }

  Future<void> _renameGroup(String id, String was) async {
    if (_refused()) return;
    final v = await _name('تعديل اسم المجموعة', was, 'حفظ الاسم');
    if (v != null && mounted) _change(() => countRenameGroup(_list, id, v));
  }

  Future<void> _deleteGroup(String id, String name) async {
    if (_refused()) return;
    final n = countRows(_list).where((r) => r['gid'] == id).length;
    final ok = await appConfirm(context, title: 'حذف المجموعة «$name»؟', text: n > 0 ? 'ستنتقل مواد المجموعة ($n) إلى «بدون مجموعة» ولا تُحذف.' : null, confirm: 'حذف');
    if (!ok || !mounted) return;
    _change(() {
      countDeleteGroup(_list, id);
      if (_group == id) _group = null;
      if (_target == id) _target = '';
    });
  }

  /// cnMovePick: these products to another group.
  Future<void> _moveTo(BuildContext at, Set<int> pids, String from) async {
    if (_refused()) return;
    dropFrom(at);
    final v = await dropList<String>(at, [('', 'بدون مجموعة'), for (final g in countGroups(_list)) (str(g['id']), str(g['name']))], from, 'cn-to');
    if (v != null && v.$1 != from && mounted) _change(() => countMove(_list, pids, v.$1));
  }

  /// cnMoveTo: a number inside the group.
  Future<void> _place(Json r, int number) async {
    if (_refused()) return;
    final v = await webInput(context, title: 'نقل المادة إلى رقم', label: 'رقم المكان الجديد داخل المجموعة', value: '$number', confirm: 'نقل', keyPrefix: 'cn-at');
    final n = int.tryParse(v ?? '');
    if (n != null && n > 0 && mounted) _change(() => countReorder(_list, intOf(r['pid']), n - 1));
  }

  Future<void> _remove(Json r, String name) async {
    if (_refused()) return;
    final ok = await appConfirm(context, title: 'حذف المادة من القائمة؟', text: '$name (لا يتأثر المخزن)', confirm: 'حذف');
    if (ok && mounted) _change(() => countRemove(_list, intOf(r['pid'])));
  }

  /// cnSettings.
  Future<void> _settings() async {
    if (_refused()) return;
    final got = await Navigator.push<Json>(context, MaterialPageRoute<Json>(builder: (_) => _CountSettings(_list, _items)));
    if (got == null || !mounted) return;
    if (got['_delete'] == true) {
      // nothing typed here may bring it back
      _save?.cancel();
      _dirty = false;
      try {
        await _s.counts.remove('${_list['id']}');
      } catch (_) {
        if (mounted) webToast(context, 'لم تُحذف القائمة', kind: SheetKind.danger);
        return;
      }
      if (mounted) Navigator.pop(context);
      return;
    }
    _change(() => _list.addAll(got));
    if (_list['apply'] == false) await _s.counts.dropApply(_list['id']);
  }

  /// .cn-mg: the item's merge, as on its card. The lists are read again after.
  Future<void> _merge(Json p) async {
    if (_refused()) return;
    if (_dirty) await _put();
    if (!mounted) return;
    await mergeStart(context, p);
    if (!mounted) return;
    final now = _s.counts.overlay((await cachedCounts(_s.db)).lists).where((l) => l['id'] == _list['id']).firstOrNull;
    if (now == null || !mounted) return;
    setState(() {
      _list
        ..clear()
        ..addAll((jsonDecode(jsonEncode(now)) as Map).cast<String, dynamic>());
    });
  }

  Future<void> _barcode(Json p) async {
    await countBarcodes(context, _s, p);
    if (mounted) setState(() {});
  }

  Future<void> _link(Json p) async {
    await countLinks(context, _s, p);
    if (mounted) setState(() {});
  }

  /// What is drawn but not built yet.
  void _later() => webToast(context, 'هذا الزر لم يُبنَ بعد');

  Widget _tap(String key, Widget child, [VoidCallback? onTap]) => GestureDetector(key: Key(key), behavior: HitTestBehavior.opaque, onTap: onTap ?? _later, child: child);

  Widget _square(String key, String icon, VoidCallback onTap, {double size = 48, double radius = 12}) => _tap(
        key,
        Container(width: size, height: size, alignment: Alignment.center, decoration: BoxDecoration(color: wNavy, borderRadius: BorderRadius.circular(radius)), child: WebIc(icon, size: 20, color: Colors.white)),
        onTap,
      );

  Widget _small(String key, String icon, VoidCallback onTap) => _tap(
        key,
        Container(width: 22, height: 20, alignment: Alignment.center, decoration: BoxDecoration(color: _line, borderRadius: BorderRadius.circular(6)), child: WebIc(icon, size: 13, color: const Color(0xFF475569))),
        onTap,
      );

  Widget _side(String key, String icon, Color fill, Color ink, {bool border = false, VoidCallback? onTap}) => _tap(
        key,
        Container(width: 34, height: 30, alignment: Alignment.center, decoration: BoxDecoration(color: fill, border: border ? Border.all(color: _line) : null, borderRadius: BorderRadius.circular(8)), child: WebIc(icon, size: 18, color: ink)),
        onTap,
      );

  /// .cn-res: what the search found.
  Widget _results() => Container(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .4),
                  decoration: BoxDecoration(color: Colors.white, border: Border.all(color: wControl), borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Color(0x260F1C38), blurRadius: 24, offset: Offset(0, 8))]),
                  child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
                    for (final p in _found)
                      _tap(
                        'cn-res-${p['id']}',
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          child: Row(textDirection: TextDirection.ltr, children: [
                            Expanded(child: Text(_s.forms.dispName(p, part: false), textDirection: TextDirection.ltr, style: css(14, FontWeight.w700, wText, 21))),
                            if (countNum(p['price']) > 0) Text('${fmtNum(countNum(p['price']))} د.ع', style: css(12.5, FontWeight.w400, _mute, 20)),
                          ]),
                        ),
                        () => _add(p),
                      ),
                  ]),
                );

  /// .cn-dd: every group with its number of lines; a named one can be renamed or deleted.
  Widget _dropdown(List<(String, String)> names, String chosen, List<Json> rows) => Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .46),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: wControl), borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Color(0x260F1C38), blurRadius: 24, offset: Offset(0, 8))]),
        child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
          for (final n in names)
            GestureDetector(
              key: Key('cn-g-${n.$1}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() {
                _group = n.$1 == '*' ? null : n.$1;
                if (_group != null) _target = _group!;
                _open = false;
              }),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(color: n.$1 == chosen ? const Color(0xFFEEF2F9) : null, border: const Border(bottom: BorderSide(color: Color(0xFFF1F5F9)))),
                child: Row(children: [
                  SizedBox(width: 22, child: n.$1 == chosen ? const WebIc('lu_check', size: 18, color: wNavy) : null),
                  const SizedBox(width: 10),
                  Expanded(child: Text(n.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(14.4, n.$1 == chosen ? FontWeight.w800 : FontWeight.w400, wText, 22))),
                  const SizedBox(width: 10),
                  Text('${n.$1 == '*' ? rows.length : rows.where((r) => str(r['gid']) == n.$1).length}', style: css(12.5, FontWeight.w400, _mute, 20)),
                  if (n.$1 != '*' && n.$1.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    _side('cn-ge-${n.$1}', 'lu_pencil', Colors.white, wNavy, border: true, onTap: () => _renameGroup(n.$1, n.$2)),
                    const SizedBox(width: 6),
                    _side('cn-gx-${n.$1}', 'lu_trash', Colors.white, wNavy, border: true, onTap: () => _deleteGroup(n.$1, n.$2)),
                  ],
                ]),
              ),
            ),
        ]),
      );

  Widget _figure(String label, Json r, String what) {
    final id = '${r['id']}', key = '$id-$what';
    final node = _counts[key] ??= FocusNode();
    return Column(children: [
      Align(alignment: AlignmentDirectional.centerStart, child: Text(label, style: css(12, FontWeight.w400, _mute, 19))),
      const SizedBox(height: 2),
      _Figure(
        key: ValueKey(key),
        field: Key('cn-$what-$id'),
        value: str(r[what == 'cnt' ? 'cnt' : 'price']),
        node: node,
        onTyped: (v) => _typed(id, what, v),
        onDone: () => unawaited(_commit(id, what)),
        onNext: () => FocusScope.of(context).unfocus(),
      ),
    ]);
  }

  Widget _line0(Json r, Json? p, int number, bool first) {
    final pid = intOf(r['pid']), part = r['unit'] == 'part', t = _total(r), id = '${r['id']}';
    final name = p == null ? (str(r['nm']).isEmpty ? '#$pid' : str(r['nm'])) : _s.forms.dispName(p, part: part);
    final links = _maps(p?['links']);
    final linked = [for (final x in links) _s.products.where((q) => intOf(q['id']) == intOf(x['pid'])).firstOrNull].whereType<Json>().toList();
    return Container(
      key: Key('cnr-$id'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: _box(12),
      child: Row(key: _keys[id] ??= GlobalKey(), children: [
        // .cn-n, first from the right
        SizedBox(
          width: 22,
          child: Column(children: [
            if (first) _small('cn-up-$id', 'lu_chevron_up', () => _change(() => countReorder(_list, pid, number - 2))),
            _tap('cn-n-$id', Text('$number', style: css(13.6, FontWeight.w800, _mute, 21)), () => _place(r, number)),
            if (first) _small('cn-down-$id', 'lu_chevron_down', () => _change(() => countReorder(_list, pid, number))),
          ]),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(children: [
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                    width: double.infinity,
                    child: Text(name,
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.left,
                        style: css(14, FontWeight.w700, wText, 21).copyWith(decoration: TextDecoration.underline, decorationStyle: TextDecorationStyle.dotted, decorationColor: const Color(0xFF94A3B8))),
                  ),
                  Text(
                      p == null ? 'المادة غير متوفرة حالياً في السجل • المادة محفوظة' : '${part ? subTypeOf(p) : 'قطعة كاملة'} • بالنظام: ${countStock(p, r['unit'])}',
                      style: css(12.5, FontWeight.w400, _mute, 20)),
                  if (p != null)
                    _tap(
                      'cn-lk-$id',
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        const WebIc('lu_link', size: 13, color: _mute),
                        const SizedBox(width: 4),
                        Flexible(child: Text(linked.isEmpty ? 'ربط مادة مرافقة' : '${str(linked.first['name'])}${linked.length > 1 ? ' +${linked.length - 1}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12.5, FontWeight.w400, _mute, 20))),
                      ]),
                      () => _link(p),
                    ),
                ]),
              ),
              if (p != null) ...[
                const SizedBox(width: 6),
                SizedBox(width: 64, child: _figure('العدد', r, 'cnt')),
                const SizedBox(width: 6),
                SizedBox(width: 84, child: _figure('السعر', r, 'price')),
              ],
            ]),
            if (p != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [Text('المجموع', style: css(12, FontWeight.w400, _mute, 19)), const Spacer(), Text(t == null ? '' : fmtNum(t), style: css(14.4, FontWeight.w800, wText, 22))]),
              ),
          ]),
        ),
        const SizedBox(width: 6),
        // .cn-sd: barcode (green: has one), merge, move, delete; a lost item only delete
        Column(children: [
          if (p != null) ...[
            _side('cn-bc-$id', 'lu_scan_barcode', barcodesOf(p).isEmpty ? const Color(0xFFDC2626) : const Color(0xFF16A34A), Colors.white, onTap: () => _barcode(p)),
            const SizedBox(height: 4),
            _side('cn-mg-$id', 'lu_arrow_left_right', const Color(0xFFE0F2FE), const Color(0xFF0369A1), onTap: () => _merge(p)),
            const SizedBox(height: 4),
            Builder(builder: (at) => _side('cn-mv-$id', 'lu_folders', Colors.white, wNavy, border: true, onTap: () => _moveTo(at, {pid}, str(r['gid'])))),
            const SizedBox(height: 4),
          ],
          _side('cn-x-$id', 'lu_x', const Color(0xFFFEE2E2), const Color(0xFFB91C1C), onTap: () => _remove(r, name)),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    countRefresh(_list, items, hold: {..._priceTyped, for (final e in _s.counts.toApply) if (e['list'] == _list['id'] && e['what'] == 'price') e['row']});
    final rows = countRows(_list);
    final groups = [for (final x in countGroups(_list)) (str(x['id']), str(x['name']))];
    final names = <(String, String)>[('*', 'كل المجموعات'), ...groups, if (rows.any((r) => str(r['gid']).isEmpty)) ('', 'بدون مجموعة')];
    final chosen = _group ?? '*';
    _n0 = 0;
    // headers and lines, built only as they come into view
    final out = <Widget Function()>[];
    if (rows.isNotEmpty) {
      out.add(() => CountStatusCard(
            list: _list,
            items: items,
            stale: !_s.ready,
            onLine: (id) {
              // its group may not be the one shown
              setState(() => _group = null);
              _show(id);
            },
          ));
    }
    for (final g in [...groups, ('', 'بدون مجموعة')]) {
      if (_group != null && _group != g.$1) continue;
      final mine = rows.where((r) => str(r['gid']) == g.$1).toList();
      if (mine.isEmpty) continue;
      final order = <int>[];
      for (final r in mine) {
        if (!order.contains(intOf(r['pid']))) order.add(intOf(r['pid']));
      }
      out.add(() => Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (_group == null) Text(g.$2, style: css(16, FontWeight.w800, wNavy, 24)),
                  Text('${order.length} مادة • ${fmtNum(_sum(mine))} د.ع', style: css(12.5, FontWeight.w400, _mute, 20)),
                ]),
              ),
              Builder(
                builder: (at) => _tap(
                  'cn-gm-${g.$1}',
                  Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: _box(12),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('نقل الكل', style: css(12.8, FontWeight.w600, wNavy, 20)),
                      const SizedBox(width: 5),
                      const WebIc('lu_chevron_down', size: 13, color: wNavy),
                    ]),
                  ),
                  () => _moveTo(at, order.toSet(), g.$1),
                ),
              ),
            ]),
          ));
      final seen = <int>{};
      for (final r in mine) {
        final pid = intOf(r['pid']), first = seen.add(pid), number = order.indexOf(pid) + 1;
        out.add(() => _line0(r, items[pid], number, first));
      }
    }
    Widget action(String key, String? text, String icon, [VoidCallback? onTap]) => _tap(
          key,
          Container(
            height: 44,
            constraints: const BoxConstraints(minWidth: 42),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: wNavy, borderRadius: BorderRadius.circular(12)),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              WebIc(icon, size: 17, color: Colors.white),
              if (text != null) ...[const SizedBox(width: 6), Text(text, style: css(13.6, FontWeight.w700, Colors.white, 21))],
            ]),
          ),
          onTap,
        );
    return Scaffold(
      backgroundColor: _page,
      body: Column(children: [
        WebHeader(
          title: str(_list['name']),
          icon: const SizedBox.shrink(),
          actions: headerTools(context),
          close: HeaderClose.back,
          trailing: Padding(padding: const EdgeInsetsDirectional.only(end: 52), child: Text(_dmy(_list['date']), style: css(12.8, FontWeight.w400, Colors.white70, 20))),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(children: [
            Expanded(
              child: Hanging(
                show: _found.isNotEmpty,
                list: (_) => _results(),
                child: Container(
                height: 48,
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: Colors.white, border: Border.all(color: wControl), borderRadius: BorderRadius.circular(12)),
                child: TextField(
                  key: const Key('cn-q'),
                  controller: _q,
                  onChanged: _search,
                  onSubmitted: _enter,
                  style: css(16, FontWeight.w400, wText, 24),
                  decoration: InputDecoration.collapsed(hintText: 'امسح الباركود أو اكتب اسم المادة', hintStyle: css(16, FontWeight.w400, _mute, 24)),
                ),
              ),
              ),
            ),
            const SizedBox(width: 8),
            _square('cn-cam', 'lu_scan_barcode', _scan),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(children: [
            Expanded(
              child: Hanging(
                show: _open,
                outKey: const Key('cn-g-out'),
                onOut: () => setState(() => _open = false),
                list: (_) => _dropdown(names, chosen, rows),
                child: _tap(
                'cn-gsel',
                Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: wNavy, width: 2))),
                  child: Row(children: [
                    Expanded(child: Text(names.firstWhere((n) => n.$1 == chosen, orElse: () => names.first).$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(14.4, FontWeight.w800, wText, 22))),
                    WebIc(_open ? 'lu_chevron_up' : 'lu_chevron_down', size: 16, color: wText),
                  ]),
                ),
                () => setState(() => _open = !_open),
              ),
              ),
            ),
            const SizedBox(width: 12),
            _square('cn-gadd', 'lu_plus', _newGroup, size: 44, radius: 22),
          ]),
        ),
        if (_list['apply'] == false)
          Text('تحديث المخزن متوقف لهذه القائمة', key: const Key('cn-off'), style: css(12.5, FontWeight.w700, const Color(0xFFB45309), 20)),
        if (_s.counts.waits(_list['id']) || _s.counts.toApply.any((e) => e['list'] == _list['id']))
          Text('محفوظ على الهاتف، بانتظار الإرسال', key: const Key('cn-waits'), style: css(12.5, FontWeight.w700, const Color(0xFFB45309), 20)),
        Expanded(
          child: ListView.builder(
                key: const Key('count-list'),
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                itemCount: out.isEmpty ? 1 : out.length,
                itemBuilder: (_, i) => out.isEmpty ? _empty('امسح باركود أو ابحث عن مادة لإضافتها.') : out[i](),
              ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: _line))),
          child: Row(children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Row(key: const Key('cn-total'), crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  Text('المجموع', style: css(16, FontWeight.w400, wText, 24)),
                  const SizedBox(width: 6),
                  Text(fmtNum(_sum(rows)), style: css(18.4, FontWeight.w800, wText, 28)),
                  const SizedBox(width: 6),
                  Text('د.ع', style: css(12, FontWeight.w400, _mute, 19)),
                ]),
              ),
            ),
            const SizedBox(width: 8),
            action('cn-print', 'طباعة', 'lu_printer', () => countPrint(context, _s, _list, items)),
            const SizedBox(width: 6),
            action('cn-excel', 'Excel', 'lu_download', () => countExcel(context, _s, _list, items)),
            const SizedBox(width: 6),
            action('cn-set', null, 'lu_settings', _settings),
          ]),
        ),
      ]),
    );
  }
}

/// «إعدادات القائمة»: nothing changes until «حفظ», which gives back the changed
/// fields.
class _CountSettings extends StatefulWidget {
  const _CountSettings(this.list, this.items);
  final Json list;
  final Map<int, Json> items;
  @override
  State<_CountSettings> createState() => _CountSettingsState();
}

class _CountSettingsState extends State<_CountSettings> {
  late final _name = TextEditingController(text: str(widget.list['name']));
  late String _date = str(widget.list['date']);
  late bool _apply = widget.list['apply'] != false, _frozen = widget.list['frozen'] == true;

  /// A copy: restored lines are kept only with «حفظ».
  late final Json _copy = (jsonDecode(jsonEncode(widget.list)) as Map).cast<String, dynamic>();
  bool _restored = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await regPickDate(context, initial: DateTime.tryParse(_date) ?? DateTime.now(), first: DateTime(2015), last: DateTime(2100));
    if (d != null && mounted) setState(() => _date = '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}');
  }

  /// cnRestoreRows.
  Future<void> _deleted() async {
    final all = countDeleted(_copy);
    if (all.isEmpty) return webToast(context, 'لا توجد مواد محذوفة');
    final pick = {for (final x in all) x.pid};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, draw) => Dialog(
          backgroundColor: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('المواد المحذوفة (${all.length})', style: css(18, FontWeight.w800, wNavy, 27)),
              const SizedBox(height: 4),
              Text('تعود المادة المسترجعة إلى مكانها السابق في القائمة.', style: css(12, FontWeight.w400, _mute, 18)),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final x in all)
                    CheckboxListTile(
                      key: Key('cn-back-${x.pid}'),
                      contentPadding: EdgeInsets.zero,
                      activeColor: _teal,
                      title: Text(str(widget.items[x.pid]?['name'] ?? (x.name.isEmpty ? '#${x.pid}' : x.name)), textDirection: TextDirection.ltr, style: css(14, FontWeight.w700, wText, 21)),
                      value: pick.contains(x.pid),
                      onChanged: (v) => draw(() => v == true ? pick.add(x.pid) : pick.remove(x.pid)),
                    ),
                ]),
              ),
              const SizedBox(height: 10),
              webDialogButton('استرجاع المحدد', wNavy, Colors.white, () => Navigator.pop(c, true), key: const Key('cn-back-ok')),
              const SizedBox(height: 8),
              webDialogButton('إغلاق', const Color(0xFFEEF2F7), wText, () => Navigator.pop(c, false)),
            ]),
          ),
        ),
      ),
    );
    if (ok != true || pick.isEmpty || !mounted) return;
    setState(() {
      countRestore(_copy, pick);
      _restored = true;
    });
  }

  void _save() {
    final l = widget.list, out = <String, dynamic>{};
    final name = _name.text.trim();
    if (name.isNotEmpty && name != str(l['name'])) out['name'] = name;
    if (_date != str(l['date'])) out['date'] = _date;
    if (_apply != (l['apply'] != false)) out['apply'] = _apply;
    if (_restored) {
      out['rows'] = _copy['rows'];
      out['trash'] = _copy['trash'];
    }
    if (_frozen != (l['frozen'] == true)) {
      out['frozen'] = _frozen;
      out['frozenAt'] = _frozen ? DateTime.now().toUtc().toIso8601String() : '';
      if (_frozen) {
        // the stock's count at that moment
        final rows = countRows(_restored ? _copy : l);
        for (final r in rows) {
          final p = widget.items[intOf(r['pid'])];
          r['fz'] = p == null ? '' : countStock(p, r['unit']);
        }
        out['rows'] = rows;
      }
    }
    Navigator.pop(context, out.isEmpty ? null : out);
  }

  Future<void> _delete() async {
    final ok = await appConfirm(context, title: 'حذف قائمة الجرد «${str(widget.list['name'])}»؟', text: 'لا يتأثر المخزن، لكن القائمة تُحذف نهائياً.', confirm: 'حذف');
    if (ok && mounted) Navigator.pop(context, <String, dynamic>{'_delete': true});
  }

  Widget _label(String text) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(text, style: css(14.4, FontWeight.w700, _mute, 22)));

  Widget _box48({Key? key, required Widget child, VoidCallback? onTap}) => GestureDetector(
        key: key,
        onTap: onTap,
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: AlignmentDirectional.centerStart,
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xFFCBD5E1)), borderRadius: BorderRadius.circular(14)),
          child: child,
        ),
      );

  /// The web's switch: green with a tick when on, grey when off.
  Widget _switch(String key, String title, String note, bool on, VoidCallback flip) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          key: Key(key),
          behavior: HitTestBehavior.opaque,
          onTap: flip,
          child: Row(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 60,
              height: 36,
              padding: const EdgeInsets.all(4),
              alignment: on ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
              decoration: BoxDecoration(color: on ? _teal : const Color(0xFF718096), borderRadius: BorderRadius.circular(18)),
              child: Container(
                width: 28,
                height: 28,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: on ? const Center(child: WebIc('lu_check', size: 18, color: _teal)) : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: css(15, FontWeight.w700, wText, 23))),
          ]),
        ),
        const SizedBox(height: 6),
        Text(note, style: css(12, FontWeight.w400, _mute, 18)),
      ]);

  Widget _button(String key, String text, Color fill, Color ink, VoidCallback onTap) => Expanded(
        child: GestureDetector(
          key: Key(key),
          onTap: onTap,
          child: Container(
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(14)),
            child: Text(text, style: css(15, FontWeight.w800, ink, 23)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l = widget.list, gone = countDeleted(_copy).length;
    final since = l['frozen'] == true && str(l['frozenAt']).isNotEmpty ? 'مثبّتة منذ ${_dmy(l['frozenAt'])}. ' : '';
    const soft = Color(0xFFEEF2F7);
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebHeader(title: 'إعدادات القائمة', icon: const SizedBox.shrink(), actions: headerTools(context), close: HeaderClose.back),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            _label('اسم القائمة'),
            _box48(child: TextField(key: const Key('cn-set-name'), controller: _name, style: css(16, FontWeight.w400, wText, 24), decoration: const InputDecoration.collapsed(hintText: 'اسم القائمة'))),
            const SizedBox(height: 16),
            _label('التاريخ'),
            _box48(
              key: const Key('cn-set-date'),
              onTap: _pickDate,
              child: Row(mainAxisSize: MainAxisSize.min, children: [const WebIc('lu_calendar_days', size: 18, color: wText), const SizedBox(width: 8), Text(_dmy(_date), style: css(16, FontWeight.w400, wText, 24))]),
            ),
            const SizedBox(height: 20),
            _switch('cn-set-apply', 'تحديث المخزن من الجرد', _apply ? 'العدد والسعر المُدخلان هنا يُعدّلان المخزن.' : 'للتسجيل فقط، المخزن لا يتغير.', _apply, () => setState(() => _apply = !_apply)),
            const SizedBox(height: 20),
            _switch('cn-set-frozen', 'تثبيت أعداد الجرد', _frozen ? '${since}البيع والشراء لا يغيّران أعداد القائمة.' : 'أعداد القائمة تتغير تلقائياً مع البيع والشراء.', _frozen, () => setState(() => _frozen = !_frozen)),
            if (gone > 0) ...[
              const SizedBox(height: 24),
              GestureDetector(
                key: const Key('cn-set-gone'),
                onTap: _deleted,
                child: Container(height: 44, alignment: Alignment.center, color: const Color(0xFFEFEFEF), child: Text('المواد المحذوفة ($gone)', style: css(15, FontWeight.w400, wText, 23))),
              ),
            ],
          ]),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: _line))),
          child: Row(children: [
            _button('cn-set-save', 'حفظ', wNavy, Colors.white, _save),
            const SizedBox(width: 10),
            _button('cn-set-delete', 'حذف القائمة', soft, const Color(0xFF475569), _delete),
            const SizedBox(width: 10),
            _button('cn-set-close', 'إغلاق', soft, const Color(0xFF475569), () => Navigator.pop(context)),
          ]),
        ),
      ]),
    );
  }
}

/// A line's count or price: typed in place, applied when the field is left.
class _Figure extends StatefulWidget {
  const _Figure({super.key, required this.field, required this.value, required this.node, required this.onTyped, required this.onDone, required this.onNext});
  final Key field;
  final String value;
  final FocusNode node;
  final ValueChanged<String> onTyped;
  final VoidCallback onDone, onNext;
  @override
  State<_Figure> createState() => _FigureState();
}

class _FigureState extends State<_Figure> {
  late final _c = TextEditingController(text: widget.value);
  bool _edited = false;

  @override
  void initState() {
    super.initState();
    widget.node.addListener(_focus);
  }

  void _focus() {
    if (widget.node.hasFocus) {
      _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length);
    } else {
      _done();
    }
  }

  void _done() {
    if (!_edited) return;
    _edited = false;
    widget.onDone();
  }

  @override
  void didUpdateWidget(_Figure old) {
    super.didUpdateWidget(old);
    // the stock moved, or another line changed it
    if (!widget.node.hasFocus && _c.text != widget.value) _c.text = widget.value;
  }

  @override
  void dispose() {
    widget.node.removeListener(_focus);
    // scrolled away while being typed in: what was typed still counts
    if (_edited) scheduleMicrotask(widget.onDone);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: wControl), borderRadius: BorderRadius.circular(12)),
        child: TextField(
          key: widget.field,
          controller: _c,
          focusNode: widget.node,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          style: css(16, FontWeight.w400, wText, 24),
          decoration: const InputDecoration.collapsed(hintText: ''),
          onChanged: (v) {
            _edited = true;
            widget.onTyped(v);
          },
          onSubmitted: (_) {
            _done();
            widget.onNext();
          },
        ),
      );
}
