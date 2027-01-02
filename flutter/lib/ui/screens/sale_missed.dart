// «تسجيل طلب غير متوفر» (followups.js fmQuick).
import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/missed.dart';
import '../../core/stock.dart';
import '../app_state.dart';
import '../web/css.dart';
import '../web/date_pick.dart';
import '../web/header.dart';
import '../web/switch.dart';
import '../widgets/common.dart';

class MissedPage extends StatefulWidget {
  const MissedPage({super.key, this.typed = '', this.actions = const [], this.pid, this.doctors = const []});
  final String typed;

  /// Another request for this item of the catalogue.
  final int? pid;

  /// Doctors typed before, offered under the name.
  final List<String> doctors;
  final List<Widget> actions;

  @override
  State<MissedPage> createState() => _MissedPageState();
}

typedef _Pick = ({int pid, String name});

class _MissedPageState extends State<MissedPage> {
  late final _item = TextEditingController(text: widget.typed);
  final _qty = TextEditingController(text: '1'), _doctor = TextEditingController(), _customer = TextEditingController(), _phone = TextEditingController();
  String _alt = 'none', _why = '', _warned = '';
  String? _date, _error;
  bool _rx = false, _saving = false;
  _Pick? _picked;
  late final String _id = 'fm${AppScope.read(context).today.millisecondsSinceEpoch.toRadixString(36)}${[for (var i = 0; i < 4; i++) '0123456789abcdefghijklmnopqrstuvwxyz'[Random.secure().nextInt(36)]].join()}';

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    final p = widget.pid == null ? null : app.product('${widget.pid}');
    if (p == null) return;
    _picked = (pid: widget.pid!, name: app.forms.dispName(p));
    _item.text = _picked!.name;
  }

  @override
  void dispose() {
    for (final c in [_item, _qty, _doctor, _customer, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  String _day(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  /// The catalogue's closest names (fmSuggest).
  List<({int pid, String name, double sim, String state})> _suggestions(AppState app) {
    final q = _item.text.trim();
    if (_picked != null || q.length < 2) return const [];
    return [
      for (final p in app.search(q).take(6))
        (
          pid: intOf(p['id']),
          name: app.forms.dispName(p),
          sim: max(missedSim(q, app.forms.dispName(p)), missedSim(q, str(p['name']))),
          state: truthy(p['arch']) ? 'مؤرشفة' : (isInStock(p) ? 'متوفرة' : 'غير متوفرة'),
        )
    ];
  }

  Future<void> _pickDate() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final today = AppScope.read(context).today;
    final d = await regPickDate(context, initial: DateTime.tryParse(_date ?? '') ?? today, first: DateTime(today.year - 2), last: today);
    if (d != null && mounted) setState(() => _date = _day(d));
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final app = AppScope.read(context);
    final item = (_picked?.name ?? _item.text).trim();
    if (item.isEmpty) return setState(() => _error = 'اكتب اسم المادة');
    // a close name in the catalogue is offered once before a new one is made
    if (_picked == null && _warned != missedNorm(item) && _suggestions(app).any((s) => s.sim >= .6)) {
      return setState(() {
        _warned = missedNorm(item);
        _error = 'توجد مادة مشابهة في القائمة أعلاه: اخترها، أو اضغط حفظ مجدداً لتسجيلها كمادة جديدة';
      });
    }
    final pid = _picked?.pid;
    final p = pid == null ? null : app.product('$pid');
    final record = buildMissed(
      id: _id,
      pid: pid,
      item: item,
      alt: _alt,
      reason: _why.isNotEmpty ? _why : (p == null ? 'never' : (isInStock(p) ? '' : 'out')),
      qty: intOf(_qty.text),
      rx: _rx,
      doctor: _doctor.text,
      customer: _customer.text,
      phone: _phone.text,
      date: _date ?? _day(app.today),
      now: app.outbox.serverNow,
      by: app.role!.name.isEmpty ? 'المدير' : app.role!.name,
    );
    setState(() => _saving = true);
    try {
      final sent = await app.busy(() => app.missed.put(record));
      if (mounted) Navigator.pop(context, sent);
    } on StateError {
      if (mounted) setState(() => _error = 'التسجيل من هذا الهاتف يحتاج تفعيل «البيع وتعديل المخزون» من الإعدادات');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The doctors typed before that match what is in the field (fmDrList).
  List<String> _doctorHints() {
    final q = missedNorm(_doctor.text);
    return [for (final n in widget.doctors) if (missedNorm(n) != q && missedNorm(n).contains(q)) n].take(6).toList();
  }

  Widget _input(Key key, TextEditingController c, {String hint = '', TextInputType? type, bool ltr = false, ValueChanged<String>? onChanged}) => SizedBox(
        height: 48,
        child: TextField(
          key: key,
          controller: c,
          keyboardType: type,
          textDirection: ltr ? TextDirection.ltr : null,
          textAlign: ltr ? TextAlign.right : TextAlign.start,
          expands: true,
          maxLines: null,
          textAlignVertical: TextAlignVertical.center,
          contextMenuBuilder: arabicMenu,
          onChanged: onChanged ?? (_) => setState(() => _error = null),
          style: css(16, FontWeight.w500, Colors.black),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: css(16, FontWeight.w500, wMute),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: wControl)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: wNavy)),
          ),
        ),
      );

  /// .cu-seg: each chip its word's width, the room left over shared equally.
  Widget _altRow() {
    final narrow = MediaQuery.sizeOf(context).width <= 380;
    final size = narrow ? 12.0 : 14.0, pad = narrow ? 4.0 : 8.0, gap = narrow ? 4.0 : 6.0;
    TextStyle style(bool on) => css(size, FontWeight.w800, on ? Colors.white : wNavy, size * 1.2);
    final words = [
      for (final t in missedAlt.values) (TextPainter(text: TextSpan(text: t, style: style(false)), textDirection: TextDirection.rtl, textScaler: MediaQuery.textScalerOf(context))..layout()).width + 2 * pad + 2
    ];
    return LayoutBuilder(builder: (context, box) {
      final extra = (box.maxWidth - 2 * gap - words.fold<double>(0, (a, b) => a + b)) / words.length;
      return Row(children: [
        for (final (i, k) in missedAlt.keys.indexed) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(
            flex: max(1, ((words[i] + extra) * 100).round()),
            child: Box(key: Key('miss-alt-$k'), height: 44, color: _alt == k ? wNavy : Colors.white, radius: 12, border: _alt == k ? wNavy : wControl, padding: EdgeInsets.symmetric(horizontal: pad), onTap: () => setState(() => _alt = k), child: FittedBox(fit: BoxFit.scaleDown, child: Text(missedAlt[k]!, maxLines: 1, style: style(_alt == k)))),
          ),
        ],
      ]);
    });
  }

  Widget _choice(String label, bool on, VoidCallback tap, Key key) => Expanded(
        child: Box(key: key, height: 44, color: on ? wNavy : Colors.white, radius: 12, border: on ? wNavy : wControl, padding: const EdgeInsets.symmetric(horizontal: 8), onTap: tap, child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: css(14, FontWeight.w800, on ? Colors.white : wNavy, 16.8)))),
      );

  Widget _caption(String t) => SizedBox(height: 22.75, child: Text(t, style: css(13, FontWeight.w400, wMute, 22.75)));

  Widget _labelled(String t, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 22.4, child: Text(t, style: css(12.8, FontWeight.w800, wSec, 22.4))),
        const SizedBox(height: 5),
        field,
      ]);

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, Key key) =>
        Expanded(child: Box(key: key, height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    Widget why(String k) => _choice(missedWhy[k]!, _why == k, () => setState(() => _why = _why == k ? '' : k), Key('miss-why-$k'));
    final date = DateTime.parse(_date ?? _day(app.today));
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: 'تسجيل طلب غير متوفر', actions: widget.actions, onClose: () => Navigator.pop(context)),
        Expanded(
          child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _input(const Key('miss-item'), _item, hint: 'اسم المادة المطلوبة', onChanged: (_) => setState(() {
                  _picked = null;
                  _error = null;
                })),
            if (_picked != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('✓ تم اختيار المادة من القائمة', style: css(12.8, FontWeight.w700, const Color(0xFF065F46)))),
            for (final s in _suggestions(app))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Box(
                  key: Key('miss-sug-${s.pid}'),
                  height: 44,
                  color: Colors.white,
                  radius: 12,
                  border: wLine,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  onTap: () => setState(() {
                    _picked = (pid: s.pid, name: s.name);
                    _item.text = s.name;
                    _error = null;
                  }),
                  child: Row(children: [
                    Expanded(child: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14, FontWeight.w700, wNavy))),
                    const SizedBox(width: 8),
                    Text(s.state, style: css(12, FontWeight.w400, wMute)),
                  ]),
                ),
              ),
            const SizedBox(height: 26),
            _caption('ماذا فعل الزبون؟'),
            const SizedBox(height: 10),
            _altRow(),
            const SizedBox(height: 18),
            _caption('سبب عدم البيع (اختياري)'),
            const SizedBox(height: 10),
            Row(children: [why('out'), const SizedBox(width: 8), why('never')]),
            const SizedBox(height: 8),
            Row(children: [why('price'), const SizedBox(width: 8), why('brand')]),
            const SizedBox(height: 18),
            SizedBox(
              height: 74.75,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.end, children: [
                    SizedBox(height: 22.75, child: Text('الكمية المطلوبة', style: css(13, FontWeight.w800, wMute, 22.75))),
                    const SizedBox(height: 4),
                    _input(const Key('miss-qty'), _qty, type: TextInputType.number, ltr: true),
                  ]),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 44,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      WebSwitch(key: const Key('miss-rx'), on: _rx, onTap: () => setState(() => _rx = !_rx)),
                      const SizedBox(width: 8),
                      Text('بوصفة طبية', style: css(13.44, FontWeight.w800, wMute, 23.52)),
                    ]),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 10),
            _labelled('اسم الطبيب (اختياري)', _input(const Key('miss-dr'), _doctor, hint: 'اسم الطبيب الذي طلب المادة')),
            if (_doctorHints().isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final n in _doctorHints())
                  GestureDetector(
                    key: Key('miss-dr-$n'),
                    onTap: () => setState(() => _doctor.text = n),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: wControl)),
                      child: Text(n, style: css(12, FontWeight.w700, wNavy, 18)),
                    ),
                  ),
              ]),
            ],
            const SizedBox(height: 10),
            _labelled(
              'تاريخ الطلب',
              Box(
                key: const Key('miss-date'),
                height: 48,
                radius: 12,
                border: wControl,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                onTap: _pickDate,
                child: Row(textDirection: TextDirection.ltr, children: [Text('${date.month}/${date.day}/${date.year}', textDirection: TextDirection.ltr, style: css(16, FontWeight.w500, Colors.black))]),
              ),
            ),
            const SizedBox(height: 10),
            _input(const Key('miss-customer'), _customer, hint: 'اسم الزبون (اختياري)'),
            const SizedBox(height: 10),
            _input(const Key('miss-phone'), _phone, hint: 'رقم الهاتف (اختياري، للاتصال عند توفر المادة)', type: TextInputType.phone),
          ])),
        ),
        if (_error != null) Container(key: const Key('miss-error'), color: const Color(0xFFF0F0F0), padding: const EdgeInsets.all(12), width: double.infinity, child: Text(_error!, textAlign: TextAlign.center, style: css(14, FontWeight.w700, wSub, 21))),
        Container(
          padding: EdgeInsets.fromLTRB(14, 10, 14, 10 + MediaQuery.paddingOf(context).bottom),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: wLine))),
          child: Row(children: [
            action('حفظ', const Color(0xFF0A1428), Colors.white, _save, const Key('miss-save')),
            const SizedBox(width: 8),
            action('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context), const Key('miss-cancel')),
          ]),
        ),
      ]),
    );
  }
}
