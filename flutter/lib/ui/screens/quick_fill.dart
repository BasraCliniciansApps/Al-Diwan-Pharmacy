// «تعبئة سريعة» of the item form (web scanProductImage, fillFromTypedName,
// showAiScanResult): the key of this phone, the question, and what of the
// answer goes into the form. Nothing is saved here.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/ai_fill.dart';
import '../../core/js.dart';
import '../../data/ocr.dart';
import '../../data/openai.dart';
import '../app_state.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/header.dart';
import '../web/switch.dart';
import '../web/tools.dart';

const _keyName = 'openai_key';

/// The photo from the camera or the gallery, made small; tests replace it.
Future<XFile?> Function(bool camera) quickFillPicker = (camera) => ImagePicker().pickImage(source: camera ? ImageSource.camera : ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);

/// Typed by its owner and kept on this phone only.
Future<void> editAiKey(BuildContext context) async {
  final s = AppScope.read(context);
  final old = await s.db.getDevice(_keyName) ?? '';
  if (!context.mounted) return;
  final v = await webInput(context, title: 'مفتاح OpenAI', confirm: 'حفظ', label: old.isEmpty ? 'الصق مفتاح API من حسابك في OpenAI' : 'يوجد مفتاح محفوظ. الصق مفتاحاً جديداً لتغييره');
  if (v == null || v.trim().isEmpty) return;
  await s.db.setDevice(_keyName, v.replaceAll(RegExp(r'\s'), ''));
}

/// Asks about a photo ([camera] or gallery) or about [typedName]. The fields
/// the user ticked, by name; null when nothing is to be filled.
Future<({AiResult result, Set<String> keys})?> quickFill(BuildContext context,
    {bool camera = false, String? typedName, required int pid, required Map<String, List<String>> departments, required List<(String, String)> forms, required Map<String, bool> empty}) async {
  final s = AppScope.read(context);
  var key = await s.db.getDevice(_keyName) ?? '';
  if (key.isEmpty) {
    if (!context.mounted) return null;
    await editAiKey(context);
    key = await s.db.getDevice(_keyName) ?? '';
    // a photo can still be read on the phone
    if (key.isEmpty && typedName != null) return null;
  }
  final photo = typedName == null ? await quickFillPicker(camera) : null;
  if (typedName == null && photo == null) return null;
  final AiResult r;
  try {
    r = await s.busy(() async {
      // unread by the phone: the photo alone goes
      final packText = photo == null ? '' : await readPackText(photo.path);
      AiResult phoneOnly(String why) => fromPackText(packText, products: s.products, why: why);
      if (key.isEmpty) return phoneOnly('لا يوجد مفتاح OpenAI.');
      try {
        final text = await askOpenAi(
            key: key,
            prompt: aiPrompt(departments: departments, forms: forms, products: s.products, typedName: typedName, packText: packText),
            jpeg: photo == null ? null : await photo.readAsBytes());
        return normalizeAi(parseAiJson(text), departments: departments, forms: forms, products: s.products, typedName: typedName);
      } on AiError catch (e) {
        // no credit, no network, a refused key, a busy service: the phone's
        // own reading, with no question asked; the reason is in the note
        final phone = phoneOnly(e.message);
        if (phone.brand.isEmpty && phone.strength.isEmpty && phone.meta.isEmpty && phone.expiry.isEmpty) rethrow;
        return phone;
      }
    });
  } on AiError catch (e) {
    if (context.mounted) await webAlert(context, 'تعذّرت القراءة', text: e.message);
    return null;
  } on FormatException catch (e) {
    if (context.mounted) await webAlert(context, 'تعذّرت القراءة', text: e.message);
    return null;
  }
  if (!context.mounted) return null;
  final keys = await _choose(context, r, byName: typedName != null, empty: empty, similar: similarItems(r, s.products, pid));
  return keys == null || keys.isEmpty ? null : (result: r, keys: keys);
}

/// What the model knows of [typedName], for the small button inside a field:
/// no list to tick and no photo. Null when it could not be asked.
Future<AiResult?> askByName(BuildContext context, String typedName, {required Map<String, List<String>> departments, required List<(String, String)> forms}) async {
  final s = AppScope.read(context);
  var key = await s.db.getDevice(_keyName) ?? '';
  if (key.isEmpty) {
    if (!context.mounted) return null;
    await editAiKey(context);
    key = await s.db.getDevice(_keyName) ?? '';
    if (key.isEmpty) return null;
  }
  try {
    return await s.busy(() async {
      final text = await askOpenAi(key: key, prompt: aiPrompt(departments: departments, forms: forms, products: s.products, typedName: typedName));
      return normalizeAi(parseAiJson(text), departments: departments, forms: forms, products: s.products, typedName: typedName);
    });
  } on AiError catch (e) {
    if (context.mounted) await webAlert(context, 'تعذّر الملء', text: e.message);
  } on FormatException catch (e) {
    if (context.mounted) await webAlert(context, 'تعذّر الملء', text: e.message);
  }
  return null;
}

/// A supplier's invoice read by the model. Null (with no message) when there
/// is no key, no credit, no network or no line: the phone then reads it itself.
Future<Json?> aiInvoice(AppState s, String path) async {
  final key = await s.db.getDevice(_keyName) ?? '';
  if (key.isEmpty) return null;
  try {
    final text = await askOpenAi(key: key, prompt: invoicePrompt, jpeg: await File(path).readAsBytes());
    final res = invoiceRead(parseAiJson(text));
    return (res['rows'] as List).isEmpty ? null : res;
  } on AiError {
    return null;
  } on FormatException {
    return null;
  } on IOException {
    return null;
  }
}

/// The rows of the answer: name, label, value, read from the pack or suggested.
List<(String, String, String, bool)> _rows(AiResult r) => [
      ('name', 'الاسم التجاري والتركيز', r.name, true),
      ('brand', 'الشركة', r.brand, true),
      ('meta', 'العبوة / الشكل الدوائي', r.meta, true),
      ('expiry', 'تاريخ النفاذ', r.expiry, true),
      ('active', 'المادة الفعالة', r.active, r.activeFromPack),
      ('details', 'الوصف والاستخدام', r.details, false),
      ('keywords', 'كلمات البحث', r.keywords.join('، '), false),
      ('form', 'الشكل الدوائي', r.formName, false),
      ('department', 'القسم الرئيسي', r.department, false),
      ('category', 'التصنيف الفرعي', r.category, false),
    ];

Future<Set<String>?> _choose(BuildContext context, AiResult r, {required bool byName, required Map<String, bool> empty, required List<Json> similar}) async {
  final rows = _rows(r);
  if (rows.every((x) => x.$3.isEmpty)) {
    await webAlert(context, byName ? 'لم يتعرف الذكاء الصناعي على هذا الاسم' : 'لم يتعرف الذكاء الصناعي على العبوة',
        text: byName ? 'جرّب كتابة الاسم التجاري بالإنجليزية كما هو مطبوع على العبوة.' : 'جرّب صورة أقرب بإضاءة جيدة تُظهر الاسم بوضوح.');
    return null;
  }
  return Navigator.push<Set<String>>(context, MaterialPageRoute(builder: (_) => _Result(r, byName, empty, similar)));
}

class _Result extends StatefulWidget {
  const _Result(this.r, this.byName, this.empty, this.similar);
  final AiResult r;
  final bool byName;
  final Map<String, bool> empty;
  final List<Json> similar;
  @override
  State<_Result> createState() => _ResultState();
}

class _ResultState extends State<_Result> {
  // only an empty field is ticked
  late final ticked = {for (final x in _rows(widget.r)) if (x.$3.isNotEmpty && widget.empty[x.$1] == true) x.$1};

  static const _line = Color(0xFFE2E8F0), _orange = Color(0xFFB45309);

  Widget _note(String text, Color fg, Color bg) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          WebIc('lu_triangle_alert', size: 16, color: fg),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: css(13.1, FontWeight.w400, fg, 22))),
        ]),
      );

  Widget _title(String text, String icon, Color c) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 2),
        child: Row(children: [WebIc(icon, size: 15, color: c), const SizedBox(width: 6), Text(text, style: css(13.1, FontWeight.w800, c, 20))]),
      );

  Widget _row((String, String, String, bool) x) {
    final (key, label, value, _) = x;
    const rule = BoxDecoration(border: Border(bottom: BorderSide(color: _line)));
    if (value.isEmpty) {
      return Container(decoration: rule, padding: const EdgeInsets.symmetric(vertical: 9), child: Text('$label: لم يُقرأ', style: css(13.1, FontWeight.w400, wMute, 20)));
    }
    final on = ticked.contains(key), filled = widget.empty[key] != true;
    final ltr = !const ['details', 'keywords', 'form', 'department', 'category'].contains(key);
    void flip() => setState(() => on ? ticked.remove(key) : ticked.add(key));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: flip,
      child: Container(
        decoration: rule,
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          WebSwitch(key: Key('ai-$key'), on: on, onTap: flip),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(label, style: css(12.8, FontWeight.w800, wMute, 20)),
              if (filled) Text('(الحقل معبأ — علّم لاستبداله)', style: css(12, FontWeight.w700, _orange, 19)),
              Text(value, textDirection: ltr ? TextDirection.ltr : TextDirection.rtl, textAlign: ltr ? TextAlign.left : TextAlign.right, style: css(14.4, FontWeight.w700, wText, 22)),
            ]),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r, byName = widget.byName;
    final rows = _rows(r);
    final conf = const {'high': ('عالية', Color(0xFF15803D), Color(0xFFDCFCE7)), 'medium': ('متوسطة', _orange, Color(0xFFFEF3C7)), 'low': ('منخفضة', Color(0xFFB91C1C), Color(0xFFFEE2E2))}[r.confidence];
    return Scaffold(
      key: const Key('ai-result'),
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: byName ? 'نتيجة البحث بالاسم' : 'نتيجة المسح بالذكاء الصناعي', actions: headerTools(context), onClose: () => Navigator.pop(context)),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 14), children: [
            if (conf != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  decoration: BoxDecoration(color: conf.$3, borderRadius: BorderRadius.circular(8)),
                  child: Text('${byName ? 'ثقة النموذج بالتعرف' : 'دقة القراءة'}: ${conf.$1}', style: css(12.5, FontWeight.w800, conf.$2, 20)),
                ),
              ),
            if (widget.similar.isNotEmpty) _note('قد يكون هذا الصنف موجوداً لديك: ${widget.similar.take(3).map((p) => str(p['name'])).join(' ، ')}', const Color(0xFF92400E), const Color(0xFFFEF3C7)),
            if (byName) _note('هذه المعلومات من معرفة النموذج وليست من العبوة. تحقق من الشركة والتركيز والشكل من المنتج نفسه قبل الحفظ.', const Color(0xFF991B1B), const Color(0xFFFEE2E2)),
            _title(byName ? 'التعرف على الاسم' : 'مقروء من العبوة', byName ? 'lu_tag' : 'lu_file_text', wNavy),
            for (final x in rows)
              if (x.$4) _row(x),
            _title('مقترح من الذكاء الصناعي — راجعه جيداً', 'lu_sparkles', _orange),
            for (final x in rows)
              if (!x.$4) _row(x),
            if (r.notes.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text('ملاحظة: ${r.notes}', style: css(12.5, FontWeight.w400, wMute, 20))),
            Padding(padding: const EdgeInsets.only(top: 12), child: Text('راجع التركيز بدقة قبل الحفظ (مثل 5 mg أو 50 mg). لن يُحفظ شيء قبل أن تضغط «حفظ».', style: css(13.1, FontWeight.w700, const Color(0xFFB91C1C), 21))),
          ]),
        ),
        Container(
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: _line))),
          padding: EdgeInsets.fromLTRB(14, 10, 14, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            Expanded(child: webDialogButton('تعبئة المحدد', wPop, Colors.white, () => Navigator.pop(context, ticked), key: const Key('ai-apply'))),
            const SizedBox(width: 10),
            Expanded(child: webDialogButton('إلغاء', const Color(0xFFEEF2F7), const Color(0xFF475569), () => Navigator.pop(context), key: const Key('ai-cancel'))),
          ]),
        ),
      ]),
    );
  }
}
