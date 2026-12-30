// «السجلات» → «سجل ربط البونص» (blink.js): the imported bonus and the list it
// came with, linked by hand or marked a representative's gift; options in
// lg_opts (blSt, blSup) as the web keeps them.
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/ledger.dart';
import '../../core/ledger_blink.dart';
import '../../core/purchases.dart';
import '../app_state.dart';
import '../list_edits.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/tools.dart' show headerTools;
import 'purchase_log.dart' show dmy;
import 'purchase_month.dart';

const _mute = Color(0xFF5B6B82), _navy = Color(0xFF0F1C38), _line = Color(0xFFCBD5E1), _field = Color(0xFF718096), _slate = Color(0xFF475569), _sub = Color(0xFF5B6578);

class PurchaseBlink extends StatefulWidget {
  const PurchaseBlink({super.key, required this.onBack});
  final VoidCallback onBack;

  @override
  State<PurchaseBlink> createState() => _PurchaseBlinkState();
}

class _PurchaseBlinkState extends State<PurchaseBlink> {
  bool _open = false, _busy = false;
  String _st = 'unlinked', _sup = '';
  final _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future(() async {
      final s = AppScope.read(context);
      Json o = {};
      try {
        o = (jsonDecode(await s.db.getDevice('lg_opts') ?? '{}') as Map).cast<String, dynamic>();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        if (blinkStates.any((t) => t.$1 == o['blSt'])) _st = o['blSt'];
        if (o['blSup'] is String) _sup = o['blSup'];
      });
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  /// lgOptSave: the choice that changed is kept on this phone (not the search).
  void _set(String key, String value, VoidCallback f) {
    setState(f);
    lgOptPut(AppScope.read(context).db, {key: value});
  }

  /// lgOptRestore keeps a supplier only while the list has it.
  String _supIn(PurData d) => _sup.isNotEmpty && supplierNames(d).contains(_sup) ? _sup : '';

  String _summary(PurData d) => [
        blinkStates.firstWhere((t) => t.$1 == _st).$2,
        if (_supIn(d).isNotEmpty) _supIn(d),
        if (_q.text.isNotEmpty) '«${_q.text}»',
      ].join(' • ');

  Widget _filters(PurData d) {
    Widget pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);
    final names = supplierNames(d);
    final cur = _supIn(d);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      pair(
        regField('الحالة', regSelect(blinkStates.firstWhere((t) => t.$1 == _st).$2, key: const Key('bl-st'), onTap: () async {
          final v = await regChoose(context, blinkStates, _st, 'bl-st');
          if (v != null) _set('blSt', v, () => _st = v);
        })),
        regField('المذخر', regSelect(cur.isEmpty ? 'كل المذاخر' : cur, key: const Key('bl-sup'), onTap: () async {
          final v = await regChoose(context, [('', 'كل المذاخر'), for (final n in names) (n, n)], cur, 'bl-sup');
          if (v != null) _set('blSup', v, () => _sup = v);
        })),
      ),
      const SizedBox(height: 8),
      pair(
        regField(
          'بحث',
          SizedBox(
            height: 48,
            child: TextField(
              key: const Key('bl-q'),
              controller: _q,
              style: css(16, FontWeight.w400, _navy, 24),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'اسم المادة',
                hintStyle: css(16, FontWeight.w400, const Color(0xFF757575), 24),
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                filled: true,
                fillColor: Colors.white,
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _field)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        const SizedBox(),
      ),
    ]);
  }

  /// #bl-sum: «سجل ربط البونص», how many are not linked, and of how many.
  Widget _sum(PurData d) {
    final c = blinkCount(d);
    final small = 'بدون ربط من أصل ${fmtNum(c.all)} • المربوط ${fmtNum(c.all - c.unlinked)}';
    return Container(
      key: const Key('bl-sum'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('سجل ربط البونص', style: css(16, FontWeight.w400, Colors.white, 24)),
        const SizedBox(height: 4),
        // the count, then <small> pushed to the end (margin-inline-start: auto):
        // beside it when both fit, else on its own row at the end
        LayoutBuilder(builder: (c0, box) {
          final big = Text(fmtNum(c.unlinked), style: css(22.4, FontWeight.w700, const Color(0xFFF4B73F), 33.6));
          final smallStyle = css(40 / 3, FontWeight.w400, Colors.white.withValues(alpha: .8), 20);
          double w(String text, TextStyle st) {
            final tp = TextPainter(text: TextSpan(text: text, style: st), textDirection: TextDirection.rtl, maxLines: 1)..layout();
            final out = tp.width;
            tp.dispose();
            return out;
          }

          if (w(fmtNum(c.unlinked), css(22.4, FontWeight.w700, Colors.white, 33.6)) + 12 + w(small, smallStyle) <= box.maxWidth) {
            return Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [big, const Spacer(), Text(small, style: smallStyle)]);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            big,
            const SizedBox(height: 4),
            Align(alignment: AlignmentDirectional.centerEnd, child: Text(small, style: smallStyle)),
          ]);
        }),
      ]),
    );
  }

  Widget _tag(String text, {String? icon, Color bg = Colors.transparent, Color ink = const Color(0xFF0F172A), double radius = 10, double height = 22.52, bool ltr = false}) => Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(radius)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[WebIc(icon, size: 14.39, color: ink), const SizedBox(width: 4)],
          Text(text, textDirection: ltr ? TextDirection.ltr : null, style: css(12, FontWeight.w800, ink, 18)),
        ]),
      );

  /// .bill-tb-btn, as wide as Chrome draws its words (Flutter's Arabic runs a
  /// px wider each).
  Widget _button(String label, {required Key key, String? icon, required double width, required VoidCallback onTap}) => Box(
        key: key,
        width: width,
        height: 48,
        radius: 12,
        color: Colors.white,
        border: _line,
        onTap: onTap,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (icon != null) ...[WebIc(icon, size: 16.31, color: _navy), const SizedBox(width: 8.16)],
          Text(label, maxLines: 1, softWrap: false, style: css(13.6, FontWeight.w800, _navy, 20.4)),
        ]),
      );

  /// .bn-card of an imported bonus.
  Widget _card(AppState s, Json e) {
    final id = jsStr(e['id']);
    final sale = puNum(e['sale']), none = !(sale > 0), done = blinkDone(e);
    final sup = str(e['supplier']), date = str(e['date']);
    return Container(
      key: Key('bl-card-$id'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE5EAF2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 22.8,
          child: Row(children: [
            Expanded(
              child: Text(str(e['name']), maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false, textAlign: TextAlign.right, textDirection: TextDirection.ltr, style: css(14.72, FontWeight.w700, _navy, 22.08)),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 64),
              child: Text(none ? '—' : fmtNum(sale), textAlign: TextAlign.left, style: css(15.2, none ? FontWeight.w700 : FontWeight.w800, none ? _mute : _navy, 22.8)),
            ),
          ]),
        ),
        const SizedBox(height: 5),
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          _tag('${fmtNum(e['qty'])} مجاني', icon: 'lu_gift'),
          if (truthy(e['expiry'])) _tag(str(e['expiry']), bg: const Color(0xFFFEF3C7), ink: const Color(0xFF92400E), radius: 999, height: 22, ltr: true),
          if (truthy(e['linkRid']))
            _tag('قائمة ${str(e['linkNo'])}', icon: 'lu_link')
          else if (truthy(e['rep']))
            _tag('هدية مندوب: ${str(e['rep'])}', icon: 'lu_handshake')
          else
            _tag('غير مربوط', bg: const Color(0xFFFFEDD5), ink: const Color(0xFFC2410C), height: 22),
        ]),
        const SizedBox(height: 5),
        Text('${sup.isNotEmpty ? sup : 'بدون مذخر'}${date.isNotEmpty ? ' • استُلم ${dmy(date)}' : ''}', style: css(12, FontWeight.w400, _mute, 18)),
        const SizedBox(height: 9),
        Row(children: [
          _button(done ? 'تغيير الربط' : 'ربط', key: Key('bl-link-$id'), icon: done ? null : 'lu_link', width: done ? 98.39 : 78.63, onTap: () => _link(s, e)),
          if (done) ...[const SizedBox(width: 6), _button('إلغاء الربط', key: Key('bl-unlink-$id'), width: 98.44, onTap: () => _unlink(s, e))],
          const Spacer(),
          // «🗑»: the phone draws the emoji; here its icon
          Box(
            key: Key('bl-del-$id'),
            height: 48,
            radius: 12,
            color: const Color(0xFFFFF5F5),
            border: const Color(0xFFFECACA),
            onTap: () => _delete(s, e),
            padding: const EdgeInsets.symmetric(horizontal: 15),
            label: 'حذف',
            child: const WebIc('lu_trash', size: 16.31, color: Color(0xFFB91C1C)),
          ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data;
    if (d == null) return const SizedBox.shrink();
    final rows = blinkRows(d, st: _st, sup: _supIn(d), q: _q.text);
    return SingleChildScrollView(
      key: const Key('bl-list'),
      padding: EdgeInsets.fromLTRB(10, 14, 10, 63.8 + MediaQuery.paddingOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        regHead('سجل ربط البونص', 'ربط البونص المستلم بقوائمه', widget.onBack),
        const SizedBox(height: 10),
        RegOpts(open: _open, summary: _summary(d), onToggle: () => setState(() => _open = !_open), child: _filters(d)),
        const SizedBox(height: 10),
        _sum(d),
        if (rows.isEmpty)
          Padding(padding: const EdgeInsets.all(30), child: Text('لا توجد سجلات بهذه الحالة.', textAlign: TextAlign.center, style: css(16, FontWeight.w700, _mute, 24)))
        else
          for (final (i, e) in rows.indexed) ...[if (i > 0) const SizedBox(height: 8), _card(s, e)],
        const SizedBox(height: 8),
      ]),
    );
  }

  // ---- the actions; writes through list_edits.dart ----

  Future<void> _run(Future<String?> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    final s = AppScope.read(context);
    final why = await s.busy(f);
    if (!mounted) return;
    setState(() => _busy = false);
    if (why != null) await webAlert(context, why);
  }

  /// blLink: a list (the same supplier first, then the nearest date), or a
  /// representative's gift.
  Future<void> _link(AppState s, Json e) async {
    final d = s.purchases.data;
    if (d == null) return;
    final id = jsStr(e['id']);
    final out = await Navigator.push<Object>(
        context,
        PageRouteBuilder<Object>(
            pageBuilder: (c, _, _) => _LinkPage(e: e, cands: blinkCands(d, e), reps: blinkReps(d), actions: headerTools(c))));
    if (out == null || !mounted) return;
    final upd = s.ledgerNow;
    if (out is String) return _run(() => s.ledgerChange([ledgerPath(id)], planBlinkRep(id, out, upd)));
    if (out is Json) return _run(() => s.ledgerChange([ledgerPath(id)], planBlinkList(id, out, upd)));
  }

  /// blUnlink.
  Future<void> _unlink(AppState s, Json e) async {
    final ok = await webSheet(context, kind: SheetKind.danger, title: 'إلغاء ربط هذا البونص؟', text: str(e['name']), confirm: 'إلغاء الربط', cancel: 'رجوع');
    if (ok != 'ok' || !mounted) return;
    final id = jsStr(e['id']);
    await _run(() => s.ledgerChange([ledgerPath(id)], planBlinkUnlink(id, s.ledgerNow)));
  }

  /// blDel.
  Future<void> _delete(AppState s, Json e) async {
    final ok = await webSheet(context, kind: SheetKind.danger, title: 'حذف هذا البونص؟', text: str(e['name']), confirm: 'حذف', cancel: 'إلغاء');
    if (ok != 'ok' || !mounted) return;
    final id = jsStr(e['id']);
    await _run(() => s.ledgerChange([ledgerPath(id)], planBlinkDelete(id, upd: s.ledgerNow, by: s.actorEmail)));
  }
}

/// The «ربط البونص» page: a list ([Json]) or a representative ([String]) back.
class _LinkPage extends StatefulWidget {
  const _LinkPage({required this.e, required this.cands, required this.reps, required this.actions});
  final Json e;
  final List<({Json r, bool same})> cands;
  final List<String> reps;
  final List<Widget> actions;

  @override
  State<_LinkPage> createState() => _LinkPageState();
}

class _LinkPageState extends State<_LinkPage> {
  int _mode = 1;
  String? _pick, _why;
  final _find = TextEditingController();
  late final _rep = TextEditingController(text: str(widget.e['rep']));
  final _repFocus = FocusNode();

  @override
  void dispose() {
    _find.dispose();
    _rep.dispose();
    _repFocus.dispose();
    super.dispose();
  }

  InputDecoration _deco(String? hint) => InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: css(16, FontWeight.w400, const Color(0xFF757575), 24),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        filled: true,
        fillColor: Colors.white,
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
      );

  void _ok() {
    if (_mode == 2) {
      final v = _rep.text.trim();
      if (v.isEmpty) return setState(() => _why = 'اكتب اسم المندوب');
      Navigator.pop(context, v);
      return;
    }
    final c = widget.cands.where((x) => jsStr(x.r['id']) == _pick).firstOrNull;
    if (c == null) return setState(() => _why = 'اختر قائمة');
    Navigator.pop(context, c.r);
  }

  /// #blM1 / #blM2: the chosen one gold; the content centred, and as wide as
  /// it is (past the button's edges when it does not fit, as on the web).
  Widget _mode1(int m, String icon, String label) {
    final on = _mode == m;
    return Expanded(
      child: Box(
        key: Key('bl-m$m'),
        height: 48,
        radius: 12,
        color: on ? const Color(0xFFF9A825) : Colors.white,
        border: on ? const Color(0xFFF9A825) : _line,
        onTap: () => setState(() => _mode = m),
        padding: const EdgeInsets.symmetric(horizontal: 15),
        child: OverflowBox(
          maxWidth: double.infinity,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            WebIc(icon, size: 16.31, color: _navy),
            const SizedBox(width: 7),
            Text(label, maxLines: 1, softWrap: false, style: css(13.6, FontWeight.w800, _navy, 20.4)),
          ]),
        ),
      ),
    );
  }

  Widget _radio(bool on) => Container(
        width: 13,
        height: 13,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, border: Border.all(color: on ? const Color(0xFF0075FF) : const Color(0xFF767676), width: on ? 4 : 1)),
      );

  Widget _row(({Json r, bool same}) x) {
    final id = jsStr(x.r['id']);
    return GestureDetector(
      key: Key('bl-opt-$id'),
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _pick = id),
      child: Container(
        padding: const EdgeInsets.fromLTRB(4, 7, 4, 7),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFE5EAF2)))),
        child: Row(children: [
          _radio(_pick == id),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                height: 22.69,
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: str(x.r['no']), style: const TextStyle(fontWeight: FontWeight.w900)),
                    TextSpan(text: ' • ${str(x.r['supplier'])}'),
                    if (x.same) ...[const TextSpan(text: ' '), const WidgetSpan(alignment: PlaceholderAlignment.middle, child: WebIc('lu_check', size: 15.36, color: _slate))],
                  ]),
                  maxLines: 1,
                  style: css(12.8, FontWeight.w800, _slate, 22.69),
                ),
              ),
              Text('${dmy(x.r['date'])} • ${fmtNum(puTotalOf(x.r))} د.ع', style: css(12.48, FontWeight.w600, const Color(0xFF64748B), 21.22)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _repField() => RawAutocomplete<String>(
        textEditingController: _rep,
        focusNode: _repFocus,
        optionsBuilder: (v) {
          final q = v.text.trim().toLowerCase();
          return widget.reps.where((n) => n.toLowerCase().contains(q) && n.toLowerCase() != q).take(8);
        },
        fieldViewBuilder: (c, controller, focus, submit) => SizedBox(
          height: 46,
          child: TextField(key: const Key('bl-rep'), controller: controller, focusNode: focus, style: css(16, FontWeight.w400, _navy, 24), decoration: _deco(null)),
        ),
        optionsViewBuilder: (c, select, options) => Align(
          alignment: AlignmentDirectional.topStart,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(12),
            color: Colors.white,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220, maxWidth: 300),
              child: ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
                for (final o in options) InkWell(onTap: () => select(o), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: Text(o, style: css(15, FontWeight.w400, _navy)))),
              ]),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final q = _find.text.trim().toLowerCase();
    final shown = [for (final x in widget.cands) if ('${str(x.r['supplier'])} ${str(x.r['no'])}'.toLowerCase().contains(q)) x];
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, Key key) =>
        Expanded(child: Box(key: key, height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: 'ربط البونص', titleTop: 57.5, actions: widget.actions, onClose: () => Navigator.pop(context)),
        if (_why != null)
          Container(
            key: const Key('bl-why'),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            height: 44,
            color: const Color(0xFFF0F0F0),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const SizedBox(width: 10),
              Container(width: 24, height: 24, decoration: const BoxDecoration(color: Color(0xFFF27474), shape: BoxShape.circle), child: Center(child: Text('!', style: css(16, FontWeight.w700, Colors.white, 20)))),
              const SizedBox(width: 10),
              Text(_why!, style: css(16, FontWeight.w300, const Color(0xFF666666), 24)),
            ]),
          ),
        Expanded(
          child: SingleChildScrollView(
            key: const Key('bl-body'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: str(e['name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: ' — ${fmtNum(e['qty'])} مجاني${truthy(e['supplier']) ? ' • ${str(e['supplier'])}' : ''}'),
                ]),
                style: css(13.6, FontWeight.w400, _sub, 23.78),
              ),
              const SizedBox(height: 8),
              Row(children: [_mode1(1, 'lu_link', 'بقائمة وارد'), const SizedBox(width: 6), _mode1(2, 'lu_handshake', 'هدية مندوب (بدون فاتورة)')]),
              const SizedBox(height: 8),
              if (_mode == 1) ...[
                SizedBox(
                  height: 46,
                  child: TextField(key: const Key('bl-find'), controller: _find, style: css(16, FontWeight.w400, _navy, 24), decoration: _deco('ابحث برقم القائمة أو المذخر...'), onChanged: (_) => setState(() {})),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .42),
                  child: SingleChildScrollView(key: const Key('bl-opts'), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final x in shown) _row(x)])),
                ),
              ] else ...[
                SizedBox(height: 23.39, child: Text('اسم المندوب', style: css(12.8, FontWeight.w800, _slate, 21))),
                const SizedBox(height: 4),
                _repField(),
              ],
            ]),
          ),
        ),
        Container(
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
          padding: EdgeInsets.fromLTRB(14, 11, 14, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            action('حفظ', wPop, Colors.white, _ok, const Key('bl-save')),
            const SizedBox(width: 8),
            action('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context), const Key('bl-cancel')),
          ]),
        ),
      ]),
    );
  }
}
