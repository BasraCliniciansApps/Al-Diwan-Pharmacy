// «المذاخر» (admin.html #puPane-sup): the suppliers' cards and one item's
// purchase prices. Adding and editing through purchase_sup_form.dart;
// «تحديث المواد»: a list of the changes first, written after «تحديث».
import 'package:flutter/material.dart';

import '../../core/backfill.dart';
import '../../core/js.dart';
import '../../core/ledger.dart' show arCompare;
import '../../core/purchases.dart';
import '../../core/suppliers.dart';
import '../app_state.dart';
import '../list_edits.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/overlays.dart';
import '../web/tools.dart' show headerTools;
import 'purchase_entry.dart' show pickRow;
import 'purchase_log.dart' show dmy;
import 'purchase_return_new.dart' show bidiDir;
import 'purchase_sup_form.dart';

const _navy = wNavy, _mute = wMute, _line = wSoftLine, _ink = Color(0xFF111111);

class PurchaseSuppliers extends StatefulWidget {
  const PurchaseSuppliers({super.key});
  @override
  State<PurchaseSuppliers> createState() => _PurchaseSuppliersState();
}

class _PurchaseSuppliersState extends State<PurchaseSuppliers> {
  final _find = TextEditingController();
  String? _picked;

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  /// puEditSupplier; '' for a new one.
  Future<void> _edit(String name) async {
    final s = AppScope.of(context);
    final d = s.purchases.data!;
    final blocked = s.listEditBlocked;
    if (blocked != null) {
      webAlert(context, blocked);
      return;
    }
    final rec = supplierRecord(d, name);
    final old = name.isEmpty ? '' : rec.name;
    final id = rec.id.isNotEmpty ? rec.id : s.newSupplierId();
    const offline = 'تعذّرت قراءة السجلات من الخادم. تحقّق من الاتصال وأعد المحاولة.';
    const changed = 'تغيّر المذخر من جهاز آخر. أغلق النافذة وافتحه من جديد.';
    final asked = await Navigator.push<String>(
      context,
      PageRouteBuilder<String>(
        pageBuilder: (c, _, _) => SupplierForm(
          record: rec,
          isNew: name.isEmpty,
          refuse: (n) => supplierNameRefused(s.purchases.data ?? d, old, n, id: id),
          save: (x) => s.busy(() async {
            if (!await s.freshPurchases()) return offline;
            final now = s.purchases.data!;
            if (name.isNotEmpty && supplierRecord(now, old) != rec) return changed;
            return supplierNameRefused(now, old, x.name, id: id) ?? await s.supplierSave((id: id, name: x.name, phone: x.phone, closed: x.closed), old: old, listIds: supplierListIds(now, old));
          }),
          actions: headerTools(c),
        ),
      ),
    );
    if (asked == 'delete' && mounted) await _close(s, (id: id, name: rec.name, phone: rec.phone, closed: rec.closed), rec, supplierUses(s.purchases.data ?? d, old));
  }

  /// puDeleteSupplier: from here it only closes, the record as saved.
  Future<void> _close(AppState s, Supplier r, Supplier was, int uses) async {
    final why = uses > 0 ? 'له $uses سجل (وارد/مردود/تسديد)، لذلك لا يُحذف حتى لا يضيع تاريخه وحساباته.' : 'لا توجد له أي سجلات، ولا يُحذف من التطبيق.';
    final said = await webSheet(context,
        kind: SheetKind.question,
        title: 'إغلاق المذخر «${r.name}»؟',
        body: Text('$why\nسيُغلق: يختفي من اقتراحات الوارد الجديد ويبقى في السجلات.', style: css(14, FontWeight.w400, wSub, 24)),
        confirm: 'إغلاق المذخر',
        cancel: 'إلغاء');
    if (said != 'ok' || !mounted) return;
    final failed = await s.busy(() async {
      if (!await s.freshPurchases()) return 'تعذّرت قراءة السجلات من الخادم. تحقّق من الاتصال وأعد المحاولة.';
      if (supplierRecord(s.purchases.data!, was.name) != was) return 'تغيّر المذخر من جهاز آخر. أعد المحاولة.';
      return s.supplierSave((id: r.id, name: r.name, phone: r.phone, closed: true), old: was.name);
    });
    if (failed != null && mounted) await webAlert(context, failed);
  }

  /// puBackfill. The expiry window is the web's default, 12 months.
  Future<void> _backfill() async {
    final s = AppScope.of(context);
    final blocked = s.listEditBlocked;
    if (blocked != null) return webAlert(context, blocked);
    const offline = 'تعذّرت قراءة السجلات من الخادم. تحقّق من الاتصال وأعد المحاولة.';
    if (!await s.busy(s.freshPurchases)) {
      if (mounted) await webAlert(context, offline);
      return;
    }
    if (!mounted) return;
    List<Backfill> read() => backfillPlan(s.purchases.data!, s.products, today: s.today);
    String told(List<Backfill> l) => [for (final b in l) '${b.pid} ${b.last} ${b.cost} ${b.expiries}'].join('\n');
    final plan = read();
    if (plan.isEmpty) return webAlert(context, 'كل المواد محدّثة', text: 'لا يوجد ما يحتاج تحديثاً من سجل الوارد.', info: true);
    final small = css(12.48, FontWeight.w600, _mute, 21.22);
    final said = await webSheet(context,
        kind: SheetKind.question,
        title: 'تحديث ${plan.length} مادة من سجل الوارد؟',
        body: ConstrainedBox(
          key: const Key('sp-bf-list'),
          constraints: const BoxConstraints(maxHeight: 240),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final b in plan.take(40))
                Text.rich(TextSpan(children: [
                  const TextSpan(text: '• '),
                  TextSpan(text: '\u2066${b.name}\u2069', style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: ': ${b.changes.join('، ')}'),
                ]), style: css(13.6, FontWeight.w400, wSub, 25.2)),
              if (plan.length > 40) Text('...', style: small),
              Text('النفاذ: تُضاف فقط التواريخ غير المنتهية من وارد آخر 12 شهراً (يمكن تغييرها من الإعدادات). الكميات لا تتغير.', style: small),
            ]),
          ),
        ),
        confirm: 'تحديث',
        cancel: 'إلغاء');
    if (said != 'ok' || !mounted) return;
    var done = 0;
    final failed = await s.busy(() async {
      // what was listed must still be what the lists say
      if (!await s.freshPurchases()) return offline;
      if (told(read()) != told(plan)) return 'تغيّرت سجلات الوارد. اضغط الزر من جديد لعرض القائمة.';
      return s.backfillSave(plan, done: (n) => done = n);
    });
    if (!mounted) return;
    if (failed != null) return webAlert(context, failed, text: done > 0 ? 'حُدّثت $done من ${plan.length} مادة. أعد الضغط لإكمال الباقي.' : null);
    webToast(context, 'حُدّثت ${plan.length} مادة');
  }

  Widget _button(String key, Widget child, VoidCallback onTap, {double? width}) => Box(key: Key(key), width: width, height: 48, color: Colors.white, radius: 12, border: _line, onTap: onTap, child: child);

  Widget _label(String text) => Text(text, style: css(13.6, FontWeight.w800, _navy, 20.4));

  Widget _card(({String name, String phone, bool closed, int lists, double net, double owed}) c) {
    Widget tag(String text, Color bg, Color fg) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
          child: Text(text, style: css(12, FontWeight.w800, fg, 18)),
        );
    return Opacity(
      // .is-closed
      opacity: c.closed ? .6 : 1,
      child: Container(
        key: Key('sp-card-${puKey(c.name)}'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: const [BoxShadow(color: Color(0x140F1C38), blurRadius: 3, offset: Offset(0, 1))]),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(c.name, style: css(14.72, FontWeight.w700, _ink, 22.08)),
                if (c.closed) tag('مغلق', const Color(0xFFEEF2F8), wSec),
                if (c.owed > 0) tag('مستحق ${fmtNum(c.owed)}', const Color(0xFFFFEDD5), const Color(0xFFC2410C)),
              ]),
              const SizedBox(height: 6),
              Text('${c.phone.isEmpty ? '' : '${c.phone} • '}${c.lists} فاتورة • إجمالي التعامل ${fmtNum(c.net)} د.ع', style: css(12, FontWeight.w400, _mute, 18)),
            ]),
          ),
          const SizedBox(width: 8),
          _button('sp-edit-${puKey(c.name)}', _label('تعديل'), () => _edit(c.name), width: 67.83),
        ]),
      ),
    );
  }

  /// puCmpInput: the six best items for the words typed, the archived too.
  Widget _results(AppState s) {
    final found = s.search(_find.text, archived: true).take(6).toList();
    return Container(
      constraints: const BoxConstraints(maxHeight: 280),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _line), boxShadow: const [BoxShadow(color: Color(0x330F1C38), blurRadius: 28, offset: Offset(0, 10))]),
      child: Material(
        type: MaterialType.transparency,
        child: found.isEmpty
            ? Padding(padding: const EdgeInsets.all(14), child: Text('لا توجد نتائج', textAlign: TextAlign.center, style: css(13.6, FontWeight.w700, _mute, 20.4)))
            : ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
                for (final p in found)
                  pickRow(s, p, 'sp-found-${jsStr(p['id'])}', '', () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    setState(() {
                      _picked = jsStr(p['id']);
                      _find.text = str(p['name']);
                    });
                  }),
              ]),
      ),
    );
  }

  /// puCmpShow.
  List<Widget> _prices(AppState s, PurData d, String pid) {
    final p = s.products.where((x) => jsStr(x['id']) == pid).firstOrNull;
    if (p == null) return const [];
    final rows = purchasePrices(d, pid);
    if (rows.isEmpty) {
      return [Padding(padding: const EdgeInsets.all(20), child: Text('لا توجد مشتريات مسجّلة لهذا الدواء بعد.', key: const Key('sp-noprices'), textAlign: TextAlign.center, style: css(14.4, FontWeight.w700, _mute, 21.6)))];
    }
    Widget cell(Widget child, {bool head = false}) => Container(
          height: head ? 27 : 33,
          padding: const EdgeInsets.symmetric(horizontal: 3),
          alignment: head ? Alignment.center : AlignmentDirectional.centerStart,
          child: child,
        );
    Widget th(String t) => cell(Text(t, maxLines: 1, style: css(12, FontWeight.w700, Colors.white, 18)), head: true);
    Widget td(String t, [FontWeight w = FontWeight.w400]) => cell(FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1, style: css(16, w, wText, 24))));
    // the cost only to the manager
    final cost = s.isOwner ? puNum(p['costPrice']) : 0;
    return [
      Table(
        key: const Key('sp-prices'),
        columnWidths: const {0: FlexColumnWidth(118.6), 1: FlexColumnWidth(54.9), 2: FlexColumnWidth(86.3), 3: FlexColumnWidth(79.1)},
        border: TableBorder.all(color: const Color(0xFF94A3B8)),
        children: [
          TableRow(decoration: const BoxDecoration(color: _navy), children: [th('المذخر'), th('آخر سعر'), th('تاريخه'), th('مرات الشراء')]),
          for (final (i, r) in rows.indexed)
            TableRow(decoration: BoxDecoration(color: i == 0 ? const Color(0xFFECFDF5) : Colors.white), children: [
              cell(Row(children: [
                // ✅ the cheapest
                if (i == 0) ...[const WebIc('lu_circle_check', size: 19.2, color: wText), const SizedBox(width: 5.8)],
                Flexible(child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(16, FontWeight.w400, wText, 24))),
              ])),
              td(fmtNum(r.cost), FontWeight.w700),
              td(dmy(r.date)),
              td('${r.times}'),
            ]),
        ],
      ),
      Text('سعر البيع الحالي: ${fmtNum(p['price'])} د.ع${cost > 0 ? ' • سعر الشراء المسجّل: ${fmtNum(cost)}' : ''}', style: css(12.16, FontWeight.w400, _mute, 18.23)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = s.purchases.data!;
    final cards = supplierCards(d, d.names.values.toList()..sort(arCompare));
    final typing = _find.text.trim().isNotEmpty && _picked == null;
    OutlineInputBorder border(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: 1.5));
    return ListView(
      key: const Key('sp-list'),
      padding: EdgeInsets.fromLTRB(10, 10, 10, 55.9 + MediaQuery.paddingOf(context).bottom),
      children: [
        _button('sp-add', Row(mainAxisAlignment: MainAxisAlignment.center, children: [const WebIc('lu_plus', size: 14, color: _navy), const SizedBox(width: 6), _label('إضافة مذخر')]), () => _edit('')),
        const SizedBox(height: 10),
        _button('sp-backfill', Row(mainAxisAlignment: MainAxisAlignment.center, children: [const WebIc('lu_refresh_cw', size: 16.3), const SizedBox(width: 6), _label('تحديث المواد من سجل الوارد')]), _backfill),
        const SizedBox(height: 10),
        for (final c in cards) _card(c),
        if (cards.isEmpty) Padding(padding: const EdgeInsets.all(30), child: Text('لا توجد مذاخر بعد — تُضاف تلقائياً عند أول وارد.', key: const Key('sp-none'), textAlign: TextAlign.center, style: css(16, FontWeight.w700, _mute, 24))),
        const SizedBox(height: 18),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(children: [const WebIc('lu_search', size: 17.3), const SizedBox(width: 6), Text('مقارنة أسعار الشراء لدواء', style: css(14.4, FontWeight.w700, _navy, 21.61))]),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 48,
          child: TextField(
            key: const Key('sp-find'),
            controller: _find,
            textDirection: bidiDir(_find.text),
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.center,
            style: css(16, FontWeight.w400, _ink),
            onChanged: (_) => setState(() => _picked = null),
            decoration: InputDecoration(
              hintText: 'اكتب اسم الدواء...',
              hintStyle: css(16, FontWeight.w400, const Color(0xFF757575)),
              filled: true,
              fillColor: Colors.white,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              enabledBorder: border(_line),
              focusedBorder: border(_navy),
            ),
          ),
        ),
        // .bill-results: 48 px under the input's top, and the panel's gap
        if (typing) ...[const SizedBox(height: 10), _results(s)],
        if (_picked != null) ...[const SizedBox(height: 16), ..._prices(s, d, _picked!)],
      ],
    );
  }
}
