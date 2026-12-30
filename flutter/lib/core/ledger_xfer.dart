// «المناقلة بين الصيدليات» (ledger3.js): the pharmacies, the transfers sent
// and received, the payments between them, and the net by period and pharmacy.
import 'js.dart';
import 'ledger.dart';
import 'ledger_pay.dart' show PayRange;
import 'purchases.dart';

List<Json> _kind(PurData d, String kind) => [for (final e in d.ledger) if (e['kind'] == kind && !truthy(e['del'])) e];

/// lgPharmacies: the pharmacies added, then the names of transfers and
/// payments not among them; by name.
List<String> xferPharmacies(PurData d) {
  final m = <String, String>{};
  for (final e in _kind(d, 'pharm')) {
    m[puKey(e['name'])] = str(e['name']);
  }
  for (final e in [..._kind(d, 'xfer'), ..._kind(d, 'xpay')]) {
    final n = str(e['pharmacy']);
    if (n.isNotEmpty && !m.containsKey(puKey(n))) m[puKey(n)] = n;
  }
  final out = m.values.toList();
  final at = List.generate(out.length, (i) => i)
    ..sort((a, b) {
      final c = arCompare(out[a], out[b]);
      return c != 0 ? c : a - b;
    });
  return [for (final i in at) out[i]];
}

/// lgXferData: the transfers and payments of the range (of [ph] when given),
/// what was sent, received, paid either way, the net (for us when above 0),
/// and all of them by their place, then date and entry.
typedef XferData = ({List<Json> all, double out, double inn, double recv, double paid, double bal});

XferData xferData(PurData d, PayRange rg, {String ph = ''}) {
  bool inR(Json e) {
    final m = lgMonthOfDate(e['date']);
    return m.compareTo(rg.from) >= 0 && m.compareTo(rg.to) <= 0;
  }

  bool okP(Json e) => ph.isEmpty || puKey(e['pharmacy']) == puKey(ph);
  final xs = [for (final e in _kind(d, 'xfer')) if (inR(e) && okP(e)) e];
  final ps = [for (final e in _kind(d, 'xpay')) if (inR(e) && okP(e)) e];
  double t(List<Json> arr, bool Function(Json) f) => arr.where(f).fold(0.0, (s, e) => s + puNum(e['amount']));
  final out = t(xs, (e) => e['dir'] == 'out'), inn = t(xs, (e) => e['dir'] == 'in'), recv = t(ps, (e) => e['dir'] == 'recv'), paid = t(ps, (e) => e['dir'] == 'paid');
  final all = stableSorted([...xs, ...ps], (a, b) {
    final o = lgOrdCmp('xfer', a, b);
    if (o != 0) return o;
    final c = str(a['date']).compareTo(str(b['date']));
    return c != 0 ? c : str(a['createdTs']).compareTo(str(b['createdTs']));
  });
  return (all: all, out: out, inn: inn, recv: recv, paid: paid, bal: out - inn - recv + paid);
}

/// lgXLabel: a payment received or paid; a transfer sent or received, and how.
String xferLabel(Json e) {
  if (e['kind'] == 'xpay') return e['dir'] == 'recv' ? 'دفعة مستلمة' : 'دفعة مدفوعة';
  final mode = const {'credit': ' (بالآجل)', 'consign': ' (على التصريف)', 'cash': ' (نقداً)'}[e['mode']] ?? '';
  return '${e['dir'] == 'out' ? 'إرسال' : 'استلام'}$mode';
}

/// «نوع المناقلة» and «الاتجاه» of the transfer form, «نوع الحركة» of a payment.
const xferDirs = [('out', 'إرسال إلى الصيدلية'), ('in', 'استلام من الصيدلية')];
const xferModes = [('credit', 'بالآجل'), ('consign', 'على التصريف'), ('cash', 'نقداً')];
const xpayDirs = [('recv', 'استلمتُ منهم مبلغاً'), ('paid', 'دفعتُ لهم مبلغاً')];

/// lgAddPharmacy: a new pharmacy (the name typed, kept as typed).
List<Map<String, dynamic>> Function(Map<String, Json?>) planPharmAdd(String id, String name, {required String now}) => (docs) {
      if (docs[ledgerPath(id)] != null) throw StateError('taken');
      return [
        {'m': 'set', 'path': ledgerPath(id), 'data': {'id': id, 'kind': 'pharm', 'name': name, 'createdTs': now, 'upd': now, '_u': now}},
      ];
    };

/// lgXpayForm: a new payment between the pharmacies.
List<Map<String, dynamic>> Function(Map<String, Json?>) planXpayNew(String id, Json fields, {required String now}) => (docs) {
      if (docs[ledgerPath(id)] != null) throw StateError('taken');
      return [
        {'m': 'set', 'path': ledgerPath(id), 'data': {'id': id, 'kind': 'xpay', ...fields, 'createdTs': now, 'upd': now, '_u': now}},
      ];
    };
