import 'rest_client.dart';
import 'user_profile.dart';

enum PurchaseOutcome { committed, alreadyDone }

class PurchaseException implements Exception {
  PurchaseException(this.message, {this.permission = false, this.offline = false});
  final String message;
  final bool permission;
  final bool offline;
  @override
  String toString() => message;
}

/// كتابة الوارد (حفظ/تعديل/إلغاء/تسديد) على السحابة بما كانت الويب ستكتبه (ناتج `__m3Save`/`__m3Go`):
/// لكل شريحة (15 مادة) commit واحد = زيادات المخزون + أسعار/تكلفة المواد + حركة المخزون (create فقط، مفتاح ثابت)،
/// والشريحة الأولى تحمل سجل الوارد نفسه فلا يبقى مخزون بلا سجل. كل كتابة على مجموعات المزامنة بالفرق تُختم بـ `_u` و`_su`.
class PurchaseService {
  PurchaseService(this.rest, this.user);
  final FirebaseRest rest;
  final UserProfile user;

  bool get privileged => user.isOwner || user.can('stockEdit') || user.can('invList');
  bool get canPub => user.isOwner || user.can('stockEdit');

  Map<String, dynamic> _bt(Map bt) => {
        for (final b in bt.entries)
          '${b.key}': {
            'q': (b.value as Map)['q'],
            'l': (b.value as Map)['l'],
            if (((b.value as Map)['d'] ?? 0) == 1) 'd': 1,
            if ((((b.value as Map)['pr'] as num?) ?? 0) > 0) 'pr': (b.value as Map)['pr'],
          }
      };

  FsWrite _recordWrite(Map rec, Map? old, String ts) {
    final m = Map<String, dynamic>.from(rec)..['_u'] = ts;
    m.remove('_su');
    final del = <String>[];
    if (old != null) {
      for (final k in old.keys) {
        if (k is String && k != '_su' && k != '_u' && !m.containsKey(k)) del.add(k);
      }
    }
    return FsWrite.merge('pharmacy_purchases/${rec['id']}', set: m, deleteFields: del, serverTime: const ['_su'], mustExist: false);
  }

  FsWrite _ledgerWrite(Map ev, String ts) {
    final m = Map<String, dynamic>.from(ev)..['_u'] = ts;
    m.remove('_su');
    return FsWrite.merge('pharmacy_ledger/${ev['id']}', set: m, serverTime: const ['_su'], mustExist: false);
  }

  /// مستندات عامة تعيدها جسور المتابعات: set (دمج كامل بختم _u/_su) أو del. آخر عملية لكل مستند هي المعتمدة.
  List<FsWrite> _genericWrites(Map<String, dynamic> result, String ts) {
    final last = <String, Map>{};
    for (final d in (result['docs'] as List? ?? const [])) {
      d as Map;
      last['${d['coll']}/${d['id']}'] = d;
    }
    final out = <FsWrite>[];
    for (final e in last.entries) {
      final d = e.value;
      if (d['op'] == 'del') {
        out.add(FsWrite.remove(e.key));
      } else {
        final m = Map<String, dynamic>.from(d['data'] as Map)..['_u'] = ts;
        m.remove('_su');
        m.remove('sy');
        out.add(FsWrite.merge(e.key, set: m, deleteFields: [for (final k in (d['gone'] as List? ?? const [])) '$k'], serverTime: const ['_su'], mustExist: false));
      }
    }
    return out;
  }

  /// سجلات الوارد + أحداث السجلات (مردود/تسديد/وصل/إغلاق شهر) التي يعيدها الجسر.
  List<FsWrite> _docWrites(Map<String, dynamic> result, Map? oldRec, String ts) => [
        for (final r in (result['recs'] as List? ?? const [])) _recordWrite(r as Map<String, dynamic>, r['id'] == oldRec?['id'] ? oldRec : null, ts),
        for (final e in (result['evs'] as List? ?? const [])) _ledgerWrite(e as Map, ts),
        ..._genericWrites(result, ts),
      ];

  /// يبني شرائح الكتابة. [stockIds]: المواد التي لها مستند مخزون في السحابة (غيرها يُنشأ كاملاً كالويب).
  List<List<FsWrite>> build(Map<String, dynamic> result, {Map<String, dynamic>? oldRec, Set<String> stockIds = const {}, DateTime? now}) {
    final ts = (now ?? DateTime.now()).toUtc().toIso8601String();
    final entries = [for (final e in (result['entries'] as List? ?? const [])) e as Map<String, dynamic>];
    final op = result['op'] as Map?;
    final slices = <List<FsWrite>>[];
    final chunks = entries.isEmpty ? 0 : (entries.length / 15).ceil();
    for (var c = 0; c < chunks; c++) {
      final slice = entries.sublist(c * 15, (c + 1) * 15 > entries.length ? entries.length : (c + 1) * 15);
      final w = <FsWrite>[];
      for (final e in slice) {
        final pid = '${e['pid']}';
        final inc = <String, int>{
          if (((e['dq'] as num?) ?? 0) != 0) 'qty': (e['dq'] as num).toInt(),
          if (((e['dl'] as num?) ?? 0) != 0) 'loose': (e['dl'] as num).toInt(),
        };
        if (canPub) {
          final ps = e['pubSet'];
          final pd = [for (final k in (e['pubDel'] as List? ?? const [])) '$k'];
          if ((ps is Map && ps.isNotEmpty) || pd.isNotEmpty) {
            w.add(FsWrite.merge('pharmacy_products/$pid', set: ps is Map ? Map<String, dynamic>.from(ps) : const {}, deleteFields: pd, serverTime: const ['_su'], mustExist: false));
          }
        }
        if (!canPub && user.can('invList') && e['priceFields'] == true && e['pubSet'] is Map) {
          // موظف الجرد يعدّل حقول السعر وحدها كالويب
          const keys = ['inStock', 'price', 'pricing', 'markupPct', 'subPrice', 'subManual'];
          final ps = e['pubSet'] as Map;
          final set = <String, dynamic>{for (final k in keys) if (ps.containsKey(k)) k: ps[k]};
          if (set.isNotEmpty) w.add(FsWrite.merge('pharmacy_products/$pid', set: set, serverTime: const ['_su'], mustExist: false));
        }
        if (user.isOwner && e['cost'] is Map) {
          w.add(FsWrite.merge('pharmacy_cost/$pid', set: Map<String, dynamic>.from(e['cost'] as Map), serverTime: const ['_su'], mustExist: false));
        }
        if (privileged && !stockIds.contains(pid) && e['stock'] is Map) {
          w.add(FsWrite.merge('pharmacy_stock/$pid', set: Map<String, dynamic>.from(e['stock'] as Map), serverTime: const ['_su'], mustExist: false));
          continue;
        }
        final set = <String, dynamic>{};
        if (privileged) {
          set['id'] = e['pid'];
          if (e['btOut'] == true && e['bt'] is Map) {
            set['bt'] = _bt(e['bt'] as Map);
            set['expiryDates'] = e['expiryDates'];
            set['expiryDate'] = e['expiryDate'] ?? '';
          } else if (e['expChanged'] == true) {
            set['expiryDates'] = e['expiryDates'];
            set['expiryDate'] = e['expiryDate'] ?? '';
          }
        }
        final stockDel = <String>[];
        if (privileged) {
          // حقول عدّلها المستخدم صراحة (مجرودة، الحد الأدنى...) كما يكتبها الويب
          if (e['stockSet'] is Map) set.addAll(Map<String, dynamic>.from(e['stockSet'] as Map));
          for (final k in (e['stockDel'] as List? ?? const [])) {
            stockDel.add('$k');
          }
        }
        if (inc.isEmpty && set.length <= 1 && stockDel.isEmpty) continue;
        w.add(FsWrite.merge('pharmacy_stock/$pid', set: set, deleteFields: stockDel, increments: inc, serverTime: const ['_su'], mustExist: false));
      }
      if (c == 0) w.addAll(_docWrites(result, oldRec, ts));
      if (op != null && op['key'] != null) {
        w.add(FsWrite.create('pharmacy_moves/${op['key']}${chunks > 1 ? '#$c' : ''}', {
          'key': op['key'],
          'kind': op['kind'] ?? '',
          'inv': op['inv'] ?? '',
          'no': op['no'] ?? '',
          'by': user.displayName,
          'uid': user.uid,
          'ts': ts,
          'lines': [
            for (final e in slice)
              {'p': e['pid'], 'dq': e['dq'] ?? 0, 'dl': e['dl'] ?? 0, 'q': e['tq'] ?? 0, 'l': e['tl'] ?? 0, 'countedQty': e['tq'] ?? 0, 'systemQtyAtCount': ((e['tq'] as num?) ?? 0) - ((e['dq'] as num?) ?? 0)}
          ],
        }));
      }
      slices.add(w);
    }
    if (chunks == 0) {
      final d = _docWrites(result, oldRec, ts);
      if (d.isNotEmpty) slices.add(d);
    }
    return slices;
  }

  /// ينفّذ ناتج الجسر. يعيد alreadyDone إن كانت حركة المخزون مسجّلة سابقاً (إعادة إرسال) فلا يتضاعف الأثر.
  Future<PurchaseOutcome> apply(Map<String, dynamic> result, {Map<String, dynamic>? oldRec, Set<String> stockIds = const {}}) async {
    if (result['err'] != null && '${result['err']}'.isNotEmpty) throw PurchaseException('خطأ داخلي في الحساب: ${result['err']}');
    final slices = build(result, oldRec: oldRec, stockIds: stockIds);
    final op = result['op'] as Map?;
    final key = op?['key'] as String?;
    var done = 0;
    for (var i = 0; i < slices.length; i++) {
      final sliceKey = key == null ? null : '$key${slices.length > 1 ? '#$i' : ''}';
      try {
        await rest.commit(slices[i]);
        done++;
      } on FirestoreWriteError catch (e) {
        if ((e.alreadyExists || e.permissionDenied) && sliceKey != null && await _moveExists(sliceKey)) {
          // الشريحة مسجّلة سابقاً: أثر المخزون موجود. الشريحة الأولى تحمل السجل فنعيد كتابته وحده.
          if (i == 0) {
            final ts = DateTime.now().toUtc().toIso8601String();
            try {
              final d = _docWrites(result, oldRec, ts);
              if (d.isNotEmpty) await rest.commit(d);
            } catch (_) {}
          }
          continue;
        }
        if (e.permissionDenied) throw PurchaseException('لا تملك صلاحية هذه العملية. راجع المدير لتفعيل صلاحية الوارد.', permission: true);
        throw PurchaseException('تعذّر الحفظ: ${e.status} ${e.message}');
      } catch (e) {
        if (e is PurchaseException) rethrow;
        try {
          if (sliceKey != null && await _moveExists(sliceKey)) continue;
        } catch (_) {}
        throw PurchaseException('تعذّر الاتصال بالخادم. أعد المحاولة.', offline: true);
      }
    }
    final sup = result['sup'];
    if (sup is Map) {
      try {
        await rest.commit([FsWrite.create('pharmacy_suppliers/${sup['id']}', {...Map<String, dynamic>.from(sup), '_u': DateTime.now().toUtc().toIso8601String()}, serverTime: const ['_su'])]);
      } catch (_) {/* اسم المذخر يُنشأ بأي وارد لاحق */}
    }
    return done == 0 && slices.isNotEmpty ? PurchaseOutcome.alreadyDone : PurchaseOutcome.committed;
  }

  Future<bool> _moveExists(String key) async => (await rest.getDoc('pharmacy_moves/$key')) != null;
}
