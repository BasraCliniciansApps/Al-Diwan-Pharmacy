import 'dart:async';
import 'dart:convert';

import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'pos_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../print/print_service.dart';
import '../print/win_printer.dart';
import '../providers.dart';
import '../ui_bits.dart';

String _n(num v) => fmtNum(v, frac: v == v.roundToDouble() ? 0 : 2);
num _num(dynamic v) => v is num ? v : num.tryParse('$v') ?? 0;
String _ts(Map<String, dynamic> b) {
  final v = b['issuedTs'] ?? b['issuedAt'] ?? b['date'] ?? '';
  return v is DateTime ? v.toUtc().toIso8601String() : '$v';
}

/// الفواتير الصادرة: قائمة وبحث وتفاصيل وإعادة طباعة وإلغاء (يُرجع الكميات للمخزن بحركة `<id>:cancel`).
class BillsPage extends ConsumerStatefulWidget {
  const BillsPage({super.key});
  @override
  ConsumerState<BillsPage> createState() => _BillsPageState();
}

class _BillsPageState extends ConsumerState<BillsPage> {
  List<Map<String, dynamic>> _all = const [];
  bool _loading = false;
  String? _error;
  final _q = TextEditingController();
  String? _sel;
  bool _showCancelled = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Directionality(textDirection: TextDirection.rtl, child: Text(m)), duration: const Duration(milliseconds: 2200), behavior: SnackBarBehavior.floating, width: 420));
  }

  Future<void> _load() async {
    final user = ref.read(sessionProvider).value;
    if (user == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await DiwanBusy.instance.run(() async {
        // المالك: أحدث 300 بالتاريخ. غيره: فواتيره فقط (تفرضه القواعد) دون فهرس مركّب.
        final docs = user.isOwner || user.can('ownInv') == false && user.can('sell')
            ? await ref.read(restProvider).queryDocs('pharmacy_invoices', orderByDesc: 'date', limit: 300)
            : await ref.read(restProvider).queryDocs('pharmacy_invoices', whereField: 'byUid', whereEq: user.uid, limit: 300);
        docs.sort((a, b) => _ts(b).compareTo(_ts(a)));
        if (user.isOwner) await _stampMissing(docs);
        _all = docs;
      });
    } catch (e) {
      _error = 'تعذّر تحميل الفواتير. تحقق من الاتصال بالإنترنت وأعد المحاولة.';
    }
    if (mounted) setState(() => _loading = false);
  }

  /// فواتير بلا ختم المزامنة _su (كتبها إصدار قديم من البرنامج) لا تلتقطها الأجهزة الأخرى: نختمها كما تفعل شبكة الأمان في الويب.
  Future<void> _stampMissing(List<Map<String, dynamic>> docs) async {
    final miss = [for (final d in docs) if (d['_su'] == null) d['_id'] as String].take(20).toList();
    if (miss.isEmpty) return;
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      await ref.read(restProvider).commit([for (final id in miss) FsWrite.merge('pharmacy_invoices/$id', set: {'_u': now}, serverTime: const ['_su'])]);
      _toast('حُدّثت ${miss.length} فاتورة لتظهر حالتها على الأجهزة الأخرى');
    } catch (_) {/* غير حرج */}
  }

  List<Map<String, dynamic>> get _rows {
    final t = _q.text.trim().toLowerCase();
    return [
      for (final b in _all)
        if ((_showCancelled || b['cancelled'] != true) &&
            (t.isEmpty ||
                '${b['no']}'.toLowerCase().contains(t) ||
                '${b['customer'] ?? ''}'.toLowerCase().contains(t) ||
                '${b['date'] ?? ''}'.contains(t) ||
                ((b['items'] as List?) ?? const []).any((i) => '${(i as Map)['name']}'.toLowerCase().contains(t))))
          b
    ];
  }

  Map<String, dynamic>? get _current {
    for (final b in _all) {
      if (b['id'] == _sel) return b;
    }
    return null;
  }

  Future<void> _reprint(Map<String, dynamic> b, {bool pdf = false, bool preview = false}) async {
    final st = ref.read(catalogProvider).value;
    if (st == null) return;
    final s = await PrintSettings.load();
    if (preview) s.preview = true;
    if (!mounted) return;
    try {
      final data = await receiptData(st.engine, ref.read(dbProvider), _plain(b));
      if (!mounted) return;
      final msg = await outputInvoice(context, data, s, forcePdf: pdf);
      if (msg != null) _toast(msg);
    } on PrinterError catch (e) {
      if (mounted) await showDiwanConfirm(context, title: 'تعذّرت الطباعة', message: e.message, confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
    }
  }

  /// يحوّل قيم Firestore (تواريخ...) إلى JSON صالح للمحرك.
  Map<String, dynamic> _plain(Map<String, dynamic> b) => jsonDecode(jsonEncode(b, toEncodable: (o) => o is DateTime ? o.toUtc().toIso8601String() : '$o')) as Map<String, dynamic>;

  Future<void> _cancel(Map<String, dynamic> b) async {
    final user = ref.read(sessionProvider).value;
    final st = ref.read(catalogProvider).value;
    if (user == null || st == null) return;
    if (!user.isOwner && !(user.can('cancelOwn') && b['byUid'] == user.uid)) {
      await showDiwanConfirm(context, title: 'لا يمكن إلغاء هذه الفاتورة', message: user.can('cancelOwn') ? 'هذه الفاتورة أصدرها مستخدم آخر. يلغيها صاحبها أو المدير.' : 'لا تملك صلاحية إلغاء الفواتير.', confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
      return;
    }
    final ok = await showDiwanConfirm(context,
        title: 'إلغاء الفاتورة ${b['no']}؟',
        message: b['deducted'] == true ? 'ستُرجَع الكميات المخصومة إلى المخزن.' : 'لم تُخصم كميات بهذه الفاتورة.',
        confirmLabel: 'إلغاء الفاتورة',
        cancelLabel: 'تراجع',
        danger: true);
    if (!ok || !mounted) return;
    try {
      await DiwanBusy.instance.run(() async {
        // نقرأ الفاتورة الحالية من السحابة (قد تكون أُلغيت من جهاز آخر)
        final fresh = await ref.read(restProvider).getDoc('pharmacy_invoices/${b['id']}');
        if (fresh == null) throw SaleException('الفاتورة غير موجودة في السحابة.');
        if (fresh['cancelled'] == true) {
          _toast('الفاتورة ملغاة مسبقاً ولم تُرجَع كمياتها مرة ثانية');
          _patch(fresh);
          return;
        }
        // المخزون المحلي يجب أن يكون محدّثاً قبل حساب الإرجاع
        await ref.read(catalogProvider.notifier).sync();
        final cur = ref.read(catalogProvider).value ?? st;
        final plain = _plain(fresh);
        final cj = jsonDecode(cur.engine.m2CancelJson(jsonEncode(plain))) as Map<String, dynamic>;
        final out = await SaleService(ref.read(restProvider), user).cancel(plain, cj);
        _toast(out == SaleOutcome.alreadyDone ? 'الكميات أُرجعت سابقاً؛ وُسمت الفاتورة ملغاة' : 'أُلغيت الفاتورة ${b['no']} وأُرجعت كمياتها');
        _patch({...fresh, 'cancelled': true});
      });
      await ref.read(catalogProvider.notifier).reload(); // المحرك طُبّقت عليه الكميات محلياً: أعده لحالة القاعدة ثم زامن
      unawaited(ref.read(catalogProvider.notifier).sync());
    } on SaleException catch (e) {
      await ref.read(catalogProvider.notifier).reload();
      if (mounted) await showDiwanConfirm(context, title: 'لم تُلغَ الفاتورة', message: e.message, confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
    }
  }

  bool _mine(Map<String, dynamic> b) => b['byUid'] == ref.read(sessionProvider).value?.uid;

  /// فتح الفاتورة للتعديل في شاشة البيع (المدير: كل الفواتير، غيره: فواتيره فقط).
  Future<void> _edit(Map<String, dynamic> b) async {
    final user = ref.read(sessionProvider).value;
    if (user == null) return;
    if (!user.isOwner && !_mine(b)) {
      await showDiwanConfirm(context, title: 'لا يمكن تعديل هذه الفاتورة', message: 'هذه الفاتورة أصدرها مستخدم آخر. يعدّلها صاحبها أو المدير.', confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
      return;
    }
    ref.read(posProvider.notifier).loadForEdit(_plain(b));
    if (mounted) context.go('/pos');
  }

  /// حذف نهائي لفاتورة ملغاة فقط؛ لا يمس المخزن (أُرجع عند الإلغاء).
  Future<void> _delete(Map<String, dynamic> b) async {
    final user = ref.read(sessionProvider).value;
    if (user == null) return;
    if (!user.isOwner && !(user.can('deleteOwn') && _mine(b))) {
      await showDiwanConfirm(context, title: 'لا يمكن حذف هذه الفاتورة', message: user.can('deleteOwn') ? 'هذه الفاتورة أصدرها مستخدم آخر.' : 'لا تملك صلاحية حذف الفواتير. راجع المدير.', confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
      return;
    }
    if (b['cancelled'] != true) {
      await showDiwanConfirm(context, title: 'الحذف النهائي للفواتير الملغاة فقط', message: 'ألغِ الفاتورة أولاً ثم احذفها.', confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
      return;
    }
    final ok = await showDiwanConfirm(context,
        title: 'حذف الفاتورة ${b['no'] ?? ''} نهائياً؟',
        message: 'ستُحذف من السحابة ولا يمكن استرجاعها (تُحفظ نسخة في سلة المحذوفات للمدير).\nلا يتأثر المخزن ولا حسابات المبيعات (فهي ملغاة أصلاً).',
        confirmLabel: 'حذف نهائياً',
        cancelLabel: 'تراجع',
        danger: true);
    if (!ok || !mounted) return;
    try {
      await DiwanBusy.instance.run(() => SaleService(ref.read(restProvider), user).deleteCancelled(_plain(b)));
      setState(() {
        _all = [for (final x in _all) if (x['id'] != b['id']) x];
        _sel = null;
      });
      _toast('حُذفت الفاتورة نهائياً');
    } on SaleException catch (e) {
      if (mounted) await showDiwanConfirm(context, title: 'تعذّر الحذف', message: e.message, confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
    }
  }

  void _patch(Map<String, dynamic> b) {
    setState(() => _all = [for (final x in _all) x['id'] == b['id'] ? b : x]);
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final cur = _current;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.f5): _load},
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(flex: 10, child: _details(cur)),
          const SizedBox(width: 14),
          Expanded(flex: 11, child: _list(rows)),
        ]),
      ),
    );
  }

  Widget _list(List<Map<String, dynamic>> rows) {
    return DCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: _q,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'بحث برقم الفاتورة أو التاريخ أو اسم مادة', prefixIcon: Icon(LucideIcons.search, size: 18), isDense: true),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(tooltip: 'تحديث (F5)', onPressed: _loading ? null : _load, icon: const Icon(LucideIcons.refreshCw, size: 18)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Switch(value: _showCancelled, onChanged: (v) => setState(() => _showCancelled = v), activeThumbColor: DiwanColors.gold),
          const Text('إظهار الملغاة', style: TextStyle(fontSize: 12)),
          const Spacer(),
          Text('${rows.length} فاتورة', style: TextStyle(fontSize: 12, color: context.cTextSub)),
        ]),
        const SizedBox(height: 6),
        Expanded(
          child: _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: DiwanColors.danger)))
              : rows.isEmpty
                  ? Center(child: Text(_loading ? 'جارٍ التحميل...' : 'لا توجد فواتير', style: TextStyle(color: context.cTextSub)))
                  : ListView.separated(
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, i) => _row(rows[i]),
                    ),
        ),
      ]),
    );
  }

  Widget _row(Map<String, dynamic> b) {
    final sel = b['id'] == _sel;
    final cancelled = b['cancelled'] == true;
    final total = _num(b['total'] ?? b['net'] ?? 0);
    final rem = _num(b['remaining'] ?? 0);
    return Material(
      color: sel ? DiwanColors.gold.withValues(alpha: .12) : context.cSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: sel ? DiwanColors.gold : context.cBorder)),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _sel = b['id'] as String?),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text('${b['no'] ?? b['id']}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, decoration: cancelled ? TextDecoration.lineThrough : null)))),
                Text('${b['date'] ?? ''}  ·  ${((b['items'] as List?) ?? const []).length} مادة${b['by'] != null ? '  ·  ${b['by']}' : ''}', style: TextStyle(fontSize: 11, color: context.cTextSub)),
              ]),
            ),
            if (cancelled) const Padding(padding: EdgeInsetsDirectional.only(end: 8), child: Text('ملغاة', style: TextStyle(fontSize: 11, color: DiwanColors.danger, fontWeight: FontWeight.w700))),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${_n(total)} د.ع', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: cancelled ? context.cTextSub : context.cText)),
              if (rem > 0 && !cancelled) Text('متبقٍ ${_n(rem)}', style: const TextStyle(fontSize: 11, color: DiwanColors.danger)),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _details(Map<String, dynamic>? b) {
    if (b == null) {
      return DCard(child: Center(child: Text('اختر فاتورة لعرض تفاصيلها', style: TextStyle(color: context.cTextSub))));
    }
    final items = [for (final i in (b['items'] as List? ?? const [])) i as Map];
    final cancelled = b['cancelled'] == true;
    final total = _num(b['total'] ?? b['net'] ?? 0);
    Widget kv(String k, String v, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [Text(k, style: TextStyle(fontSize: 13, color: context.cTextSub)), const Spacer(), Text(v, style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w600))]),
        );
    return DCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Directionality(textDirection: TextDirection.ltr, child: Text('${b['no'] ?? b['id']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
          const SizedBox(width: 8),
          if (cancelled) const Text('ملغاة', style: TextStyle(color: DiwanColors.danger, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 4),
        Text('${b['date'] ?? ''}${b['by'] != null ? '  ·  ${b['by']}' : ''}', style: TextStyle(fontSize: 12, color: context.cTextSub)),
        const Divider(height: 22),
        Expanded(
          child: ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => Divider(height: 12, color: context.cBorder),
            itemBuilder: (_, i) {
              final it = items[i];
              final q = _num(it['qty'] ?? 0), p = _num(it['price'] ?? 0);
              final part = it['unit'] == 'part';
              return Row(children: [
                Expanded(child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text('${it['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))))),
                const SizedBox(width: 10),
                Text('${_n(q)}${part ? ' جزء' : ''} × ${_n(p)}', style: TextStyle(fontSize: 12, color: context.cTextSub)),
                const SizedBox(width: 10),
                SizedBox(width: 84, child: Text(_n(q * p), textAlign: TextAlign.end, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800))),
              ]);
            },
          ),
        ),
        const Divider(height: 22),
        if (_num(b['discount'] ?? 0) > 0) kv('الخصم', _n(_num(b['discount']))),
        kv('المبلغ الكلي', '${_n(total)} د.ع', bold: true),
        if (_num(b['paid'] ?? 0) > 0) kv('المدفوع', _n(_num(b['paid']))),
        if (_num(b['remaining'] ?? 0) > 0) kv('المتبقي (آجل)', _n(_num(b['remaining']))),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(onPressed: () => _reprint(b), icon: const Icon(LucideIcons.printer, size: 16), label: const Text('إعادة طباعة')),
          OutlinedButton.icon(onPressed: () => _reprint(b, preview: true), icon: const Icon(LucideIcons.eye, size: 16), label: const Text('معاينة')),
          OutlinedButton.icon(onPressed: () => _reprint(b, pdf: true), icon: const Icon(LucideIcons.fileText, size: 16), label: const Text('PDF')),
          if (!cancelled) OutlinedButton.icon(onPressed: () => _edit(b), icon: const Icon(LucideIcons.pencil, size: 16), label: const Text('تعديل')),
          if (!cancelled)
            OutlinedButton.icon(
              onPressed: () => _cancel(b),
              style: OutlinedButton.styleFrom(foregroundColor: DiwanColors.danger),
              icon: const Icon(LucideIcons.ban, size: 16),
              label: const Text('إلغاء الفاتورة'),
            ),
          if (cancelled)
            OutlinedButton.icon(
              onPressed: () => _delete(b),
              style: OutlinedButton.styleFrom(foregroundColor: DiwanColors.danger),
              icon: const Icon(LucideIcons.trash2, size: 16),
              label: const Text('حذف نهائي'),
            ),
        ]),
      ]),
    );
  }
}
