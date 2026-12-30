// puEditSupplier's sheet (.sw-form): name, phone, «مغلق». Pops 'delete' for
// «حذف المذخر»: the list asks, as the web's does.
import 'package:flutter/material.dart';

import '../../core/suppliers.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/header.dart';
import '../web/switch.dart';
import 'purchase_return_new.dart' show bidiDir;

const _navy = wNavy, _line = wSoftLine, _slate = Color(0xFF475569);

class SupplierForm extends StatefulWidget {
  const SupplierForm({super.key, required this.record, required this.isNew, required this.refuse, required this.save, required this.actions});
  final Supplier record;
  final bool isNew;

  /// Why this name cannot be saved, or null.
  final String? Function(String name) refuse;

  /// Writes it; why not, or null.
  final Future<String?> Function(Supplier s) save;
  final List<Widget> actions;

  @override
  State<SupplierForm> createState() => _SupplierFormState();
}

class _SupplierFormState extends State<SupplierForm> {
  late final _name = TextEditingController(text: widget.record.name);
  late final _phone = TextEditingController(text: widget.record.phone);
  late bool _closed = widget.record.closed;
  String? _why;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _write(Supplier s) async {
    if (_saving) return;
    _saving = true;
    final failed = await widget.save(s);
    _saving = false;
    if (!mounted) return;
    if (failed != null) return webAlert(context, failed);
    Navigator.pop(context);
  }

  Future<void> _ok() async {
    final name = _name.text.trim();
    final why = widget.refuse(name);
    setState(() => _why = why);
    if (why == null) await _write((id: widget.record.id, name: name, phone: _phone.text.trim(), closed: _closed));
  }

  Widget _labelled(String t, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 23.4, child: Text(t, style: css(12.8, FontWeight.w700, _slate, 23.4))),
        const SizedBox(height: 4),
        field,
      ]);

  Widget _input(TextEditingController c, String key, {bool phone = false}) => SizedBox(
        height: 46,
        child: TextField(
          key: Key(key),
          controller: c,
          textDirection: phone ? TextDirection.ltr : bidiDir(c.text),
          textAlign: phone ? TextAlign.right : TextAlign.start,
          keyboardType: phone ? TextInputType.phone : null,
          style: css(16, FontWeight.w400, _navy, 24),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            filled: true,
            fillColor: Colors.white,
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
          ),
          onChanged: phone ? null : (_) => setState(() {}),
        ),
      );

  @override
  Widget build(BuildContext context) {
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, String key) =>
        Expanded(child: Box(key: Key(key), height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    void flip() => setState(() => _closed = !_closed);
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: widget.isNew ? 'إضافة مذخر' : 'تعديل المذخر', titleTop: 57.5, actions: widget.actions, onClose: () => Navigator.pop(context)),
        if (_why != null)
          Container(
            key: const Key('sp-f-why'),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            color: const Color(0xFFF0F0F0),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const SizedBox(width: 10),
              Container(width: 24, height: 24, decoration: const BoxDecoration(color: Color(0xFFF27474), shape: BoxShape.circle), child: Center(child: Text('!', style: css(16, FontWeight.w700, Colors.white, 20)))),
              const SizedBox(width: 10),
              Flexible(child: Text(_why!, style: css(16, FontWeight.w300, const Color(0xFF666666), 24))),
            ]),
          ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _labelled('اسم المذخر', _input(_name, 'sp-f-name')),
              const SizedBox(height: 12),
              _labelled('الهاتف (اختياري)', _input(_phone, 'sp-f-phone', phone: true)),
              const SizedBox(height: 12),
              GestureDetector(
                key: const Key('sp-f-closed'),
                behavior: HitTestBehavior.opaque,
                onTap: flip,
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
                  const SizedBox(width: 2),
                  WebSwitch(on: _closed, onTap: flip),
                  const SizedBox(width: 8),
                  Expanded(child: Text('مذخر مغلق (يُخفى من اقتراحات الوارد الجديد ويبقى سجله)', style: css(13.44, FontWeight.w700, _slate, 23.5))),
                ])),
              ),
            ]),
          ),
        ),
        Container(
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
          padding: EdgeInsets.fromLTRB(14, 11, 14, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            action('حفظ', wPop, Colors.white, _ok, 'sp-f-save'),
            const SizedBox(width: 8),
            if (!widget.isNew) ...[action('حذف المذخر', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context, 'delete'), 'sp-f-delete'), const SizedBox(width: 8)],
            action('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context), 'sp-f-cancel'),
          ]),
        ),
      ]),
    );
  }
}
