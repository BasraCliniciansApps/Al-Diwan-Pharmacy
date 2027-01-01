// «سجل الطلبيات» of the incoming «السجلات» tab: a copy of the web's
// #puPane-month (ledger.js puInitMonth, renderPuMonth, lgRenderCloseBar,
// lgToggleClose, lgToggleStmt; ledger5.js lgSeqMove; ledger4.js lgOptWrap).
import '../web/drop_list.dart';
import 'purchase_hub.dart' show hubRegisters;
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/ledger.dart';
import '../../core/print/reports.dart';
import '../../core/print/words.dart';
import '../../core/purchases.dart';
import '../../data/local_db.dart';
import '../app_state.dart';
import '../list_edits.dart';
import '../print/receipt.dart' show logoAsset;
import '../selling.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../web/table.dart';
import 'print.dart' show reportFor;
import 'purchase_log.dart' show dmy;

const _mute = Color(0xFF5B6B82), _navy = Color(0xFF0F1C38), _field = Color(0xFF718096), _ink = Color(0xFF111111);

const _ords = [('manual', 'ترتيبي اليدوي (الحالي)'), ('date', 'حسب التاريخ'), ('seq', 'حسب تسلسل سجل الوارد')];

/// The pharmacy's letterhead of a register (lgLetterhead).
class RegLetterhead extends StatelessWidget {
  const RegLetterhead({super.key, required this.title, required this.sub});
  final String title, sub;

  @override
  Widget build(BuildContext context) {
    final meta = AppScope.of(context).invMeta;
    final line = css(12.48, FontWeight.w400, const Color(0xFF475569), 18.72);
    final lines = [
      if (meta.addr.isNotEmpty) Text(meta.addr, style: line),
      // <bdi dir="ltr">: the number keeps its order
      if (meta.phone.isNotEmpty) Row(children: [Text('هاتف:', style: line), const SizedBox(width: 3), Text(meta.phone, textDirection: TextDirection.ltr, style: line)]),
    ];
    return Container(
      padding: const EdgeInsets.only(bottom: 12),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _navy, width: 3, style: BorderStyle.solid))),
      foregroundDecoration: const _DoubleLine(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.asset(logoAsset, width: 64, height: 64, fit: BoxFit.cover)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('صيدلية الديوان', style: cssRuqaa(22.4, _navy, 26.88)),
              ...lines,
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Container(
            key: const Key('reg-title'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(border: Border.all(color: _navy, width: 2), borderRadius: BorderRadius.circular(8)),
            child: Text(title, style: css(20, FontWeight.w900, _navy, 30)),
          ),
          const SizedBox(width: 10),
          Flexible(child: Padding(padding: const EdgeInsets.only(top: 4), child: Text(sub, textAlign: TextAlign.center, style: css(14.72, FontWeight.w900, _navy, 22.08)))),
        ]),
      ]),
    );
  }
}

/// `border-bottom: 3px double`: two lines of 1 px with 1 px between.
class _DoubleLine extends Decoration {
  const _DoubleLine();
  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _DoublePainter();
}

class _DoublePainter extends BoxPainter {
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration cfg) {
    final s = cfg.size!;
    final p = Paint()..color = Colors.white;
    canvas.drawRect(Rect.fromLTWH(offset.dx, offset.dy + s.height - 2, s.width, 1), p);
  }
}

/// The sheet's total and the amount in words (bill-bottom, bill-words).
Widget regGrand(String label, double net) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 12),
      // .bill-totals: min(100%, 330px), at the start
      Align(alignment: AlignmentDirectional.centerStart, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 330), child: Container(
        key: const Key('reg-grand'),
        decoration: BoxDecoration(color: _navy, border: Border.all(color: _navy), borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(children: [
          Expanded(child: Text(label, style: css(16.8, FontWeight.w900, Colors.white, 25.2))),
          const SizedBox(width: 10),
          Text('${fmtNum(net)} د.ع', style: css(16.8, FontWeight.w900, Colors.white, 25.2)),
        ]),
      ))),
      if (net > 0) ...[
        const SizedBox(height: 10),
        Text('المبلغ كتابةً: ${numberToArabicWords(net)} دينار عراقي فقط لا غير', key: const Key('reg-words'), style: css(13.6, FontWeight.w700, const Color(0xFF334155), 20.4)),
      ],
    ]);

/// A th of the register tables.
WCell regTh(String t, {Widget? child, double childWidth = 0, double fixed = 0}) =>
    WCell(t, weight: FontWeight.w700, color: Colors.white, bg: _navy, line: _navy, nowrap: true, child: child, childWidth: childWidth, extra: child == null ? 0 : .5, fixed: fixed);

/// The «الخيارات والتصفية» box of a register (lgOptWrap): folded, with what is chosen.
class RegOpts extends StatelessWidget {
  const RegOpts({super.key, required this.open, required this.summary, required this.onToggle, required this.child});
  final bool open;
  final String summary;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('reg-opts'),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _field)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Box(
            key: const Key('reg-opts-head'),
            height: 48,
            onTap: onToggle,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              Text('الخيارات والتصفية', style: css(14, FontWeight.w800, _navy, 21)),
              const SizedBox(width: 10),
              Expanded(child: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w400, _mute, 18))),
              const SizedBox(width: 10),
              Text(open ? '▴' : '▾', style: css(16, FontWeight.w400, _mute, 24)),
            ]),
          ),
          if (open) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: child),
        ]),
      );
}

/// A label over a control (.pu-mfield).
Widget regField(String label, Widget control) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(height: 18, child: Text(label, style: css(12, FontWeight.w800, _mute, 18))),
      const SizedBox(height: 4),
      control,
    ]);

/// A select or a picker's box: the value at the start, the arrow at the end.
Widget regSelect(String value, {Key? key, VoidCallback? onTap, String icon = 'lu_chevron_down'}) => Box(
      key: key,
      height: 48,
      radius: 12,
      color: Colors.white,
      border: _field,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(children: [
        Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: css(16, FontWeight.w400, _navy, 24))),
        WebIc(icon, size: 16, color: Colors.black),
      ]),
    );

/// A switch row (.pu-chk).
Widget regCheck(String label, bool on, VoidCallback onTap, {Key? key}) => Box(
      key: key,
      height: 34,
      radius: 10,
      color: Colors.white,
      border: const Color(0xFFE2E8F0),
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(children: [
        WebSwitch(on: on, onTap: onTap),
        const SizedBox(width: 8),
        Expanded(child: Text(label, style: css(13.12, FontWeight.w700, const Color(0xFF334155), 19.7))),
      ]),
    );

/// The header of a register, the app's own for a phone (Saad, 31/12): its icon
/// and its name large at the right. The way back is the «السجلات» tab.
Widget regHead(String title, String sub) => SizedBox(
      height: 44,
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(12), border: const Border.fromBorderSide(BorderSide(color: Color(0xFFD4A93C), width: 1.5))),
          child: WebIc(hubRegisters.firstWhere((r) => r.$3 == title).$2, size: 23, color: const Color(0xFFF4B73F)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(title, maxLines: 1, style: css(19.2, FontWeight.w900, _navy, 25))),
            const SizedBox(height: 1),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w600, _mute, 17)),
          ]),
        ),
      ]),
    );

/// «⬇️ Excel» and «🖨️ طباعة» (bill-actions).
Widget regActions(BuildContext context, {Widget? lead, List<Widget> row = const [], VoidCallback? onPrint}) {
  Widget b(String label, String icon, Key key, [VoidCallback? onTap]) => Expanded(
        child: Box(
          key: key,
          height: 44,
          radius: 12,
          color: Colors.white,
          border: const Color(0xFFCBD5E1),
          onTap: onTap ?? () => webAlert(context, '${label == 'Excel' ? 'ملف Excel لم يُبنَ' : 'الطباعة لم تُبنَ'} بعد في التطبيق الجديد', info: true),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            WebIc(icon, size: 15, color: _navy),
            const SizedBox(width: 7),
            Text(label, style: css(12.48, FontWeight.w800, _navy, 18.7)),
          ]),
        ),
      );
  return Container(
    color: const Color(0xFFE8ECF3),
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (lead != null) ...[lead, const SizedBox(height: 8)],
      if (row.isNotEmpty) ...[
        Row(children: [for (final (i, w) in row.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: w)]]),
        const SizedBox(height: 8),
      ],
      Row(children: [b('Excel', 'lu_download', const Key('reg-csv')), const SizedBox(width: 8), b('طباعة', 'lu_printer', const Key('reg-print'), onPrint)]),
    ]),
  );
}

/// The white sheet of a register (bill-sheet).
Widget regSheet(List<Widget> children, {Key? key}) => Container(
      key: key,
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), boxShadow: [cssShadow(const Color(0x2E0F1C38), 0, 6, 26)]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );

/// A select's list, from the bottom.
Future<T?> regChoose<T>(BuildContext context, List<(T, String)> options, T now, String keyPrefix) async => (await dropList(context, options, now, keyPrefix))?.$1;

/// An input type=month: twelve months under the year.
/// [clear]: a «مسح» under the months, as Chrome's month box has; it gives ''.
/// [noDate]: «بدون تاريخ» there instead, for an expiry; it gives '' too.
Future<String?> regPickMonth(BuildContext context, String now, {bool clear = false, bool noDate = false}) async {
    var y = int.tryParse(now.substring(0, 4)) ?? DateTime.now().year;
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          contentPadding: const EdgeInsets.all(12),
          content: SizedBox(
            width: 300,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                IconButton(key: const Key('mp-next'), onPressed: () => set(() => y++), icon: const Icon(Icons.chevron_left)),
                Expanded(child: Text('$y', textAlign: TextAlign.center, style: css(18, FontWeight.w800, _navy, 26))),
                IconButton(key: const Key('mp-prev'), onPressed: () => set(() => y--), icon: const Icon(Icons.chevron_right)),
              ]),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                childAspectRatio: 1.6,
                children: [
                  for (var k = 1; k <= 12; k++)
                    InkWell(
                      key: Key('mp-$k'),
                      onTap: () => Navigator.pop(c, '$y-${lgPad(k)}'),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: now == '$y-${lgPad(k)}' ? const Color(0xFFEEF2F8) : null, borderRadius: BorderRadius.circular(8)),
                        child: Text(lgPad(k), style: css(16, FontWeight.w700, _navy, 24)),
                      ),
                    ),
                ],
              ),
              if (clear || noDate)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Box(
                    key: const Key('mp-clear'),
                    width: double.infinity,
                    height: 44,
                    radius: 12,
                    color: Colors.white,
                    border: _navy,
                    onTap: () => Navigator.pop(c, ''),
                    child: Text(noDate ? 'بدون تاريخ' : 'مسح', style: css(15, FontWeight.w800, _navy, 22)),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
    return picked;
  }


class PurchaseMonth extends StatefulWidget {
  const PurchaseMonth({super.key});

  @override
  State<PurchaseMonth> createState() => _PurchaseMonthState();
}

class _PurchaseMonthState extends State<PurchaseMonth> {
  bool _open = false, _year = false, _detail = true, _group = false;
  String? _month;
  String _yearText = '', _sup = '', _ord = 'manual';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future(() async {
      final db = AppScope.read(context).db;
      final ord = await db.getDevice('pu_ord');
      Json o = {};
      try {
        o = (jsonDecode(await db.getDevice('lg_opts') ?? '{}') as Map).cast<String, dynamic>();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        if (const ['manual', 'date', 'seq'].contains(ord)) _ord = ord!;
        if (o['puPType'] is String) _year = o['puPType'] == 'year';
        if (o['puMonth'] is String && RegExp(r'^\d{4}-\d{2}$').hasMatch(o['puMonth'])) _month = o['puMonth'];
        if (o['puYear'] is String) _yearText = o['puYear'];
        if (o['puMonthSup'] is String) _sup = o['puMonthSup'];
        if (o['puOrd'] is String && const ['manual', 'date', 'seq'].contains(o['puOrd'])) _ord = o['puOrd'];
        if (o['puDetail'] is bool) _detail = o['puDetail'];
        if (o['puGroup'] is bool) _group = o['puGroup'];
      });
    });
  }

  Json _opts() => {'puPType': _year ? 'year' : 'month', 'puMonth': _month ?? '', 'puYear': _yearText, 'puMonthSup': _sup, 'puOrd': _ord, 'puDetail': _detail, 'puGroup': _group};

  /// lgOptSave: the choice that changed kept on this phone, with the other registers' choices.
  void _set(VoidCallback f) {
    final was = _opts();
    setState(f);
    final now = _opts();
    final db = AppScope.read(context).db;
    lgOptPut(db, {for (final e in now.entries) if (was[e.key] != e.value) e.key: e.value});
    db.setDevice('pu_ord', _ord);
  }

  String _nowMonth(AppState s) => '${s.today.year}-${lgPad(s.today.month)}';

  ({bool year, String from, String to, String label, String? month}) _range(AppState s) {
    if (_year) {
      final y = _yearText.isEmpty ? '${s.today.year}' : _yearText;
      return (year: true, from: '$y-01', to: '$y-12', label: y, month: null);
    }
    final m = (_month ?? '').isEmpty ? _nowMonth(s) : _month!;
    return (year: false, from: m, to: m, label: lgMonthLabel(m), month: m);
  }

  Future<T?> _choose<T>(List<(T, String)> options, T now, String keyPrefix) => regChoose(context, options, now, keyPrefix);

  Future<void> _pickMonth(String now) async {
    final picked = await regPickMonth(context, now);
    if (picked != null && mounted) _set(() => _month = picked);
  }

  static const _monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  /// lgOptSummary: what the folded box says it holds.
  String _summary(AppState s) {
    final r = _range(s);
    return [
      _year ? 'سنة كاملة' : 'شهر',
      if (!_year) r.month!,
      if (_year) r.label,
      if (_sup.isNotEmpty) _sup,
      _ords.firstWhere((o) => o.$1 == _ord).$2,
      if (!_detail) 'تفصيل القوائم (متوقف)',
      if (_group) 'تجميع حسب المذخر',
    ].join(' • ');
  }

  Widget _filters(AppState s, PurData d) {
    final r = _range(s);
    final names = supplierNames(d);
    final m = r.month ?? _nowMonth(s);
    final monthText = '${_monthNames[(int.tryParse(m.substring(5)) ?? 1) - 1]} ${m.substring(0, 4)}';
    Widget pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      pair(
        regField('الفترة', regSelect(_year ? 'سنة كاملة' : 'شهر', key: const Key('pm-type'), onTap: () async {
          final v = await _choose([('month', 'شهر'), ('year', 'سنة كاملة')], _year ? 'year' : 'month', 'pm-type');
          // puInitMonth(true): the year opens without the lists, the month with them
          if (v != null) _set(() {
            _year = v == 'year';
            _detail = !_year;
          });
        })),
        _year
            ? regField(
                'السنة',
                SizedBox(
                  height: 48,
                  child: TextField(
                    key: const Key('pm-year'),
                    controller: TextEditingController(text: r.label),
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.start,
                    style: css(16, FontWeight.w400, _navy, 24),
                    onSubmitted: (v) => _set(() => _yearText = v.trim()),
                    onChanged: (v) {
                      final y = int.tryParse(v.trim());
                      if (y != null && y >= 2000 && y <= 2100) _set(() => _yearText = '$y');
                    },
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      filled: true,
                      fillColor: Colors.white,
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _field)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
                    ),
                  ),
                ))
            : regField('الشهر', regSelect(monthText, key: const Key('pm-month'), icon: 'lu_calendar_days', onTap: () => _pickMonth(m))),
      ),
      const SizedBox(height: 8),
      pair(
        regField('المذخر', regSelect(_sup.isEmpty ? 'كل المذاخر' : _sup, key: const Key('pm-sup'), onTap: () async {
          final v = await _choose([('', 'كل المذاخر'), for (final n in names) (n, n)], _sup, 'pm-sup');
          if (v != null) _set(() => _sup = v);
        })),
        regField('ترتيب القوائم', regSelect(_ords.firstWhere((o) => o.$1 == _ord).$2, key: const Key('pm-ord'), onTap: () async {
          final v = await _choose(_ords, _ord, 'pm-ord');
          if (v != null) _set(() => _ord = v);
        })),
      ),
      const SizedBox(height: 8),
      regCheck('تفصيل القوائم', _detail, () => _set(() => _detail = !_detail), key: const Key('pm-detail')),
      const SizedBox(height: 8),
      regCheck('تجميع حسب المذخر', _group, () => _set(() => _group = !_group), key: const Key('pm-group')),
    ]);
  }

  Future<void> _run(Future<String?> Function() f, {String? ok}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final s = AppScope.read(context);
    final why = await s.busy(f);
    if (!mounted) return;
    setState(() => _busy = false);
    if (why != null) {
      await webAlert(context, why);
    } else if (ok != null) {
      webToast(context, ok, kind: SheetKind.info, ms: 1600);
    }
  }

  /// lgToggleStmt.
  Future<void> _stmt(AppState s, StmtRow x) async {
    if (x.t == 'inv') return _run(() => s.listEdit(jsStr(x.r!['id']), {'stmt': !truthy(x.r!['stmt'])}));
    final id = jsStr(x.ev!['id']);
    return _run(() => s.ledgerChange([ledgerPath(id)], planEventStmt(id, !truthy(x.ev!['stmt']), s.ledgerNow)));
  }

  /// lgSeqMove('stmt', from).
  Future<void> _seq(AppState s, List<StmtRow> rows, int from) async {
    final v = await webInput(context,
        title: 'تغيير تسلسل السطر',
        text: TextSpan(text: 'الرقم الحالي $from من ${rows.length}'),
        value: '$from',
        confirm: 'انقل',
        keyPrefix: 'pm-seq');
    if (v == null || !mounted) return;
    final n = double.tryParse(v.trim());
    if (n == null || n.isNaN) return;
    var to = jsRound(n);
    if (to < 1) return;
    if (to > rows.length) to = rows.length;
    if (to == from) return;
    final items = [for (final x in rows) (x.t == 'inv' ? 'pu' : 'lg', jsStr(x.rec['id']))];
    final now = s.ledgerNow;
    await _run(() async {
      final why = await s.ledgerChange([for (final (k, id) in items) recPath(k, id)], planSeqMove('stmt', items, from, to, at: now, upd: now));
      // moving by hand means the hand-made order
      if (why == null && _ord != 'manual' && mounted) _set(() => _ord = 'manual');
      return why;
    }, ok: 'تم تغيير التسلسل');
  }

  /// lgToggleClose.
  Future<void> _close(AppState s, String m, bool closed) async {
    final ok = await webSheet(context,
        kind: SheetKind.question,
        title: closed ? 'إعادة فتح شهر ${lgMonthLabel(m)}؟' : 'إغلاق شهر ${lgMonthLabel(m)}؟',
        text: closed ? 'سيعود الشهر قابلاً للتعديل دون تنبيه.' : 'بعد الإغلاق، أي مردود جديد على قوائم هذا الشهر يذهب تلقائياً إلى «غير المقطوع» ولا يغيّر الكشف المُرسل.',
        confirm: closed ? 'إعادة فتح' : 'إغلاق',
        cancel: 'إلغاء');
    if (ok != 'ok' || !mounted) return;
    final now = s.ledgerNow;
    final today = '${s.today.year}-${lgPad(s.today.month)}-${lgPad(s.today.day)}';
    await _run(() => s.ledgerChange([ledgerPath('close-$m')], planMonthClose(m, today: today, now: now, by: s.actor().email.isEmpty ? 'غير معروف' : s.actor().email)));
  }

  Widget _closeBar(AppState s, PurData d, String m) {
    final closed = d.closed.contains(m);
    final unrec = monthUnrec(d, m, now: s.today);
    return Container(
      key: const Key('pm-closebar'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(color: closed ? const Color(0xFFFEF3C7) : const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12)),
      child: SizedBox(width: double.infinity, child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          WebIc(closed ? 'lu_lock' : 'lu_lock_open', size: 16.3, color: const Color(0xFF0F172A)),
          const SizedBox(width: 5.4),
          Text(closed ? 'هذا الشهر مُغلق (أُرسل للحسابات)' : 'هذا الشهر مفتوح', style: css(13.6, FontWeight.w700, const Color(0xFF0F172A), 21.4)),
        ]),
        IntrinsicWidth(child: Box(
          key: const Key('pm-close'),
          height: 48,
          radius: 12,
          color: Colors.white,
          border: const Color(0xFFCBD5E1),
          onTap: () => _close(s, m, closed),
          // 15 with the border
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (!closed) ...[const WebIc('lu_lock', size: 16.3, color: _navy), const SizedBox(width: 8.2)],
            Text(closed ? 'إعادة فتح الشهر' : 'إغلاق الشهر بعد الإرسال', style: css(13.6, FontWeight.w800, _navy, 20.4)),
          ]),
        )),
        if (unrec > 0)
          SizedBox(
            width: double.infinity,
            child: Text.rich(TextSpan(children: [const TextSpan(text: 'مردود غير مقطوع يخص هذا الشهر: '), TextSpan(text: fmtNum(unrec), style: const TextStyle(fontWeight: FontWeight.w800)), const TextSpan(text: ' (لا يدخل في الكشف)')]),
                // <small>: a size smaller than the bar's
                style: css(11.33, FontWeight.w600, const Color(0xFF92400E), 17)),
          ),
      ])),
    );
  }

  /// One td of the statement's tables: nowrap from the 4th, at least 64 px the 3rd.
  WCell _td(String t, int nth, {Color? bg, FontWeight w = FontWeight.w400, Color fg = _ink, int span = 1, bool foot = false, double size = 12}) => WCell(t,
      span: span,
      bg: bg,
      weight: foot ? FontWeight.w900 : w,
      color: fg,
      size: size,
      nowrap: nth >= 4,
      minWidth: nth == 3 ? 64 : 0,
      pad: foot ? const EdgeInsets.all(6) : const EdgeInsets.symmetric(horizontal: 3, vertical: 5));

  List<WRow> _detailRows(AppState s, List<StmtRow> rows, bool detail) {
    const adj = Color(0xFFFFF7ED), grp = Color(0xFFEEF2F8), sub = Color(0xFFFAFBFD), seq = Color(0xFFF9A825);
    final out = <WRow>[
      WRow([
        // .pu-n 18 px, .pu-ckh 30 px (phones)
        regTh('#', fixed: 18),
        regTh('✓', child: const WebIc('lu_check', size: 14.4, color: Colors.white), childWidth: 16.8, fixed: 30),
        regTh('المذخر'),
        regTh('القائمة'),
        regTh('التاريخ'),
        regTh('المبلغ'),
        regTh('المردود'),
        regTh('الصافي'),
      ]),
    ];
    String? last;
    for (final (i, x) in rows.indexed) {
      if (_group && last != puKey(x.sup)) {
        last = puKey(x.sup);
        final t = stmtSum(rows.where((y) => puKey(y.sup) == last));
        out.add(WRow([_td(x.sup, 1, span: 5, bg: grp, w: FontWeight.w800), _td(fmtNum(t.total), 2, bg: grp, w: FontWeight.w800), _td(t.ret != 0 ? fmtNum(t.ret) : '', 3, bg: grp, w: FontWeight.w800), _td(fmtNum(t.net), 4, bg: grp, w: FontWeight.w800)]));
      }
      final bg = x.t == 'inv' ? null : adj;
      final on = truthy(x.rec['stmt']);
      final n = i + 1;
      final head = [
        WCell('$n', key: Key('pm-seq-$n'), bg: bg, weight: FontWeight.w800, color: seq, onTap: () => _seq(s, rows, n)),
        WCell('', key: Key('pm-ck-$n'), bg: bg, minWidth: 23.3, child: on ? const WebIc('lu_check', size: 14.4, color: Color(0xFF047857)) : const SizedBox(), childWidth: 14.4, onTap: () => _stmt(s, x)),
        _td(x.sup, 3, bg: bg),
      ];
      if (x.t == 'inv') {
        final r = x.r!;
        out.add(WRow([
          ...head,
          _td(x.no, 4),
          _td('${dmy(x.date)}${truthy(r['useEntry']) ? ' *' : ''}', 5),
          _td(fmtNum(x.total), 6),
          _td(x.ret != 0 ? fmtNum(x.ret) : '', 7),
          _td(fmtNum(x.net), 8),
        ], key: Key('pm-row-${jsStr(r['id'])}')));
        if (detail) {
          for (final e in x.subs) {
            final t = '↩️ مردود: ${str(e['reason'])}${truthy(e['cnNo']) ? ' — فاتورة مردود ${jsStr(e['cnNo'])}' : ''}';
            out.add(WRow([_td('', 1, bg: sub), _td('', 2, bg: sub), _td(t, 3, span: 3, bg: sub, fg: _mute), _td('', 4, bg: sub), _td(fmtNum(e['amount']), 5, bg: sub, fg: _mute), _td('', 6, bg: sub)]));
          }
        }
      } else {
        final label = '${stmtRowLabel(x)}${x.no.isNotEmpty ? ' — ${x.no}' : ''}';
        out.add(WRow([...head, _td(label, 4, span: 2, bg: bg), _td('', 5, bg: bg), _td(fmtNum(x.ret), 6, bg: bg), _td(fmtNum(x.net), 7, bg: bg)], key: Key('pm-row-${jsStr(x.ev!['id'])}')));
      }
    }
    if (rows.isEmpty) {
      out.add(WRow([_td('لا توجد قوائم في هذه الفترة.', 1, span: 8)]));
    } else {
      final t = stmtSum(rows);
      out.add(WRow([_td('المجموع', 1, span: 5, foot: true, bg: grp), _td(fmtNum(t.total), 2, foot: true, bg: grp), _td(fmtNum(t.ret), 3, foot: true, bg: grp), _td(fmtNum(t.net), 4, foot: true, bg: grp)]));
    }
    return out;
  }

  Widget _repH(String t) => Padding(padding: const EdgeInsets.fromLTRB(2, 8, 2, 0), child: Text(t, style: css(14.4, FontWeight.w700, _navy, 21.6)));

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data!;
    final r = _range(s);
    final rows = stmtRows(d, from: r.from, to: r.to, sup: _sup, group: _group, ord: _ord, now: s.today);
    final sum = stmtSum(rows);
    const grp = Color(0xFFEEF2F8);
    final sheet = <Widget>[
      RegLetterhead(title: r.year ? 'سجل الطلبيات السنوي' : 'سجل الطلبيات الشهري', sub: '${r.label}${_sup.isNotEmpty ? ' — $_sup' : ''}'),
    ];
    if (r.year) {
      final months = [for (var k = 1; k <= 12; k++) '${r.label}-${lgPad(k)}'];
      sheet.add(WebTable(key: const Key('pm-year-table'), [
        WRow([regTh('الشهر'), regTh('عدد القوائم'), regTh('المبلغ'), regTh('المردود'), regTh('الصافي'), regTh('الحالة')]),
        for (final m in months)
          () {
            final t = stmtSum(rows.where((x) => x.m == m));
            final closed = d.closed.contains(m);
            return WRow([
              _td(lgMonthLabel(m), 1),
              _td('${t.n}', 2),
              _td(fmtNum(t.total), 3),
              _td(t.ret != 0 ? fmtNum(t.ret) : '', 4),
              _td(fmtNum(t.net), 5),
              closed
                  ? WCell('مُغلق', nowrap: true, child: Row(mainAxisSize: MainAxisSize.min, children: [const WebIc('lu_lock', size: 14.4, color: _ink), const SizedBox(width: 3), Text('مُغلق', style: css(12, FontWeight.w400, _ink, 18))]), childWidth: 50)
                  : _td('', 6),
            ]);
          }(),
        WRow([_td('المجموع السنوي', 1, foot: true, bg: grp), _td('${sum.n}', 2, foot: true, bg: grp), _td(fmtNum(sum.total), 3, foot: true, bg: grp), _td(fmtNum(sum.ret), 4, foot: true, bg: grp), _td(fmtNum(sum.net), 5, foot: true, bg: grp), _td('', 6, foot: true, bg: grp)]),
      ]));
      if (_sup.isEmpty) {
        sheet.add(_repH('حسب المذخر'));
        sheet.add(WebTable(key: const Key('pm-sup-table'), [
          WRow([regTh('المذخر'), regTh('عدد القوائم'), regTh('المبلغ'), regTh('المردود'), regTh('الصافي')]),
          for (final g in stmtBySupplier(rows)) WRow([_td(g.name, 1), _td('${g.sum.n}', 2), _td(fmtNum(g.sum.total), 3), _td(g.sum.ret != 0 ? fmtNum(g.sum.ret) : '', 4), _td(fmtNum(g.sum.net), 5)]),
        ]));
      }
    }
    if (!r.year || _detail) {
      if (r.year) sheet.add(_repH('تفصيل القوائم'));
      sheet.add(WebTable(key: const Key('pm-table'), _detailRows(s, rows, _detail)));
    }
    sheet.add(regGrand(r.year ? 'المجموع السنوي' : 'المجموع الشهري', sum.net));
    return ListView(
      key: const Key('pm-list'),
      padding: EdgeInsets.fromLTRB(10, 14, 10, 63.8 + MediaQuery.paddingOf(context).bottom),
      children: [
        regHead('سجل الطلبيات', 'الكشف الشهري والسنوي للحسابات'),
        const SizedBox(height: 10),
        RegOpts(open: _open, summary: _summary(s), onToggle: () => setState(() => _open = !_open), child: _filters(s, d)),
        const SizedBox(height: 10),
        regActions(context,
            onPrint: () => reportFor(context, monthLogDoc(s.invMeta, rows, year: r.year, label: r.label, sup: _sup, group: _group, detail: _detail, closed: d.closed),
                title: r.year ? 'سجل الطلبيات السنوي' : 'سجل الطلبيات الشهري', name: 'purchase-log-${r.year ? r.label : r.month}')),
        const SizedBox(height: 10),
        if (!r.year) _closeBar(s, d, r.month!),
        regSheet(sheet, key: const Key('pm-sheet')),
      ],
    );
  }
}



Future<void> _lgOptChain = Future.value();

/// lgOptSave: [changes] merged into the choices kept on this phone ('lg_opts'),
/// one write after the other, so no register's choices are lost.
Future<void> lgOptPut(LocalDb db, Json changes) {
  if (changes.isEmpty) return _lgOptChain;
  return _lgOptChain = _lgOptChain.then((_) async {
    Json o = {};
    try {
      o = (jsonDecode(await db.getDevice('lg_opts') ?? '{}') as Map).cast<String, dynamic>();
    } catch (_) {}
    o.addAll(changes);
    await db.setDevice('lg_opts', jsonEncode(o));
  }).catchError((_) {});
}
