// The app's date card (Saad 1/1/2027), in place of Material's: Arabic with
// English under it, the chosen day written out, Saturday at the left.
import 'package:flutter/material.dart';

import '../screens/purchase_month.dart' show regPickMonth;
import 'css.dart';

const _ink = Color(0xFF0F1C38), _mute = Color(0xFF5B6B82), _faint = Color(0xFF9CA3AF);
const _teal = Color(0xFF0F5F57), _tint = Color(0xFFE0EAEB);

const _monthsAr = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
const _monthsEn = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
// from Saturday, as the columns are
const _week = [('سبت', 'Sat'), ('أحد', 'Sun'), ('إثنين', 'Mon'), ('ثلاثاء', 'Tue'), ('أربعاء', 'Wed'), ('خميس', 'Thu'), ('جمعة', 'Fri')];
const _fullAr = ['السبت', 'الأحد', 'الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة'];

/// The column of a day: Saturday is 0.
int _col(DateTime d) => (d.weekday + 1) % 7;
DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// A date between [first] and [last]; null when closed.
Future<DateTime?> regPickDate(BuildContext context, {required DateTime initial, required DateTime first, required DateTime last}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showDialog<DateTime>(context: context, builder: (_) => _DateCard(_dayOf(initial), _dayOf(first), _dayOf(last)));
}

class _DateCard extends StatefulWidget {
  const _DateCard(this.initial, this.first, this.last);
  final DateTime initial, first, last;
  @override
  State<_DateCard> createState() => _DateCardState();
}

class _DateCardState extends State<_DateCard> {
  late DateTime _day = _in(widget.initial) ? widget.initial : (widget.initial.isBefore(widget.first) ? widget.first : widget.last);
  late DateTime _month = DateTime(_day.year, _day.month);
  final _typed = TextEditingController();
  bool _typing = false, _wrong = false;

  bool _in(DateTime d) => !d.isBefore(widget.first) && !d.isAfter(widget.last);

  void _turn(int by) {
    final m = DateTime(_month.year, _month.month + by);
    if (m.isBefore(DateTime(widget.first.year, widget.first.month)) || m.isAfter(widget.last)) return;
    setState(() => _month = m);
  }

  /// «يوم/شهر/سنة» as typed; null: not a day that can be chosen.
  DateTime? _read() {
    final p = _typed.text.trim().split(RegExp(r'[/\-. ]+')).map(int.tryParse).toList();
    if (p.length != 3 || p.contains(null)) return null;
    final d = DateTime(p[2]!, p[1]!, p[0]!);
    return d.day == p[0] && d.month == p[1] && _in(d) ? d : null;
  }

  void _set() {
    if (_typing) {
      final d = _read();
      if (d == null) {
        setState(() => _wrong = true);
        return;
      }
      _day = d;
    }
    Navigator.pop(context, _day);
  }

  Widget _en(String t, double size, Color color) => Text(t, textDirection: TextDirection.ltr, maxLines: 1, style: css(size, FontWeight.w400, color, size * 1.45));

  Widget _arrow(String icon, String key, VoidCallback onTap) => Box(key: Key(key), width: 44, height: 44, radius: 22, onTap: onTap, child: WebIc(icon, size: 20, color: _mute));

  Widget _header() => Row(children: [
        const WebIc('lu_calendar_days', size: 26, color: _ink),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('اختر التاريخ', style: css(17, FontWeight.w800, _ink, 24)),
            _en('Select date', 13, _mute),
          ]),
        ),
        Box(
          key: const Key('dp-type'),
          width: 44,
          height: 44,
          radius: 22,
          label: _typing ? 'اختيار من التقويم' : 'كتابة التاريخ',
          onTap: () => setState(() {
            _typing = !_typing;
            _wrong = false;
            _typed.text = '${_day.day}/${_day.month}/${_day.year}';
          }),
          child: WebIc(_typing ? 'lu_calendar_days' : 'lu_pencil', size: 22, color: _ink),
        ),
      ]);

  Widget _chosen() => Container(
        key: const Key('dp-chosen'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: _tint, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${_fullAr[_col(_day)]}، ${_day.day} ${_monthsAr[_day.month - 1]} ${_day.year}', style: css(20, FontWeight.w800, _teal, 30)),
          _en('${_week[_col(_day)].$2}, ${_monthsEn[_day.month - 1].substring(0, 3)} ${_day.day}, ${_day.year}', 14, _teal),
        ]),
      );

  Widget _monthBar() => Row(children: [
        Box(
          key: const Key('dp-month'),
          onTap: () async {
            final v = await regPickMonth(context, '${_month.year}-${'${_month.month}'.padLeft(2, '0')}');
            if (v == null || v.isEmpty || !mounted) return;
            final m = DateTime(int.parse(v.substring(0, 4)), int.parse(v.substring(5)));
            if (!m.isBefore(DateTime(widget.first.year, widget.first.month)) && !m.isAfter(widget.last)) setState(() => _month = m);
          },
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${_monthsAr[_month.month - 1]} ${_month.year}', style: css(16, FontWeight.w800, _ink, 22)),
              _en('${_monthsEn[_month.month - 1]} ${_month.year}', 13, _mute),
            ]),
            const SizedBox(width: 12),
            const WebIc('lu_chevron_down', size: 16, color: _mute),
          ]),
        ),
        const Spacer(),
        // right to left: the next month is the one at the left
        _arrow('lu_chevron_right', 'dp-back', () => _turn(-1)),
        _arrow('lu_chevron_left', 'dp-next', () => _turn(1)),
      ]);

  Widget _grid() {
    final lead = _col(_month);
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final weeks = (lead + days + 6) ~/ 7;
    Widget cell(DateTime d) {
      final own = d.month == _month.month, on = d == _day, can = _in(d);
      return Expanded(
        child: GestureDetector(
          key: Key('dp-${d.year}-${d.month}-${d.day}'),
          behavior: HitTestBehavior.opaque,
          onTap: can
              ? () => setState(() {
                    _day = d;
                    _month = DateTime(d.year, d.month);
                  })
              : null,
          child: Container(
            height: 42,
            alignment: Alignment.center,
            child: Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: on ? const BoxDecoration(color: _teal, shape: BoxShape.circle) : null,
              child: Text('${d.day}', style: css(15.5, FontWeight.w400, on ? Colors.white : (own && can ? _ink : _faint), 22)),
            ),
          ),
        ),
      );
    }

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          for (final (ar, en) in _week)
            Expanded(
              child: Column(children: [
                FittedBox(fit: BoxFit.scaleDown, child: Text(ar, textDirection: TextDirection.rtl, style: css(13.5, FontWeight.w700, _ink, 20))),
                _en(en, 12, _mute),
              ]),
            ),
        ]),
        const SizedBox(height: 6),
        for (var w = 0; w < weeks; w++) Row(children: [for (var i = 0; i < 7; i++) cell(DateTime(_month.year, _month.month, 1 - lead + w * 7 + i))]),
      ]),
    );
  }

  Widget _button(String text, String key, VoidCallback onTap, {bool filled = false}) => Expanded(
        child: Box(
          key: Key(key),
          height: 46,
          radius: 12,
          color: filled ? _teal : Colors.white,
          border: filled ? _teal : const Color(0xFF7C7F93),
          onTap: onTap,
          child: Text(text, style: css(15, FontWeight.w800, filled ? Colors.white : _ink, 22)),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          key: const Key('dp-card'),
          backgroundColor: const Color(0xFFF8F9FB),
          insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: const Color(0xFFC4C7D0), borderRadius: BorderRadius.circular(2)))),
                const SizedBox(height: 12),
                _header(),
                const SizedBox(height: 12),
                if (_typing)
                  TextField(
                    key: const Key('dp-field'),
                    controller: _typed,
                    autofocus: true,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.datetime,
                    onChanged: (_) => setState(() => _wrong = false),
                    onSubmitted: (_) => _set(),
                    decoration: InputDecoration(labelText: 'يوم/شهر/سنة', errorText: _wrong ? 'تاريخ غير صالح' : null, border: const OutlineInputBorder()),
                  )
                else ...[
                  _chosen(),
                  const SizedBox(height: 12),
                  _monthBar(),
                  const SizedBox(height: 10),
                  _grid(),
                ],
                const SizedBox(height: 14),
                Row(children: [
                  _button('تعيين', 'dp-set', _set, filled: true),
                  const SizedBox(width: 30),
                  _button('إلغاء', 'dp-cancel', () => Navigator.pop(context)),
                ]),
              ]),
            ),
          ),
        ),
      );
}
