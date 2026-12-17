import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:diwan_core/diwan_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

/// مسودة فاتورة البيع الحالية (تبقى عند التنقل بين الشاشات).
class PosState {
  const PosState({
    this.items = const [],
    this.discount = '',
    this.credit = false,
    this.paid = '',
    this.customer = '',
    this.notes = '',
    this.pendingId,
    this.ev,
    this.busy = false,
    this.lastNo,
    this.lastBill,
    this.editBase,
  });

  final List<Map<String, dynamic>> items;
  final String discount;
  final bool credit;
  final String paid;
  final String customer, notes;

  /// معرّف الفاتورة بعد أول محاولة إصدار: يبقى ثابتاً عند إعادة المحاولة فلا يتكرر الخصم.
  final String? pendingId;

  /// ناتج `__m2Eval` (مجاميع، حدود الخصم، الخطة).
  final Map<String, dynamic>? ev;
  final bool busy;
  final String? lastNo;

  /// آخر فاتورة صدرت (سجلها الكامل) لإعادة الطباعة.
  final Map<String, dynamic>? lastBill;

  /// الفاتورة الصادرة قيد التعديل (null = فاتورة جديدة).
  final Map<String, dynamic>? editBase;

  Map<String, dynamic> get totals => (ev?['totals'] as Map?)?.cast<String, dynamic>() ?? const {};
  num get sub => (totals['sub'] as num?) ?? 0;
  num get disc => (totals['disc'] as num?) ?? 0;
  num get total => (totals['total'] as num?) ?? 0;
  Map<String, dynamic> get limits => (ev?['limits'] as Map?)?.cast<String, dynamic>() ?? const {};
  num get allow => (limits['allow'] as num?) ?? 0;
  List<Map<String, dynamic>> get plan => [for (final p in (ev?['plan'] as List? ?? const [])) (p as Map).cast<String, dynamic>()];

  PosState copyWith({
    List<Map<String, dynamic>>? items,
    String? discount,
    bool? credit,
    String? paid,
    String? customer,
    String? notes,
    Object? pendingId = _keep,
    Map<String, dynamic>? ev,
    bool? busy,
    String? lastNo,
    Map<String, dynamic>? lastBill,
    Object? editBase = _keep,
  }) =>
      PosState(
        items: items ?? this.items,
        discount: discount ?? this.discount,
        credit: credit ?? this.credit,
        paid: paid ?? this.paid,
        customer: customer ?? this.customer,
        notes: notes ?? this.notes,
        pendingId: identical(pendingId, _keep) ? this.pendingId : pendingId as String?,
        ev: ev ?? this.ev,
        busy: busy ?? this.busy,
        lastNo: lastNo ?? this.lastNo,
        lastBill: lastBill ?? this.lastBill,
        editBase: identical(editBase, _keep) ? this.editBase : editBase as Map<String, dynamic>?,
      );
  static const _keep = Object();
}

String todayIso() {
  final n = DateTime.now();
  return '${n.year.toString().padLeft(4, '0')}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

class PosController extends Notifier<PosState> {
  @override
  PosState build() => const PosState();

  CatalogEngine? get _eng => ref.read(catalogProvider).value?.engine;

  /// الفاتورة كما يقرؤها منطق الويب (bill).
  Map<String, dynamic> billMap({String? id, String? no, bool? credit}) {
    final s = state;
    final cr = credit ?? s.credit;
    final base = s.editBase;
    return {
      ...?base,
      'id': id ?? s.pendingId ?? '',
      'no': no ?? '',
      'to': '',
      'date': base?['date'] ?? todayIso(),
      'items': s.items,
      'discount': s.discount,
      'paid': cr ? s.paid : '',
      'customer': s.customer,
      'doctor': '',
      'notes': s.notes,
      'issued': base != null,
      'cancelled': false,
      'deduct': true,
      'dateAuto': true,
    };
  }

  void _set(PosState n) {
    state = n;
    _recompute();
    _save();
  }

  /// المسودة تُحفظ محلياً عند كل تغيير (وتشمل معرّف المحاولة ليبقى إعادة الإصدار بعد انقطاع آمناً).
  void _save() {
    final s = state;
    if (s.editBase != null) return; // لا تُحفظ مسودة أثناء تعديل فاتورة صادرة
    final db = ref.read(dbProvider);
    final v = s.items.isEmpty ? '' : jsonEncode({'items': s.items, 'discount': s.discount, 'credit': s.credit, 'paid': s.paid, 'customer': s.customer, 'notes': s.notes, 'pendingId': s.pendingId});
    unawaited(db.setKv('posDraft', v));
  }

  /// يفتح فاتورة صادرة للتعديل في شاشة البيع.
  void loadForEdit(Map<String, dynamic> bill) {
    final paid = '${bill['paid'] ?? ''}';
    state = PosState(
      items: [for (final i in (bill['items'] as List)) Map<String, dynamic>.from(jsonDecode(jsonEncode(i)) as Map)],
      discount: '${bill['discount'] ?? ''}',
      credit: paid.isNotEmpty,
      paid: paid,
      customer: '${bill['customer'] ?? ''}',
      notes: '${bill['notes'] ?? ''}',
      pendingId: bill['id'] as String?,
      editBase: bill,
      lastBill: state.lastBill,
    );
    _recompute();
  }

  /// ينهي وضع التعديل ويعيد المسودة المحفوظة (إن وُجدت).
  Future<void> endEdit({String? lastNo, Map<String, dynamic>? lastBill}) async {
    state = PosState(lastNo: lastNo ?? state.lastNo, lastBill: lastBill ?? state.lastBill);
    _recompute();
    await restoreDraft();
  }

  /// استرجاع مسودة محفوظة (عند فتح شاشة البيع والفاتورة فارغة).
  Future<void> restoreDraft() async {
    if (state.items.isNotEmpty || state.editBase != null) return;
    final raw = await ref.read(dbProvider).getKv('posDraft');
    if (raw == null || raw.isEmpty || state.items.isNotEmpty) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      state = state.copyWith(
        items: [for (final i in m['items'] as List) (i as Map).cast<String, dynamic>()],
        discount: '${m['discount'] ?? ''}',
        credit: m['credit'] == true,
        paid: '${m['paid'] ?? ''}',
        customer: '${m['customer'] ?? ''}',
        notes: '${m['notes'] ?? ''}',
        pendingId: m['pendingId'] as String?,
      );
      _recompute();
    } catch (_) {/* مسودة تالفة: تُهمل */}
  }

  void _recompute() {
    final e = _eng;
    if (e == null) return;
    state = state.copyWith(ev: jsonDecode(e.m2EvalJson(jsonEncode(billMap()))) as Map<String, dynamic>);
  }

  void refresh() => _recompute();

  /// إضافة مادة (أو زيادة سطرها إن وُجد بنفس الوحدة ودون دفعة محددة).
  void add(int pid, {String? unit}) {
    final e = _eng;
    if (e == null) return;
    final u = unit ?? e.m2DefUnit(pid);
    final items = [for (final it in state.items) Map<String, dynamic>.from(it)];
    final i = items.indexWhere((it) => it['pid'] == pid && (it['unit'] ?? 'pack') == u && it['exp'] == null);
    if (i >= 0) {
      items[i]['qty'] = ((items[i]['qty'] as num?) ?? 0) + 1;
    } else {
      final raw = e.m2ItemJson(pid, u);
      if (raw == 'null') return;
      items.add(jsonDecode(raw) as Map<String, dynamic>);
    }
    _set(state.copyWith(items: items));
  }

  void step(int i, num d) {
    final items = [for (final it in state.items) Map<String, dynamic>.from(it)];
    final q = ((items[i]['qty'] as num?) ?? 0) + d;
    if (q <= 0) {
      return;
    }
    items[i]['qty'] = q;
    _set(state.copyWith(items: items));
  }

  void setQty(int i, num q) {
    if (q <= 0) return;
    final items = [for (final it in state.items) Map<String, dynamic>.from(it)];
    items[i]['qty'] = q;
    _set(state.copyWith(items: items));
  }

  void setPrice(int i, num p) {
    final items = [for (final it in state.items) Map<String, dynamic>.from(it)];
    items[i]['price'] = p;
    _set(state.copyWith(items: items));
  }

  void setUnit(int i, String unit) {
    final e = _eng;
    if (e == null) return;
    final cur = state.items[i];
    final raw = e.m2ItemJson((cur['pid'] as num).toInt(), unit);
    if (raw == 'null') return;
    final n = jsonDecode(raw) as Map<String, dynamic>..['qty'] = cur['qty'];
    final items = [for (final it in state.items) Map<String, dynamic>.from(it)];
    items[i] = n;
    _set(state.copyWith(items: items));
  }

  /// اختيار دفعة محددة (تاريخ النفاذ وسعرها الخاص إن وُجد) أو التلقائي (قيمة null).
  void setBatch(int i, {String? exp, num? pr}) {
    final items = [for (final it in state.items) Map<String, dynamic>.from(it)];
    if (exp == null) {
      items[i].remove('exp');
      items[i].remove('bpr');
    } else {
      items[i]['exp'] = exp;
      if (pr != null && pr > 0) {
        items[i]['bpr'] = pr;
      } else {
        items[i].remove('bpr');
      }
    }
    _set(state.copyWith(items: items));
  }

  void remove(int i) {
    final items = [for (final it in state.items) Map<String, dynamic>.from(it)]..removeAt(i);
    _set(state.copyWith(items: items));
  }

  void setDiscount(String d) => _set(state.copyWith(discount: d));
  void setCredit(bool on, String paid) => _set(state.copyWith(credit: on, paid: on ? paid : ''));
  void setNotes(String n, String c) => state = state.copyWith(notes: n, customer: c);
  void setBusy(bool b) => state = state.copyWith(busy: b);

  void clear({String? lastNo, Map<String, dynamic>? lastBill}) {
    state = PosState(lastNo: lastNo ?? state.lastNo, lastBill: lastBill ?? state.lastBill);
    _recompute();
    _save();
  }

  /// المعرّف الثابت لمحاولات إصدار هذه الفاتورة.
  String ensureId() {
    final id = state.pendingId ?? '${DateTime.now().millisecondsSinceEpoch}${_rand()}';
    state = state.copyWith(pendingId: id);
    _save();
    return id;
  }

  static String _rand() {
    const a = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final r = Random.secure();
    return String.fromCharCodes(List.generate(4, (_) => a.codeUnitAt(r.nextInt(a.length))));
  }
}

final posProvider = NotifierProvider<PosController, PosState>(PosController.new);
