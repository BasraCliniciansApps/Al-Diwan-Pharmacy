// «ملصقات الباركود» (web labels.js lblDlgHtml): printing and the barcodes made
// here, the paper, what the label says and its first page. «طباعة» opens the
// app's preview with print, share and save.
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/barcode.dart';
import '../../core/js.dart';
import '../../core/labels.dart';
import '../../core/stock.dart';
import '../app_state.dart';
import '../print/labels.dart';
import '../stock_changes.dart';
import '../widgets/common.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/drop_list.dart';
import '../web/header.dart';
import '../web/switch.dart';
import '../web/tools.dart';
import 'print.dart';
import '../web/tab_strip.dart';

const _key = 'label_cfg';

/// Without [items] the screen chooses them itself (the home tile).
Future<void> openLabels(BuildContext context, [List<LabelItem>? items]) async {
  final s = AppScope.read(context);
  final c = <String, dynamic>{...labelDefaults};
  try {
    final saved = await s.db.getDevice(_key);
    if (saved != null) c.addAll((jsonDecode(saved) as Map).cast<String, dynamic>());
  } on FormatException {
    // settings that cannot be read are the usual ones again
  }
  if (!context.mounted) return;
  await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => LabelsScreen(items ?? const [], c, picker: items == null)));
}

/// The nearest date of a batch that still has some, as month/year.
String _expiryOf(Json p) {
  var best = '';
  for (final b in getBatches(p)) {
    final e = str(b['e']);
    if (e.isNotEmpty && (intOf(b['q']) > 0 || intOf(b['l']) > 0) && (best.isEmpty || e.compareTo(best) < 0)) best = e;
  }
  final m = RegExp(r'^(\d{4})-(\d{2})').firstMatch(best);
  return m == null ? best : '${m[2]}/${m[1]}';
}

class LabelsScreen extends StatefulWidget {
  const LabelsScreen(this.items, this.config, {this.picker = false, super.key});
  final bool picker;
  final List<LabelItem> items;
  final Map<String, dynamic> config;
  @override
  State<LabelsScreen> createState() => _LabelsState();
}

/// A code this app made: 13 digits from 2 with a right check digit.
bool _internal(String b) => RegExp(r'^2\d{12}$').hasMatch(b) && '${ean13Check(b.substring(0, 12))}' == b[12];

const _line = Color(0xFFE2E8F0), _slate = Color(0xFF334155);

class _LabelsState extends State<LabelsScreen> {
  late final Map<String, dynamic> c = widget.config;
  late List<LabelItem> items = widget.items;
  final _typed = <String, TextEditingController>{};
  final _search = TextEditingController();
  final _chosen = <int>{};
  int _tab = 1, _draw = 0;
  bool _more = false, _started = false;
  ui.Image? _page;
  int _paper = 384;

  // the choosing of what to print (labels.js lblPickRecalc)
  final _add = TextEditingController();
  final _picked = <int>[];
  String _src = 'nobc';
  List<Json> _without = const [];
  bool _making = false;

  void _recalc() {
    final s = AppScope.read(context);
    final act = s.products.where((p) => !truthy(p['arch']));
    final base = switch (_src) {
      'nobc' => act.where((p) => barcodesOf(p).isEmpty),
      'cnobc' => act.where((p) => p['counted'] == true && barcodesOf(p).isEmpty),
      'all' => act,
      _ => const <Json>[],
    }
        .toList();
    final ids = {for (final p in base) intOf(p['id'])};
    final all = [
      ...base,
      for (final id in _picked)
        if (!ids.contains(id)) ...act.where((p) => intOf(p['id']) == id),
    ];
    _without = [for (final p in all) if (barcodesOf(p).isEmpty) p];
    items = [
      for (final p in all)
        if (barcodesOf(p).isNotEmpty) LabelItem(name: str(p['name']), code: barcodesOf(p).first, price: num0(p['price']).toDouble(), expiry: _expiryOf(p))
    ];
  }

  void _chose(VoidCallback change) {
    setState(() {
      change();
      _recalc();
    });
    _refresh();
  }

  /// A new internal code for each item that has none, saved as the item's own
  /// form saves it (waits on the phone without a network). Stops at a refusal.
  Future<void> _generate() async {
    final s = AppScope.read(context);
    final list = [..._without];
    if (_making || list.isEmpty) return;
    final yes = await appConfirm(context, title: 'توليد الباركود؟', text: 'يُنشأ باركود داخلي ويُحفظ لـ ${list.length} مادة بلا باركود.', confirm: 'توليد');
    if (!yes || !mounted) return;
    setState(() => _making = true);
    final made = <int>[];
    String? why;
    await s.busy(() async {
      var last = int.tryParse(await s.db.getDevice('lbl_seq') ?? '') ?? 0;
      final taken = <String>{};
      for (final p in list) {
        final next = nextInternalCode(last, s.products, (c) => taken.contains(c) || s.barcodes.find(c) != null);
        final id = intOf(p['id']);
        try {
          await s.saveStock(pid: id, type: 'form', body: {'edit': {'barcodes': [next.code]}});
        } catch (e) {
          why = '${str(p['name'])}: $e';
          return;
        }
        last = next.seq;
        taken.add(next.code);
        made.add(id);
        await s.db.setDevice('lbl_seq', '$last');
      }
    });
    if (!mounted) return;
    // what was made is shown ready to print
    _chose(() {
      _making = false;
      if (made.isEmpty) return;
      _src = 'pick';
      _picked
        ..clear()
        ..addAll(made);
    });
    if (why case final w?) {
      await webAlert(context, 'توقف التوليد', text: 'تم ${made.length} من ${list.length}.\n$w');
    } else {
      await webAlert(context, 'تم توليد الباركودات', success: true);
    }
  }

  List<Widget> _choosing(AppState s) {
    final q = _add.text.trim();
    final found = q.isEmpty ? const <Json>[] : s.search(q, where: (p) => !_picked.contains(intOf(p['id']))).take(8).toList();
    Widget row(Key key, String name, String mark, VoidCallback onTap) => GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(child: Text(name, style: css(13.6, FontWeight.w700, wText, 21))),
              Text(mark, style: css(14.4, FontWeight.w800, wNavy, 22)),
            ]),
          ),
        );
    return [
      _field(
        'المواد المطلوب طباعتها',
        Builder(
          builder: (context) {
            const options = [('nobc', 'المواد التي بلا باركود'), ('cnobc', 'المواد المجرودة التي بلا باركود'), ('all', 'كل المواد'), ('pick', 'اختيار مواد بالاسم')];
            return GestureDetector(
              key: const Key('lb-src'),
              onTap: () async {
                final v = await dropList(context, options, _src, 'lb-src');
                if (v != null && mounted) _chose(() => _src = v.$1);
              },
              child: Container(
                height: 48,
                decoration: _box,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(children: [
                  Expanded(child: Text(options.firstWhere((o) => o.$1 == _src).$2, style: css(14.4, FontWeight.w400, wText, 22))),
                  const WebIc('lu_chevron_down', size: 16, color: wText),
                ]),
              ),
            );
          },
        ),
      ),
      Container(
        height: 48,
        margin: const EdgeInsets.only(bottom: 8),
        decoration: _box,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        child: TextField(key: const Key('lb-add'), controller: _add, onChanged: (_) => setState(() {}), style: css(14.4, FontWeight.w400, wText, 22), decoration: const InputDecoration.collapsed(hintText: 'إضافة مادة أخرى: ابحث باسمها...')),
      ),
      for (final p in found)
        row(Key('lb-res-${p['id']}'), str(p['name']), '＋', () => _chose(() {
              _picked.add(intOf(p['id']));
              _add.clear();
            })),
      for (final id in _picked.take(60))
        row(Key('lb-chip-$id'), str(s.products.where((p) => intOf(p['id']) == id).firstOrNull?['name']), '✕', () => _chose(() => _picked.remove(id))),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.picker) _recalc();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void dispose() {
    for (final t in _typed.values) {
      t.dispose();
    }
    _search.dispose();
    _add.dispose();
    _page?.dispose();
    super.dispose();
  }

  /// Keeps the settings and draws the first page again.
  Future<void> _refresh() async {
    final mine = ++_draw;
    final s = AppScope.read(context);
    await s.db.setDevice(_key, jsonEncode(c));
    final paper = (await s.printSettings()).width;
    final few = {...c, 'copies': '${min(labelCopies(c), 100)}'};
    final r = await renderLabels(few, items, paper: paper);
    final image = r.preview.isEmpty ? null : await r.preview.first.image();
    if (!mounted || mine != _draw) {
      image?.dispose();
      return;
    }
    final old = _page;
    setState(() {
      _page = image;
      _paper = paper;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  void _set(String k, Object v) {
    setState(() => c[k] = v);
    _refresh();
  }

  BoxDecoration get _box => BoxDecoration(color: Colors.white, border: Border.all(color: wControl), borderRadius: BorderRadius.circular(12));

  Widget _field(String label, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: css(12.8, FontWeight.w700, _slate, 20)),
          const SizedBox(height: 4),
          child,
        ]),
      );

  /// [sheet]: a measure of the sheet; typing it makes the sheet a typed one.
  Widget _input(String k, String label, {bool number = true, bool sheet = false}) => _field(
        label,
        Container(
          height: 48,
          decoration: _box,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          child: TextField(
            key: Key('lb-$k'),
            controller: _typed[k] ??= TextEditingController(text: '${c[k]}'),
            keyboardType: number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : TextInputType.text,
            textDirection: number ? TextDirection.ltr : TextDirection.rtl,
            onChanged: (v) {
              if (sheet && c['sheet'] != 'custom') c['sheet'] = 'custom';
              _set(k, v);
            },
            style: css(14.4, FontWeight.w400, wText, 22),
            decoration: const InputDecoration.collapsed(hintText: ''),
          ),
        ),
      );

  Widget _two(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);

  Widget _switch(String k, String label) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(child: Text(label, style: css(13.6, FontWeight.w700, wText, 21))),
          WebSwitch(key: Key('lb-$k'), on: c[k] == true, onTap: () => _set(k, c[k] != true)),
        ]),
      );

  Widget _choice(String k, String label, List<(String, String)> options) => _field(
        label,
        Builder(
          builder: (context) => GestureDetector(
            key: Key('lb-$k'),
            onTap: () async {
              final v = await dropList(context, options, '${c[k]}', 'lb-$k');
              if (v != null && mounted) _set(k, v.$1);
            },
            child: Container(
              height: 48,
              decoration: _box,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(children: [
                Expanded(child: Text(options.where((o) => o.$1 == '${c[k]}').firstOrNull?.$2 ?? options.first.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(14.4, FontWeight.w400, wText, 21))),
                const WebIc('lu_chevron_down', size: 16, color: wText),
              ]),
            ),
          ),
        ),
      );

  Widget _head(String text) => Container(
        margin: const EdgeInsets.only(top: 4, bottom: 8),
        padding: const EdgeInsets.only(bottom: 4),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _line))),
        child: Text(text, style: css(12.8, FontWeight.w800, wNavy, 20)),
      );

  Widget _button(String key, String text, VoidCallback? onTap, {String? icon, bool filled = true}) => Opacity(
        opacity: onTap == null ? .45 : 1,
        child: GestureDetector(
          key: Key(key),
          onTap: onTap,
          child: Container(
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: filled ? wNavy : Colors.white, border: Border.all(color: filled ? wNavy : const Color(0xFFCBD5E1), width: 1.5), borderRadius: BorderRadius.circular(12)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[WebIc(icon, size: 16, color: filled ? Colors.white : wNavy), const SizedBox(width: 7)],
              Text(text, style: css(13.6, FontWeight.w800, filled ? Colors.white : wNavy, 21)),
            ]),
          ),
        ),
      );

  Widget _info() {
    final n = items.length * labelCopies(c);
    final String text;
    if (c['target'] == 'th') {
      final d = rollDims(c, _paper);
      text = '$n ملصق · ${fmtNum(d.w / 8)}×${fmtNum(d.h / 8)} ملم · ${d.cols} بالصف · ورق ${_paper == 384 ? '58' : '80'} ملم';
    } else {
      final g = sheetGeom(c);
      final before = min(max(1, intOf(c['start'])), g.per) - 1;
      text = '$n ملصق على ${(before + n + g.per - 1) ~/ g.per} صفحة · ${g.per} ملصقاً في الصفحة (${fmtNum(g.w)}×${fmtNum(g.h)} ملم)';
    }
    return Text(text, style: css(12.8, FontWeight.w400, const Color(0xFF475569), 20));
  }

  List<Widget> _printing(AppState s) {
    final roll = c['target'] == 'th';
    return [
      if (widget.picker) ..._choosing(s),
      Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('المواد: ${items.length} بباركود${_without.isEmpty ? '' : ' · ${_without.length} بلا باركود (لن تُطبع)'}', style: css(12.8, FontWeight.w400, const Color(0xFF475569), 20))),
      if (_without.isNotEmpty && s.can('stockEdit')) ...[
        _button('lb-gen', 'توليد الباركود (${_without.length})', _making ? null : _generate),
        const SizedBox(height: 10),
      ],
      _choice('target', 'الطباعة على', const [('a4', 'ورق A4 (صفحات ملصقات)'), ('th', 'طابعة حرارية (رول ملصقات)')]),
      if (roll) ...[
        _choice('size', 'قياس الملصق', labelRolls),
        if (c['size'] == 'custom') _two(_input('thW', 'عرض الملصق (ملم)'), _input('thH', 'ارتفاع الملصق (ملم)')),
        _two(_input('gap', 'الفاصل بين الملصقين (ملم)'), _input('perRow', 'ملصقات بالصف (0 = تلقائي)')),
        _two(_input('tear', 'تغذية الورق بعد الطباعة (ملم)'), _input('ox', 'إزاحة أفقية (ملم، سالب = يسار)')),
      ] else ...[
        _choice('sheet', 'نوع تقسيم الورقة (A4)', [for (final s in labelSheets) ('${s[0]}', '${s[0]} ملصقاً — ${s[1]}×${s[2]} — ${s[3]}×${s[4]} ملم'), ('custom', 'مخصّص (أدخل القياسات)')]),
        _two(_input('cols', 'عدد الأعمدة', sheet: true), _input('rows', 'عدد الصفوف', sheet: true)),
        _two(_input('w', 'عرض الملصق (ملم)', sheet: true), _input('h', 'ارتفاع الملصق (ملم)', sheet: true)),
        _two(_input('gx', 'مسافة أفقية (ملم)', sheet: true), _input('gy', 'مسافة عمودية (ملم)', sheet: true)),
        _two(_input('ml', 'هامش أيسر (فارغ = وسط)', sheet: true), _input('mt', 'هامش علوي (فارغ = وسط)', sheet: true)),
      ],
      _head('محتوى الملصق'),
      _switch('name', 'اسم المادة'),
      _switch('num', 'رقم الباركود تحت الخطوط'),
      _switch('price', 'السعر'),
      _switch('shop', 'اسم الصيدلية'),
      if (roll) _switch('exp', 'تاريخ الانتهاء (أقرب دفعة متوفرة)'),
      if (c['shop'] == true) _input('shopName', 'اسم الصيدلية على الملصق', number: false),
      const SizedBox(height: 6),
      roll ? _input('copies', 'عدد النسخ لكل مادة') : _two(_input('copies', 'عدد النسخ لكل مادة'), _input('start', 'البدء من الملصق رقم')),
      if (!roll) ...[
        GestureDetector(
          key: const Key('lb-more'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _more = !_more),
          child: SizedBox(
            height: 44,
            child: Row(children: [WebIc(_more ? 'lu_chevron_down' : 'lu_chevron_left', size: 15, color: wText), const SizedBox(width: 6), Text('ضبط الإزاحة والتجربة', style: css(13.1, FontWeight.w800, wText, 20))]),
          ),
        ),
        if (_more) ...[
          _two(_input('offX', 'إزاحة أفقية (سالب = يسار)'), _input('offY', 'إزاحة عمودية (سالب = أعلى)')),
          _switch('guides', 'إظهار حدود الملصقات (للتجربة على ورقة عادية)'),
        ],
      ],
      _head(roll ? 'معاينة الملصق' : 'معاينة الصفحة الأولى'),
      if (_page case final page?)
        Container(
          key: const Key('lb-page'),
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: _line), borderRadius: BorderRadius.circular(10)),
          child: AspectRatio(aspectRatio: page.width / page.height, child: RawImage(image: page, fit: BoxFit.contain, filterQuality: FilterQuality.medium)),
        ),
      const SizedBox(height: 10),
      _info(),
      const SizedBox(height: 10),
      Text('يُحفظ نوع الورقة وخياراتك تلقائياً كإعداد افتراضي لهذا الجهاز.', style: css(12, FontWeight.w400, wMute, 18)),
    ];
  }

  List<Widget> _madeHere(AppState s) {
    final all = <(Json, List<String>, int)>[];
    for (final p in s.products) {
      final codes = barcodesOf(p);
      final mine = codes.where(_internal).toList();
      if (mine.isNotEmpty) all.add((p, mine, codes.length - mine.length));
    }
    final q = _search.text.trim().toLowerCase();
    final list = all.where((x) => q.isEmpty || str(x.$1['name']).toLowerCase().contains(q) || x.$2.any((b) => b.contains(q))).take(150).toList();
    final allOn = list.isNotEmpty && list.every((x) => _chosen.contains(intOf(x.$1['id'])));
    void flip(int id) => setState(() => _chosen.contains(id) ? _chosen.remove(id) : _chosen.add(id));
    Widget tick(bool on) => Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? const Color(0xFF0F766E) : Colors.white, border: Border.all(color: on ? const Color(0xFF0F766E) : const Color(0xFF94A3B8), width: 2), borderRadius: BorderRadius.circular(8)),
          child: on ? const WebIc('lu_check', size: 16, color: Colors.white) : null,
        );
    return [
      Text('مواد لها باركود مولَّد داخلياً: ${all.length}${all.length > list.length ? ' · المعروض ${list.length}' : ''}', style: css(12.8, FontWeight.w400, const Color(0xFF475569), 20)),
      const SizedBox(height: 4),
      Text('الباركود الداخلي رقم من 13 خانة يبدأ بـ 2 وقد ولّده التطبيق. الباركود الخارجي (الأصلي) لا يُمسّ.', textAlign: TextAlign.center, style: css(12, FontWeight.w400, wMute, 19)),
      const SizedBox(height: 8),
      Container(
        height: 48,
        decoration: _box,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        child: TextField(key: const Key('lb-find'), controller: _search, onChanged: (_) => setState(() {}), style: css(14.4, FontWeight.w400, wText, 22), decoration: InputDecoration.collapsed(hintText: 'ابحث بالاسم أو الرقم...', hintStyle: css(14.4, FontWeight.w400, wMute, 22))),
      ),
      GestureDetector(
        key: const Key('lb-all'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() {
          for (final x in list) {
            allOn ? _chosen.remove(intOf(x.$1['id'])) : _chosen.add(intOf(x.$1['id']));
          }
        }),
        child: SizedBox(height: 48, child: Row(children: [Expanded(child: Text('تحديد كل المعروض', style: css(13.6, FontWeight.w700, wText, 21))), tick(allOn)])),
      ),
      if (list.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('لا توجد باركودات داخلية.', style: css(12.8, FontWeight.w400, const Color(0xFF475569), 20))),
      for (final x in list)
        GestureDetector(
          key: Key('lb-int-${x.$1['id']}'),
          onTap: () => flip(intOf(x.$1['id'])),
          child: Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: _line), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(str(x.$1['name']), style: css(13.6, FontWeight.w700, wText, 21)),
                  Text('${x.$2.join(' · ')}${x.$3 > 0 ? ' (+${x.$3} باركود آخر محفوظ)' : ''}', textDirection: TextDirection.ltr, style: css(12, FontWeight.w400, wMute, 19)),
                ]),
              ),
              const SizedBox(width: 10),
              tick(_chosen.contains(intOf(x.$1['id']))),
            ]),
          ),
        ),
      const SizedBox(height: 4),
      _button('lb-int-print', 'طباعة ملصقات المحدد (${_chosen.length})', _chosen.isEmpty
          ? null
          : () {
              setState(() {
                _src = 'pick';
                _picked
                  ..clear()
                  ..addAll(_chosen);
                items = [
                  for (final x in all)
                    if (_chosen.contains(intOf(x.$1['id']))) LabelItem(name: str(x.$1['name']), code: x.$2.first, price: num0(x.$1['price']).toDouble())
                ];
                _tab = 1;
              });
              _refresh();
            }, icon: 'lu_printer'),
    ];
  }

  void _print() {
    final config = {...c}, list = items;
    Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => PrintPreviewScreen(
                  title: 'ملصقات الباركود',
                  name: 'labels',
                  fileTitle: 'ملصقات الباركود',
                  render: (p) => renderLabels(config, list, paper: p.width),
                )));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: 'ملصقات الباركود', icon: const WebIc('lu_scan_barcode', size: 20.16, color: wTitle), titleTop: 57.9, actions: headerTools(context), onClose: () => Navigator.pop(context)),
        Expanded(
          child: ListView(key: const Key('labels'), padding: const EdgeInsets.fromLTRB(16, 14, 16, 14), children: [
            TabStrip(tabs: const [('1', 'lb-tab-print', 'الطباعة'), ('2', 'lb-tab-int', 'الباركودات الداخلية')], icons: const ['lu_printer', 'lu_scan_barcode'], on: '$_tab', onTap: (v) => setState(() => _tab = int.parse(v))),
            const SizedBox(height: 8),
            ..._tab == 1 ? _printing(s) : _madeHere(s),
          ]),
        ),
        Container(
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: _line))),
          padding: EdgeInsets.fromLTRB(14, 10, 14, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            if (_tab == 1) ...[Expanded(child: _button('lb-go', 'طباعة', items.isEmpty ? null : _print, icon: 'lu_printer')), const SizedBox(width: 10)],
            Expanded(child: _button('lb-close', 'إغلاق', () => Navigator.pop(context), filled: false)),
          ]),
        ),
      ]),
    );
  }
}
