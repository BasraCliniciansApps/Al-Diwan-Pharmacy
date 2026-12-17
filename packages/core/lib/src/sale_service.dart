import 'dart:convert';

import 'rest_client.dart';
import 'user_profile.dart';

/// نتيجة محاولة الإصدار.
enum SaleOutcome {
  /// كُتبت الفاتورة والخصم وسجل الحركة معاً.
  committed,

  /// العملية مسجّلة سابقاً (إعادة إرسال): لم يُخصم شيء إضافي.
  alreadyDone,
}

class SaleException implements Exception {
  SaleException(this.message, {this.permission = false, this.offline = false});
  final String message;
  final bool permission;
  final bool offline;
  @override
  String toString() => message;
}

/// كتابة الفاتورة والخصم من المخزون: عملية ذرّية واحدة (commit) فيها
/// فاتورة (create) + حركة المخزون (create) + زيادات نسبية على pharmacy_stock.
/// لا كميات مطلقة أبداً. مفتاح الحركة `<invoiceId>:sale` ثابت فلا يتكرر الخصم عند إعادة الإرسال.
class SaleService {
  SaleService(this.rest, this.user);
  final FirebaseRest rest;
  final UserProfile user;

  /// البائع العادي تسمح له القواعد بتغيير qty/loose فقط؛ المالك وstockEdit وinvList يكتبون الدفعات أيضاً.
  bool get privileged => user.isOwner || user.can('stockEdit') || user.can('invList');

  /// [issue] = ناتج `__m2Issue` (bill, entries). يبني كتابات commit واحدة.
  List<FsWrite> build(Map<String, dynamic> issue, {DateTime? now}) {
    final bill = Map<String, dynamic>.from(issue['bill'] as Map);
    final id = bill['id'] as String;
    final key = '$id:sale';
    final entries = [for (final e in issue['entries'] as List) e as Map<String, dynamic>];
    final ts = (now ?? DateTime.now()).toUtc().toIso8601String();

    final rec = Map<String, dynamic>.from(bill)
      ..['total'] = issue['total']
      ..['byUid'] = user.uid
      ..['by'] = user.displayName;
    final writes = <FsWrite>[FsWrite.create('pharmacy_invoices/$id', rec)];

    final chunks = (entries.length / 15).ceil();
    for (var c = 0; c < chunks; c++) {
      final slice = entries.sublist(c * 15, (c + 1) * 15 > entries.length ? entries.length : (c + 1) * 15);
      for (final e in slice) {
        final inc = <String, int>{
          if (((e['dq'] as num?) ?? 0) != 0) 'qty': (e['dq'] as num).toInt(),
          if (((e['dl'] as num?) ?? 0) != 0) 'loose': (e['dl'] as num).toInt(),
        };
        final set = <String, dynamic>{};
        if (privileged) {
          set['id'] = e['pid'];
          final bt = e['bt'];
          if (bt is Map) {
            set['bt'] = {
              for (final b in bt.entries)
                b.key: {
                  'q': (b.value as Map)['q'],
                  'l': (b.value as Map)['l'],
                  if (((b.value as Map)['d'] ?? 0) == 1) 'd': 1,
                  if ((((b.value as Map)['pr'] as num?) ?? 0) > 0) 'pr': (b.value as Map)['pr'],
                }
            };
            set['expiryDates'] = e['expiryDates'];
            set['expiryDate'] = e['expiryDate'] ?? '';
          }
        }
        if (inc.isEmpty && set.length <= 1) continue;
        writes.add(FsWrite.merge('pharmacy_stock/${e['pid']}', set: set, increments: inc, serverTime: const ['_su']));
      }
      writes.add(FsWrite.create('pharmacy_moves/$key${chunks > 1 ? '#$c' : ''}', {
        'key': key,
        'kind': 'sale',
        'inv': id,
        'no': bill['no'] ?? '',
        'by': user.displayName,
        'uid': user.uid,
        'ts': ts,
        'lines': [
          for (final e in slice)
            {'p': e['pid'], 'dq': e['dq'] ?? 0, 'dl': e['dl'] ?? 0, 'q': e['tq'] ?? 0, 'l': e['tl'] ?? 0}
        ],
      }));
    }
    return writes;
  }

  /// يصدر البيع. عند فشل الشبكة بعد الإرسال لا نعرف إن نجح: نتحقق من وجود سجل الحركة قبل أي إعادة.
  Future<SaleOutcome> issue(Map<String, dynamic> issue) async {
    final bill = issue['bill'] as Map;
    final id = bill['id'] as String;
    final writes = build(issue);
    if (writes.length > 450) throw SaleException('الفاتورة كبيرة جداً. قسّمها إلى فاتورتين.');
    try {
      await rest.commit(writes);
      return SaleOutcome.committed;
    } on FirestoreWriteError catch (e) {
      if (e.alreadyExists || e.permissionDenied) {
        if (await _moveExists('$id:sale')) return SaleOutcome.alreadyDone;
      }
      if (e.permissionDenied) throw SaleException('لا تملك صلاحية هذه العملية. راجع المدير لتفعيل صلاحية البيع.', permission: true);
      if (e.notFound) throw SaleException('مادة غير موجودة في مخزون السحابة. يجب أن يضيفها المدير أولاً.');
      throw SaleException('تعذّر حفظ الفاتورة: ${e.status} ${e.message}');
    } catch (e) {
      if (e is SaleException) rethrow;
      // انقطاع: قد تكون نجحت قبل انقطاع الرد
      try {
        if (await _moveExists('$id:sale')) return SaleOutcome.alreadyDone;
      } catch (_) {}
      throw SaleException('تعذّر الاتصال بالخادم. لم يُحفظ شيء، أعد المحاولة.', offline: true);
    }
  }

  /// إلغاء فاتورة: commit واحد = إرجاع الكميات (زيادات نسبية) + حركة `<id>:cancel` (create فقط) + وسم الفاتورة ملغاة.
  /// [cancelIssue] ناتج `__m2Cancel`. إن كانت الفاتورة ملغاة مسبقاً تُرجَع alreadyDone دون إرجاع مضاعف.
  Future<SaleOutcome> cancel(Map<String, dynamic> bill, Map<String, dynamic> cancelIssue, {DateTime? now}) async {
    final id = bill['id'] as String;
    final key = '$id:cancel';
    final entries = [for (final e in cancelIssue['entries'] as List) e as Map<String, dynamic>];
    final ts = (now ?? DateTime.now()).toUtc().toIso8601String();
    final writes = <FsWrite>[];
    for (var c = 0; c * 15 < entries.length || (c == 0 && entries.isEmpty); c++) {
      final slice = entries.sublist(c * 15, (c + 1) * 15 > entries.length ? entries.length : (c + 1) * 15);
      for (final e in slice) {
        writes.add(_stockWrite(e));
      }
      if (slice.isNotEmpty) {
        final chunks = (entries.length / 15).ceil();
        writes.add(FsWrite.create('pharmacy_moves/$key${chunks > 1 ? '#$c' : ''}', {
          'key': key, 'kind': 'cancel', 'inv': id, 'no': bill['no'] ?? '', 'by': user.displayName, 'uid': user.uid, 'ts': ts,
          'lines': [for (final e in slice) {'p': e['pid'], 'dq': e['dq'] ?? 0, 'dl': e['dl'] ?? 0, 'q': e['tq'] ?? 0, 'l': e['tl'] ?? 0}],
        }));
      }
      if (entries.isEmpty) break;
    }
    writes.add(FsWrite.merge('pharmacy_invoices/$id', set: {'cancelled': true, 'cancelledAt': _today(now)}));
    if (writes.length > 450) throw SaleException('الفاتورة كبيرة جداً للإلغاء دفعة واحدة.');
    try {
      await rest.commit(writes);
      return SaleOutcome.committed;
    } on FirestoreWriteError catch (e) {
      if ((e.alreadyExists || e.permissionDenied) && await _moveExists(key)) {
        // الكميات أُرجعت سابقاً: نكمل وسم الفاتورة فقط
        try {
          await rest.commit([FsWrite.merge('pharmacy_invoices/$id', set: {'cancelled': true, 'cancelledAt': _today(now)})]);
        } catch (_) {}
        return SaleOutcome.alreadyDone;
      }
      if (e.permissionDenied) throw SaleException('لا تملك صلاحية إلغاء هذه الفاتورة.', permission: true);
      if (e.notFound) throw SaleException('الفاتورة أو إحدى موادها غير موجودة في السحابة.');
      throw SaleException('تعذّر إلغاء الفاتورة: ${e.status} ${e.message}');
    } catch (e) {
      if (e is SaleException) rethrow;
      try {
        if (await _moveExists(key)) return SaleOutcome.alreadyDone;
      } catch (_) {}
      throw SaleException('تعذّر الاتصال بالخادم. لم يُلغَ شيء، أعد المحاولة.', offline: true);
    }
  }

  static String _today(DateTime? now) {
    final n = (now ?? DateTime.now()).toLocal();
    return '${n.year.toString().padLeft(4, '0')}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  FsWrite _stockWrite(Map<String, dynamic> e) {
    final inc = <String, int>{
      if (((e['dq'] as num?) ?? 0) != 0) 'qty': (e['dq'] as num).toInt(),
      if (((e['dl'] as num?) ?? 0) != 0) 'loose': (e['dl'] as num).toInt(),
    };
    final set = <String, dynamic>{};
    if (privileged) {
      set['id'] = e['pid'];
      final bt = e['bt'];
      if (bt is Map) {
        set['bt'] = {
          for (final b in bt.entries)
            b.key: {
              'q': (b.value as Map)['q'],
              'l': (b.value as Map)['l'],
              if (((b.value as Map)['d'] ?? 0) == 1) 'd': 1,
              if ((((b.value as Map)['pr'] as num?) ?? 0) > 0) 'pr': (b.value as Map)['pr'],
            }
        };
        set['expiryDates'] = e['expiryDates'];
        set['expiryDate'] = e['expiryDate'] ?? '';
      }
    }
    return FsWrite.merge('pharmacy_stock/${e['pid']}', set: set, increments: inc, serverTime: const ['_su']);
  }

  Future<bool> _moveExists(String key) async {
    if ((await rest.getDoc('pharmacy_moves/${Uri.encodeComponent(key)}')) != null) return true;
    return (await rest.getDoc('pharmacy_moves/${Uri.encodeComponent('$key#0')}')) != null;
  }
}

String billJson(Map<String, dynamic> bill) => jsonEncode(bill);
