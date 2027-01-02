// «سجل الأدوية» (catalog.js): every item in the order it was entered, with the
// filters, merge, archive, barcode, count and price on each, and several chosen
// at once for labels, archive or taking back a count.
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/js.dart';
import '../../core/labels.dart';
import '../../core/register.dart';
import '../../core/barcode.dart';
import '../../core/search.dart';
import '../../core/stock.dart';
import '../app_state.dart';
import '../web/css.dart';
import '../selling.dart';
import '../stock_changes.dart';
import '../web/drop_list.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/tools.dart';
import 'count_line.dart';
import 'item_actions.dart';
import 'item_form.dart';
import 'labels_screen.dart';
import 'stock_forms.dart';

const _navy = Color(0xFF0F1C38), _muted = Color(0xFF64748B), _line = Color(0xFFE2E8F0), _bg = Color(0xFFF8FAFC);
const _tick = Color(0xFFF59E0B);
const _red = Color(0xFFB91C1C), _green = Color(0xFF047857), _amber = Color(0xFF92400E);

/// «أرشفة» as Saad drew it (2/1/2027): an open file box with its papers, in its
/// own two colours (WebIc paints one).
const _archiveSvg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" fill="none" stroke="#4A5F69" stroke-width="2.6" stroke-linejoin="round" stroke-linecap="round"><path d="M9 20V4h26v7"/><path d="M4 19h5"/><path d="M15 32V11h26v21" fill="#fff"/><path d="M20 17h16M20 22h16M20 27h16" stroke="#E86C24"/><path d="M6.8 20.5H9v2.4z M41.5 28.5l2.6 3h-2.6z" fill="#E86C24" stroke="none"/><path d="M4 19v13l12 13V32z" fill="#fff"/><path d="M41 28l4 4M9 20l6 7"/><path d="M16 32h9v4h11v-4h9v13H16z" fill="#fff"/></svg>';

Future<void> openRegister(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const RegisterScreen()));

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterState();
}

class _RegisterState extends State<RegisterScreen> {
  final _q = TextEditingController();
  var _on = <String>{};
  final _chosen = <int>{};
  var _picking = false, _busy = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  bool _may(AppState s) {
    if (s.canEditStock) return true;
    webToast(context, 'هذا يحتاج صلاحية تعديل المواد', kind: SheetKind.warning);
    return false;
  }

  Future<bool> _save(AppState s, Json p, Map<String, dynamic> edit) async {
    try {
      await s.saveStock(pid: intOf(p['id']), type: 'form', body: {'edit': edit});
      return true;
    } on Refused catch (e) {
      if (mounted) webToast(context, e.message, kind: SheetKind.warning, ms: 3500);
      return false;
    }
  }

  /// catArchiveOne / catBulkArchive, catBulkUnconfirm: one save an item.
  Future<void> _many(AppState s, List<Json> items, Map<String, dynamic> edit, {required String title, required String text, required String done}) async {
    if (items.isEmpty || _busy || !_may(s)) return;
    if (await webSheet(context, kind: SheetKind.warning, title: title, text: text, confirm: 'نعم', cancel: 'إلغاء') != 'ok' || !mounted) return;
    setState(() => _busy = true);
    var ok = 0;
    for (final p in items) {
      if (!mounted || !await _save(s, p, edit)) break;
      ok++;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _chosen.clear();
    });
    if (ok > 0) webToast(context, ok == items.length ? done : '$done: ${fmtNum(ok)} من ${fmtNum(items.length)}');
  }

  Future<void> _archive(AppState s, List<Json> items, bool on) => _many(
        s,
        items,
        {'arch': on},
        title: on ? (items.length == 1 ? 'أرشفة المادة؟' : 'أرشفة ${fmtNum(items.length)} مادة؟') : (items.length == 1 ? 'استرجاع المادة؟' : 'استرجاع ${fmtNum(items.length)} مادة؟'),
        text: on ? 'تخرج من سجل الأدوية وتُعدّ غير متوفرة، وترجع تلقائياً عند إدخالها في فاتورة وارد جديدة.' : 'ترجع إلى سجل الأدوية بكميتها.',
        done: on ? 'تمت الأرشفة' : 'تم الاسترجاع',
      );

  void _labels(List<Json> items) {
    final out = [
      for (final p in items)
        if (barcodesOf(p).isNotEmpty) LabelItem(name: str(p['name']), code: barcodesOf(p).first, price: num0(p['price']).toDouble())
    ];
    if (out.isEmpty) return webToast(context, 'المواد المحددة بلا باركود', kind: SheetKind.warning);
    openLabels(context, out);
  }

  /// The web's filter list: a box beside each, several at once, applied as they
  /// are tapped; «الكل» takes them all off. It closes on a touch outside.
  Future<void> _filter(List<(String, int)> options, int all) async {
    await dropPanel<void>(context, wanted: (options.length + 1) * 46 + 4, builder: (c) => StatefulBuilder(builder: (c, set) {
          Widget row(String k, String label, int n, bool on, Set<String> Function() next) => InkWell(
                key: Key('rg-f-$k'),
                onTap: () {
                  setState(() {
                    _on = next();
                    _chosen.clear();
                  });
                  set(() {});
                },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 46),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(color: on ? const Color(0xFFFFF7E6) : null, border: const Border(top: BorderSide(color: _line))),
                  child: Row(children: [
                    Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: on ? _tick : Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: on ? _tick : const Color(0xFFCBD5E1), width: 2)),
                      child: on ? const WebIc('lu_check', size: 15, color: Colors.white) : null,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(label, style: css(15, FontWeight.w700, _navy, 22))),
                    Text(fmtNum(n), style: css(13, FontWeight.w800, _muted, 20)),
                  ]),
                ),
              );
          return SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              row('all', 'الكل', all, _on.isEmpty, () => {}),
              for (final (k, n) in options) row(k, registerFilters[k]!, n, _on.contains(k), () => toggleFilter(_on, k)),
            ]),
          );
        }));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final all = s.products.toList()..sort((a, b) => intOf(a['id']).compareTo(intOf(b['id'])));
    final rank = {for (final (i, p) in all.indexed) intOf(p['id']): i + 1};
    final act = [for (final p in all) if (!truthy(p['arch'])) p], archived = [for (final p in all) if (truthy(p['arch'])) p];
    // an empty archive takes its filter with it (renderCatalog)
    if (archived.isEmpty) _on.remove('arch');
    final showArch = _on.contains('arch');
    final pool = showArch ? archived : act;
    final similar = similarNames(pool);
    final setup = s.engine.setupMode;
    // catFToggle's list: only what would show something (or is on)
    final options = [
      for (final k in registerFilters.keys)
        if (!(k == 'nocost' && !s.isOwner) && !((k == 'cnt' || k == 'unc') && !setup))
          (k, k == 'arch' ? archived.length : pool.where((p) => registerMatches(p, k, similar)).length)
    ].where((o) => o.$2 > 0 || _on.contains(o.$1)).toList();
    final query = normSearch(_q.text), tokens = query.split(' ');
    var shown = [
      for (final p in pool)
        if ((query.isEmpty || searchScore(s.indexOf(p), query, tokens) > 0) && _on.where((k) => k != 'arch').every((k) => registerMatches(p, k, similar))) p
    ];
    if (_on.contains('sim')) {
      shown = shown.toList()
        ..sort((a, b) {
          final c = (similar[intOf(a['id'])]?.$1 ?? '').compareTo(similar[intOf(b['id'])]?.$1 ?? '');
          return c != 0 ? c : intOf(a['id']).compareTo(intOf(b['id']));
        });
    }
    final picked = [for (final p in pool) if (_chosen.contains(intOf(p['id']))) p];
    final label = _on.isEmpty ? 'الكل' : registerFilters[_on.first]! + (_on.length > 1 ? ' +${_on.length - 1}' : '');
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        WebPageHeader(title: 'سجل الأدوية', icon: const WebIc('hd_list', size: 20.16, color: wTitle), titleTop: 57.9, actions: headerTools(context), onClose: () => Navigator.pop(context)),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (setup)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(8)),
                child: Text('وضع التأسيس مفعّل: المواد التي لم تُجرد لا تتغير كميتها. يُشغَّل ويُوقف من الموقع.', style: css(12.5, FontWeight.w400, _amber, 19)),
              ),
            TextField(
              key: const Key('rg-q'),
              controller: _q,
              onChanged: (_) => setState(() {}),
              style: css(15, FontWeight.w400, _navy, 22),
              decoration: InputDecoration(isDense: true, filled: true, fillColor: Colors.white, hintText: 'ابحث في السجل...', border: OutlineInputBorder(borderRadius: BorderRadius.circular(10))),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Builder(
                  builder: (f) => InkWell(
                    key: const Key('rg-filter'),
                    onTap: () {
                      dropFrom(f);
                      _filter(options, act.length);
                    },
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: _on.isEmpty ? _line : _navy)),
                      child: Row(children: [
                        Text('تصفية', style: css(14, FontWeight.w800, _navy, 20)),
                        const SizedBox(width: 10),
                        Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13, FontWeight.w400, _muted, 20))),
                        const WebIc('lu_chevron_down', size: 16, color: _muted),
                      ]),
                    ),
                  ),
                ),
              ),
              if (s.canEditStock) ...[
                const SizedBox(width: 8),
                _button('rg-pick', _picking ? 'إنهاء التحديد' : 'تحديد', () => setState(() {
                      _picking = !_picking;
                      _chosen.clear();
                    }), fill: _picking),
              ],
            ]),
            const SizedBox(height: 4),
            Text('${fmtNum(shown.length)} مادة معروضة من ${fmtNum(pool.length)}', style: css(12, FontWeight.w400, _muted, 18)),
            if (_picking) ...[
              const SizedBox(height: 6),
              Row(children: [
                Text('المحدّد: ${fmtNum(picked.length)}', style: css(13.5, FontWeight.w800, _navy, 20)),
                const Spacer(),
                _button('rg-all', 'الكل', () => setState(() => _chosen.addAll([for (final p in shown) intOf(p['id'])]))),
                if (setup) ...[
                  const SizedBox(width: 6),
                  _button('rg-all-cnt', 'المجرودة', () => setState(() => _chosen.addAll([for (final p in shown) if (p['counted'] == true) intOf(p['id'])]))),
                ],
                const SizedBox(width: 6),
                _button('rg-none', 'لا شيء', () => setState(_chosen.clear)),
              ]),
            ],
          ]),
        ),
        Expanded(
          child: ListView.builder(
            key: const Key('register'),
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
            itemCount: shown.length + 1,
            itemBuilder: (context, i) {
              if (i == shown.length) {
                final name = _q.text.trim();
                if (name.isNotEmpty && s.canEditStock) {
                  return _button('rg-add', 'إضافة «$name» كمادة جديدة', () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => NewItemScreen(name: name))), fill: shown.isEmpty);
                }
                return shown.isEmpty ? Padding(padding: const EdgeInsets.all(24), child: Text('لا توجد مواد مطابقة.', textAlign: TextAlign.center, style: css(14, FontWeight.w400, _muted, 22))) : const SizedBox();
              }
              final p = shown[i];
              return _row(s, p, rank[intOf(p['id'])]!, _on.contains('sim') ? similar[intOf(p['id'])]?.$2 : null);
            },
          ),
        ),
        if (_picking)
          Container(
            decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: _line))),
            padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + MediaQuery.paddingOf(context).bottom),
            child: Row(children: [
              if (showArch)
                Expanded(child: _button('rg-restore', 'استرجاع (${fmtNum(picked.length)})', picked.isEmpty || _busy ? null : () => _archive(s, picked, false), fill: true))
              else ...[
                Expanded(child: _button('rg-labels', 'ملصقات', picked.isEmpty ? null : () => _labels(picked), fill: true)),
                const SizedBox(width: 8),
                Expanded(child: _button('rg-arch', 'أرشفة', picked.isEmpty || _busy ? null : () => _archive(s, picked, true), color: _red)),
                if (setup) ...[
                  const SizedBox(width: 8),
                  Expanded(
                      child: _button('rg-unc', 'إلغاء الاعتماد', picked.every((p) => p['counted'] != true) || _busy
                          ? null
                          : () => _many(s, [for (final p in picked) if (p['counted'] == true) p], {'counted': false}, title: 'إلغاء اعتماد الرصيد؟', text: 'ترجع المواد إلى حالة «لم تُجرد» وتبقى كمياتها كما هي.', done: 'أُلغي الاعتماد'))),
                ],
              ],
            ]),
          ),
      ]),
    );
  }

  Widget _row(AppState s, Json p, int n, int? same) {
    final setup = s.engine.setupMode;
    final id = intOf(p['id']), arch = truthy(p['arch']), on = _chosen.contains(id);
    final codes = barcodesOf(p).length, priced = num0(p['price']) > 0;
    final meta = [str(p['brand']), str(p['meta']).replaceAll('|', '·')].where((v) => v.trim().isNotEmpty).join(' · ');
    return Container(
      key: Key('rg-row-$id'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: on ? const Color(0xFFDCE4F2) : Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? _navy : _line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: _picking ? () => setState(() => on ? _chosen.remove(id) : _chosen.add(id)) : (arch ? null : () => openItemForm(context, id)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 34, child: _picking ? Icon(on ? Icons.check_box : Icons.check_box_outline_blank, size: 22, color: _navy) : Text('$n', style: css(12.5, FontWeight.w700, _muted, 20))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(s.forms.dispName(p), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14.5, FontWeight.w800, _navy, 22)),
                if (meta.isNotEmpty) Text(meta, textDirection: TextDirection.ltr, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(11.5, FontWeight.w400, _muted, 18)),
                if (same != null) Text('تشابه: ${fmtNum(same)}', style: css(11.5, FontWeight.w700, _amber, 18)),
                // وضع التأسيس: a tap takes the count as it stands, or takes it back
                if (setup && !arch && !_picking && s.canEditStock)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: _chip('rg-cnt-$id', p['counted'] == true ? 'مجرودة ✓' : 'لم تُجرد', () {
                      final counted = p['counted'] == true;
                      _many(s, [p], {'counted': !counted},
                          title: counted ? 'إلغاء اعتماد الرصيد؟' : 'اعتماد المادة كمجرودة؟',
                          text: counted ? 'تعود المادة إلى حالة «لم تُجرد» وتبقى كميتها كما هي.' : 'تُعدّ المادة مجرودة بكميتها الحالية.',
                          done: counted ? 'أُلغي الاعتماد' : 'اعتُمدت المادة');
                    }, color: p['counted'] == true ? _green : _amber),
                  ),
                if (truthy(p['incomplete'])) Text('ناقصة التفاصيل', style: css(11.5, FontWeight.w700, const Color(0xFF3730A3), 18)),
              ]),
            ),
          ]),
        ),
        if (!_picking) ...[
          const SizedBox(height: 6),
          Row(children: [
            if (arch)
              Expanded(child: _button('rg-back-$id', 'استرجاع', () => _archive(s, [p], false), fill: true))
            else ...[
              Expanded(child: _chip('rg-qty-$id', stockLabel(p), () => openCountDialog(context, p))),
              const SizedBox(width: 6),
              Expanded(child: _chip('rg-price-$id', priced ? '${fmtNum(num0(p['price']))} د.ع' : 'بلا سعر', () => openItemForm(context, id), color: priced ? _green : _red)),
              const SizedBox(width: 6),
              _chip('rg-bc-$id', codes > 0 ? '$codes' : 'ربط', () => countBarcodes(context, s, p), icon: 'lu_scan_barcode', color: codes > 0 ? _navy : _red),
              const SizedBox(width: 6),
              _chip('rg-merge-$id', 'ضم', () {
                if (_may(s)) mergeStart(context, p);
              }, icon: 'lu_arrow_left_right'),
              const SizedBox(width: 6),
              _chip('rg-arch-$id', '', () => _archive(s, [p], true), art: _archiveSvg),
            ],
          ]),
        ],
      ]),
    );
  }
}

Widget _chip(String key, String label, VoidCallback onTap, {String? icon, String? art, Color color = _navy}) => InkWell(
      key: Key(key),
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: _line)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
          if (art != null) SvgPicture.string(art, width: 29, height: 29),
          if (icon != null) WebIc(icon, size: 16, color: color),
          if (icon != null && label.isNotEmpty) const SizedBox(width: 4),
          if (label.isNotEmpty) Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12.5, FontWeight.w700, color, 18))),
        ]),
      ),
    );

Widget _button(String key, String label, VoidCallback? onTap, {bool fill = false, Color color = _navy}) => InkWell(
      key: Key(key),
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Opacity(
        opacity: onTap == null ? .45 : 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: fill ? color : Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: color)),
          child: Text(label, textAlign: TextAlign.center, style: css(13.5, FontWeight.w800, fill ? Colors.white : color, 20)),
        ),
      ),
    );
