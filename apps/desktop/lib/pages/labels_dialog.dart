import 'dart:convert';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:ui' as ui;

import '../print/a4_view.dart';
import '../print/paper.dart';
import '../providers.dart';
import '../ui_bits.dart';
import 'count_actions.dart';

num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;

/// يرسم ملصقات صفحة واحدة بمقاسات ورقة التقسيم التي حسبها منطق الويب (lblGeom وlblBits).
void paintLabels(Canvas c, Map<String, dynamic> lay, Map<String, dynamic> cfg, List<Map<String, dynamic>?> slots) {
  final g = lay['g'] as Map;
  final cols = _n(g['cols']).toInt(), w = _n(g['w']).toDouble(), h = _n(g['h']).toDouble();
  final fs = _n(lay['fs']).toDouble();
  for (var i = 0; i < slots.length; i++) {
    final x = _n(g['ml']) + (i % cols) * (w + _n(g['gx'])), y = _n(g['mt']) + (i ~/ cols) * (h + _n(g['gy']));
    final box = Rect.fromLTWH(x.toDouble(), y.toDouble(), w, h);
    if (cfg['guides'] == true) {
      c.drawRect(box, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.15
        ..color = const Color(0xFF888888));
    }
    final it = slots[i];
    if (it == null) continue;
    c.save();
    c.clipRect(box);
    final iw = w - 2.4;
    var top = box.top + 0.8, bottom = box.bottom - 0.8;
    final line = fs * 25.4 / 72 * 1.2;
    if (cfg['shop'] == true) top += paintText(c, '${cfg['shopName']}', Rect.fromLTWH(box.left + 1.2, top, iw, line), pt: fs * .8, bold: true);
    if (cfg['name'] == true) top += paintText(c, '${it['name']}', Rect.fromLTWH(box.left + 1.2, top, iw, line * 2), pt: fs, bold: true, maxLines: h > 20 ? 2 : 1);
    if (cfg['price'] == true && '${it['priceText']}'.isNotEmpty) {
      bottom -= line * 1.05;
      paintText(c, '${it['priceText']}', Rect.fromLTWH(box.left + 1.2, bottom, iw, line), pt: fs * 1.05, bold: true);
    }
    if (cfg['num'] == true) {
      bottom -= line * .85;
      paintText(c, '${it['bc']}', Rect.fromLTWH(box.left + 1.2, bottom, iw, line), pt: fs * .85, dir: TextDirection.ltr);
    }
    final bits = '${it['bits']}', quiet = _n(it['quiet']).toInt();
    final bh = bottom - top - 0.8;
    if (bits.isNotEmpty && bh > 2) {
      final mod = iw / (bits.length + quiet * 2);
      final x0 = box.left + 1.2 + quiet * mod;
      final p = Paint()
        ..isAntiAlias = false
        ..color = const Color(0xFF000000);
      for (var k = 0; k < bits.length;) {
        if (bits[k] != '1') {
          k++;
          continue;
        }
        var j = k;
        while (j < bits.length && bits[j] == '1') {
          j++;
        }
        c.drawRect(Rect.fromLTWH(x0 + k * mod, top + 0.4, (j - k) * mod, bh), p);
        k = j;
      }
    }
    c.restore();
  }
}

/// ملصقات الباركود للمواد المحددة: تقسيم ورقة A4، النسخ، البدء من ملصق، ثم طباعة أو PDF.
class LabelsDialog extends ConsumerStatefulWidget {
  const LabelsDialog({super.key, required this.ids});
  final List<int> ids;
  @override
  ConsumerState<LabelsDialog> createState() => _LabelsDialogState();
}

class _LabelsDialogState extends ConsumerState<LabelsDialog> {
  Map<String, dynamic>? _meta, _lay;
  Map<String, dynamic> _cfg = {};
  List<Map<String, dynamic>> _items = [];
  ui.Image? _preview;
  String _msg = '';
  bool _busy = false;
  final _copies = TextEditingController(), _start = TextEditingController();

  CatalogEngine get _eng => ref.read(catalogProvider).value!.engine;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final meta = jsonDecode(_eng.m4Call('__m10LblMeta', const [])) as Map<String, dynamic>;
    final p = await SharedPreferences.getInstance();
    final saved = p.getString('labels.cfg');
    _meta = meta;
    _cfg = {...Map<String, dynamic>.from(meta['def'] as Map), if (saved != null) ...jsonDecode(saved) as Map<String, dynamic>};
    _copies.text = '${_cfg['copies']}';
    _start.text = '${_cfg['start']}';
    await _refresh();
  }

  Future<void> _refresh() async {
    final act = CountActions(ref, context);
    final items = jsonDecode(_eng.m4Call('__m10LblItems', [jsonEncode(widget.ids), act.ctx(const [])])) as List;
    final lay = jsonDecode(_eng.m4Call('__m10LblLayout', [jsonEncode(_cfg), jsonEncode(items)])) as Map<String, dynamic>;
    _lay = lay;
    _items = [for (final x in lay['items'] as List) x as Map<String, dynamic>];
    final pages = _pages();
    if (pages.isNotEmpty) {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      c.drawRect(const Rect.fromLTWH(0, 0, 630, 891), Paint()..color = const Color(0xFFFFFFFF));
      c.scale(3);
      paintLabels(c, lay, _cfg, pages.first);
      _preview = await rec.endRecording().toImage(630, 891);
    } else {
      _preview = null;
    }
    if (mounted) setState(() {});
  }

  List<List<Map<String, dynamic>?>> _pages() {
    final per = _n((_lay!['g'] as Map)['per']).toInt();
    final copies = _n(_cfg['copies']).toInt().clamp(1, 500), start = _n(_cfg['start']).toInt().clamp(1, per) - 1;
    final slots = <Map<String, dynamic>?>[
      if (_items.any((x) => '${x['bc']}'.isNotEmpty)) ...List<Map<String, dynamic>?>.filled(start, null),
      for (final it in _items)
        if ('${it['bc']}'.isNotEmpty) ...List.filled(copies, it),
    ];
    return [for (var i = 0; i < slots.length; i += per) slots.sublist(i, i + per > slots.length ? slots.length : i + per)];
  }

  Future<void> _set(String k, Object v) async {
    _cfg[k] = v;
    final p = await SharedPreferences.getInstance();
    await p.setString('labels.cfg', jsonEncode(_cfg));
    await _refresh();
  }

  Future<void> _generate() async {
    if (_busy) return;
    setState(() => _busy = true);
    final act = CountActions(ref, context);
    try {
      await DiwanBusy.instance.run(() async {
        final res = jsonDecode(_eng.m4Call('__m10LblGen', [jsonEncode(widget.ids), act.ctx(const [])], wait: true)) as Map<String, dynamic>;
        if ('${res['err']}'.isNotEmpty) throw PurchaseException('${res['err']}');
        await act.applyCountWrites(res);
      });
      _msg = 'وُلِّد الباركود وحُفظ.';
    } catch (_) {
      await ref.read(catalogProvider.notifier).reload();
      _msg = 'تعذّر حفظ الباركود. تحقق من الإنترنت.';
    }
    _busy = false;
    if (mounted) await _refresh();
  }

  Future<void> _out(bool pdf) async {
    if (_busy) return;
    final pages = _pages();
    if (pages.isEmpty) return;
    if (pages.length > 20) {
      setState(() => _msg = 'أكثر من 20 صفحة: قلّل عدد المواد أو النسخ.');
      return;
    }
    setState(() => _busy = true);
    try {
      await DiwanBusy.instance.run(() async {
        final out = <A4Page>[for (final pg in pages) await paintA4(300, (c) => paintLabels(c, _lay!, _cfg, pg))];
        if (pdf) {
          _msg = 'حُفظ الملف: ${await saveA4Pdf('labels-${DateTime.now().millisecondsSinceEpoch}', out)}';
        } else {
          await printA4Pages('ملصقات الباركود', out);
          _msg = 'أُرسلت الملصقات إلى الطابعة.';
        }
      });
    } catch (e) {
      _msg = 'تعذّر الإخراج: $e';
    }
    _busy = false;
    if (mounted) setState(() {});
  }

  Widget _check(String k, String label) => SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(label), value: _cfg[k] == true, onChanged: (v) => _set(k, v));

  @override
  Widget build(BuildContext context) {
    final meta = _meta;
    final missing = _items.where((x) => '${x['bc']}'.isEmpty).length;
    final pages = _lay == null ? 0 : _pages().length;
    return AlertDialog(
      title: Text('ملصقات الباركود (${fmtNum(widget.ids.length)} مادة)'),
      content: SizedBox(
        width: 720,
        height: (MediaQuery.sizeOf(context).height - 230).clamp(240.0, 520.0),
        child: meta == null
            ? const Center(child: CircularProgressIndicator())
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: ListView(children: [
                    DropdownButtonFormField<String>(
                      initialValue: (meta['sheets'] as List).any((s) => '${s['n']}' == '${_cfg['sheet']}') ? '${_cfg['sheet']}' : '24',
                      decoration: const InputDecoration(labelText: 'تقسيم ورقة A4', isDense: true),
                      items: [for (final s in meta['sheets'] as List) DropdownMenuItem(value: '${s['n']}', child: Text('${s['n']} ملصقاً (${s['cols']}×${s['rows']}) • ${s['w']}×${s['h']} ملم'))],
                      onChanged: (v) => _set('sheet', v ?? '24'),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: TextField(controller: _copies, decoration: const InputDecoration(labelText: 'النسخ لكل مادة', isDense: true), onChanged: (v) => _set('copies', int.tryParse(v) ?? 1))),
                      const SizedBox(width: 10),
                      Expanded(child: TextField(controller: _start, decoration: const InputDecoration(labelText: 'البدء من الملصق', isDense: true), onChanged: (v) => _set('start', int.tryParse(v) ?? 1))),
                    ]),
                    _check('name', 'اسم المادة'),
                    _check('num', 'رقم الباركود'),
                    _check('price', 'السعر'),
                    _check('shop', 'اسم الصيدلية'),
                    _check('guides', 'خطوط القص'),
                    if (missing > 0) ...[
                      Text('${fmtNum(missing)} مادة بلا باركود لن تُطبع.', style: const TextStyle(color: Colors.orange)),
                      TextButton.icon(onPressed: _busy ? null : _generate, icon: const Icon(LucideIcons.barcode, size: 16), label: const Text('توليد باركود داخلي لها')),
                    ],
                    if (_msg.isNotEmpty) Text(_msg, style: TextStyle(color: context.cTextSub, fontSize: 12)),
                  ]),
                ),
                const SizedBox(width: 14),
                SizedBox(
                  width: 320,
                  child: Column(children: [
                    Expanded(
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 210 / 297,
                          child: Container(
                            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xFFCCCCCC))),
                            child: _preview == null ? const Center(child: Text('لا يوجد ما يُطبع', style: TextStyle(color: Colors.black54))) : RawImage(image: _preview, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text('${fmtNum(pages)} صفحة', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                  ]),
                ),
              ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
        OutlinedButton.icon(onPressed: pages == 0 || _busy ? null : () => _out(true), icon: const Icon(LucideIcons.fileText, size: 16), label: const Text('حفظ PDF')),
        FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size(120, 44)), onPressed: pages == 0 || _busy ? null : () => _out(false), icon: const Icon(LucideIcons.printer, size: 16), label: const Text('طباعة')),
      ],
    );
  }
}
