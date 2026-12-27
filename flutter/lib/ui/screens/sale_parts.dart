// Small widgets of the sale screen.
part of 'sale.dart';

/// .setup-sw: 52x32, the knob at the start when off.
class _Switch extends StatelessWidget {
  const _Switch({super.key, required this.on, required this.onTap});
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        toggled: on,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 52,
            height: 32,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: on ? const Color(0xFF0B7A5A) : wControl, borderRadius: BorderRadius.circular(999)),
            alignment: on ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [cssShadow(const Color(0x59000000), 0, 1, 3)]),
              child: on ? const Center(child: WebIc('lu_check', size: 14, color: Color(0xFF0B7A5A))) : null,
            ),
          ),
        ),
      );
}

/// border: 1px dashed, radius 10.
class _Dashed extends CustomPainter {
  const _Dashed();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF94A3B8);
    final path = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(.5), const Radius.circular(10)));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 6) {
        canvas.drawPath(m.extractPath(d, d + 3), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => false;
}

/// The eye button: the receipt picture, nothing to press but «إغلاق».
class _Peek extends StatefulWidget {
  const _Peek(this.load);
  final Future<List<ui.Image>> Function() load;

  @override
  State<_Peek> createState() => _PeekState();
}

class _PeekState extends State<_Peek> {
  List<ui.Image>? _pages;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    widget.load().then((p) {
      if (mounted) setState(() => _pages = p);
    }, onError: (Object _) {
      if (mounted) setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    for (final p in _pages ?? const <ui.Image>[]) {
      p.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: _failed
                  ? Text('تعذّر تجهيز المعاينة', style: css(14, FontWeight.w700, wRed))
                  : _pages == null
                      ? Padding(padding: const EdgeInsets.all(24), child: Text('جاري التجهيز', style: css(14, FontWeight.w700, wMute)))
                      : SingleChildScrollView(child: Column(children: [for (final p in _pages!) AspectRatio(aspectRatio: p.width / p.height, child: RawImage(image: p, fit: BoxFit.contain))])),
            ),
            const SizedBox(height: 10),
            Box(width: double.infinity, height: 48, color: wPop, radius: 12, onTap: () => Navigator.pop(context), child: Text('إغلاق', style: css(15.2, FontWeight.w800, Colors.white))),
          ]),
        ),
      );
}

/// «بيانات الفاتورة»: the web shows it as a full page.
class _InfoPage extends StatefulWidget {
  final List<Widget> actions;
  const _InfoPage({required this.actions, required this.needCustomer, required this.date, required this.company, required this.customer, required this.doctor, required this.notes});
  final bool needCustomer;
  final DateTime date;
  final TextEditingController company, customer, doctor, notes;

  @override
  State<_InfoPage> createState() => _InfoPageState();
}

class _InfoPageState extends State<_InfoPage> {
  String? _error;

  void _confirm() {
    if (widget.needCustomer && widget.customer.text.trim().isEmpty) {
      setState(() => _error = 'اسم الزبون مطلوب للبيع الآجل');
      return;
    }
    Navigator.pop(context, true);
  }

  Widget _field(String label, Key key, TextEditingController c, {String hint = 'اختياري', int lines = 1, bool focus = false}) {
    OutlineInputBorder b(Color color) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: color, width: 2));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(label, style: css(13.12, FontWeight.w800, wLabel, 22.96)),
        const SizedBox(height: 4),
        SizedBox(
          height: lines == 1 ? 48 : 62,
          child: TextField(
            key: key,
            controller: c,
            autofocus: focus,
            expands: true,
            maxLines: null,
            minLines: null,
            textAlignVertical: TextAlignVertical.center,
            style: css(16, FontWeight.w400, Colors.black),
            contextMenuBuilder: arabicMenu,
            decoration: InputDecoration(
              hintText: hint.isEmpty ? null : hint,
              hintStyle: css(16, FontWeight.w400, const Color(0xFF757575)),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              enabledBorder: b(wControl),
              focusedBorder: b(wNavy),
            ),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, Key key) =>
        Expanded(child: Box(key: key, height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    const ghost = Color(0xFFEEF1F6);
    final d = widget.date;
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(
          title: widget.needCustomer ? 'بيانات الزبون (بيع آجل)' : 'بيانات الفاتورة',
          actions: widget.actions,
          onClose: () => Navigator.pop(context, false),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 22, 16, 14), children: [
            _field('إلى شركة', const Key('info-company'), widget.company),
            _field('اسم الزبون', const Key('info-customer'), widget.customer, hint: widget.needCustomer ? 'مطلوب للبيع الآجل' : 'اختياري', focus: true),
            _field('اسم الطبيب المعالج', const Key('info-doctor'), widget.doctor),
            Text('التاريخ', style: css(13.12, FontWeight.w800, wLabel, 22.96)),
            const SizedBox(height: 4),
            Container(
              height: 48,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: wControl, width: 2)),
              child: Row(textDirection: TextDirection.ltr, children: [
                Text('${d.month}/${d.day}/${d.year}', textDirection: TextDirection.ltr, style: css(16, FontWeight.w400, Colors.black)),
                const Spacer(),
                // the mark the browser draws in a date field
                SvgPicture.string(_calendarSvg, width: 16, height: 16),
              ]),
            ),
            _field('ملاحظات', const Key('info-notes'), widget.notes, hint: '', lines: 2),
            if (_error != null) Text(_error!, textAlign: TextAlign.center, style: css(14, FontWeight.w700, wRed)),
          ]),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(14, 10, 14, 10 + MediaQuery.paddingOf(context).bottom),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: wLine))),
          child: Row(children: [
            action('متابعة', wPop, Colors.white, _confirm, const Key('info-ok')),
            const SizedBox(width: 8),
            if (!widget.needCustomer) ...[action('تخطي', ghost, wSec, () => Navigator.pop(context, true), const Key('info-skip')), const SizedBox(width: 8)],
            action('إلغاء', ghost, wSec, () => Navigator.pop(context, false), const Key('info-cancel')),
          ]),
        ),
      ]),
    );
  }
}

/// The two shadows (0 -12px 36px, a quarter of navy) thrown up by sheets that
/// wait just below the screen.
class _BottomShade extends CustomPainter {
  const _BottomShade();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final p = Paint()
      ..color = const Color(0x400A1428)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
    for (var i = 0; i < 2; i++) {
      canvas.drawRect(Rect.fromLTRB(-40, size.height - 12, size.width + 40, size.height + 80), p);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BottomShade old) => false;
}

const _calendarSvg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" fill="none" stroke="#000" stroke-width="1.6"><path d="M2 3h12v11.5H2z"/><path d="M2 6h12" stroke-width="2.4"/><path d="M5 1v3M11 1v3"/></svg>';
