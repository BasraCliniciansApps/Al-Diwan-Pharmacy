// «لم تجد المادة؟» (followups.js fmQuick): one document per request in
// pharmacy_missed.
import 'js.dart';
import 'roles.dart';

/// followups.js fuNormQ.
String missedNorm(Object? s) => (s == null ? '' : '$s')
    .toLowerCase()
    .replaceAll(RegExp('[\u064B-\u065F\u0640]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .trim();

Set<String> _tri(String s) {
  final t = ' ${missedNorm(s).replaceAll(RegExp(r'\s+'), ' ')} ';
  return {for (var i = 0; i + 3 <= t.length; i++) t.substring(i, i + 3)};
}

/// fmSim: how alike two names are, 0 to 1.
double missedSim(String a, String b) {
  final x = missedNorm(a).replaceAll(RegExp(r'\s+'), ' '), y = missedNorm(b).replaceAll(RegExp(r'\s+'), ' ');
  if (x.isEmpty || y.isEmpty) return 0;
  if (x == y) return 1;
  final sh = x.length < y.length ? x : y, lo = x.length < y.length ? y : x;
  if (sh.length >= 4 && lo.contains(sh)) return .8;
  final p = _tri(a), q = _tri(b);
  final i = p.where(q.contains).length, u = p.length + q.length - i;
  return u == 0 ? i.toDouble() : i / u;
}

const missedAlt = {'none': 'غادر دون شراء', 'accepted': 'قبل بديلاً', 'other': 'اشترى من مكان آخر'};
const missedWhy = {'out': 'نافدة من المخزن', 'never': 'لا نوفرها أصلاً', 'price': 'السعر', 'brand': 'ماركة محددة'};

const _fields = {'id', 'type', 'pid', 'item', 'alt', 'reason', 'qty', 'rx', 'dr', 'customer', 'phone', 'status', 'date', 'ts', 'by', '_u'};

/// The record as the web builds it. [id] is made once, so sending it again
/// cannot create a second request.
Json buildMissed({required String id, required int? pid, required String item, required String alt, required String reason, required int qty, required bool rx, required String doctor, required String customer, required String phone, required String date, required DateTime now, required String by}) {
  final tel = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  final dr = doctor.replaceAll(RegExp(r'\s+'), ' ').trim();
  final ts = '${now.toUtc().toIso8601String().substring(0, 23)}Z';
  return {
    'id': id,
    'type': 'miss',
    'pid': pid,
    'item': item.trim(),
    'alt': alt,
    'reason': reason,
    'qty': qty < 1 ? 1 : qty,
    'rx': rx,
    'dr': dr.length > 60 ? dr.substring(0, 60) : dr,
    'customer': customer.trim(),
    'phone': tel,
    'status': tel.isEmpty ? '' : 'open',
    'date': date,
    'ts': ts,
    'by': by,
    '_u': ts,
  };
}

/// What may be written to pharmacy_missed: a whole record of this shape, by
/// someone signed in as the manager or staff.
void checkMissed(Role by, Json r) {
  final ok = !by.provisional &&
      r.keys.toSet().difference(_fields).isEmpty &&
      r.length == _fields.length &&
      r['id'] is String &&
      RegExp(r'^fm[0-9a-z]{8,20}$').hasMatch(r['id'] as String) &&
      r['type'] == 'miss' &&
      r['item'] is String &&
      (r['item'] as String).isNotEmpty &&
      missedAlt.containsKey(r['alt']) &&
      (r['reason'] == '' || missedWhy.containsKey(r['reason'])) &&
      r['qty'] is int &&
      r['date'] is String &&
      RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(r['date'] as String);
  if (!ok) throw ArgumentError('write refused: missed request');
}
