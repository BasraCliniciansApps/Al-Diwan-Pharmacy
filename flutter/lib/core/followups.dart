// «المتابعات»'s rules (followups.js, fuloan.js): promises of medical reps, and
// «الاستبدال»: items given to a rep to be changed, or lent (the web's loans).
import 'js.dart';
import 'missed.dart';
import 'needs.dart' show daysAgo;
import 'roles.dart';

const fuPromiseStates = {'wait_pull': 'بانتظار السحب', 'wait_bonus': 'بانتظار البونص', 'received': 'تم الاستلام', 'failed': 'لم يُوفِ'};

List<Json> fuEvents(Json r) => r['events'] is List ? [for (final e in r['events'] as List) (e as Map).cast<String, dynamic>()] : const [];

bool fuAmountOnly(Json r) => intOf(r['qty']) == 0 && intOf(r['loose']) == 0;

/// What is still out after the returns and settlements.
({int qty, int loose}) fuRem(Json r) {
  var q = intOf(r['qty']), l = intOf(r['loose']);
  for (final e in fuEvents(r)) {
    q -= intOf(e['qty']);
    l -= intOf(e['loose']);
  }
  return (qty: q < 0 ? 0 : q, loose: l < 0 ? 0 : l);
}

String fuQtyWords(int q, int l) => [if (q > 0) '$q عبوة', if (l > 0) '$l جزء'].join(' + ');

/// fuLoanFinish: [r] with [events], closed when nothing is left.
Json fuFinish(Json r, List<Json> events, String today) {
  final out = {...r, 'events': events};
  final m = fuRem(out);
  final done = fuAmountOnly(out) ? events.isNotEmpty : (m.qty == 0 && m.loose == 0);
  out.remove('doneAt');
  out.remove('settle');
  if (!done) return out..['status'] = 'open';
  out['status'] = events.every((e) => e['kind'] == 'return') ? 'returned' : 'settled';
  out['doneAt'] = today;
  out['settle'] = [
    for (final e in events)
      if (e['kind'] != 'return') e['kind'] == 'cash' ? 'مبلغ ${fmtNum(num0(e['amount']))} د.ع' : 'مواد${str(e['puNo']).isEmpty ? '' : ' (فاتورة ${e['puNo']})'}'
  ].join(' + ');
  return out;
}

/// Given to a rep to be changed, not lent. A record of the web says neither:
/// there the person is someone else than the rep.
bool fuIsSwap(Json r) => str(r['kind']).isNotEmpty ? r['kind'] == 'swap' : str(r['person']).isNotEmpty && str(r['person']) == str(r['rep']);

const fuWhy = {'stopped': 'متوقفة', 'expiring': 'قريبة الانتهاء'};

String fuLoanState(Json r) {
  final swap = fuIsSwap(r);
  return switch (r['status']) {
    'open' => swap ? 'بانتظار البديل' : 'غير مُعادة',
    'returned' => swap ? 'أُرجعت المادة' : 'أُعيدت',
    _ => swap && fuEvents(r).isNotEmpty && fuEvents(r).every((e) => e['kind'] == 'items') ? 'تم الاستبدال' : 'سُوّيت',
  };
}

bool fuOpen(Json r) => r['type'] == 'promise' ? (r['status'] == 'wait_pull' || r['status'] == 'wait_bonus') : r['status'] == 'open';

/// Waiting for the bonus counts from the day it was pulled.
String fuSince(Json r) => r['type'] == 'promise' && r['status'] == 'wait_bonus' && str(r['pulledAt']).isNotEmpty ? str(r['pulledAt']) : str(r['date']);

bool fuLate(Json r, DateTime today, int days) => fuOpen(r) && daysAgo(fuSince(r), today) >= days;

/// Newest first, as the web keeps them.
List<Json> fuSorted(Iterable<Json> list) => list.toList()
  ..sort((a, b) {
    final d = str(b['date']).compareTo(str(a['date']));
    return d != 0 ? d : str(b['ts']).compareTo(str(a['ts']));
  });

typedef FuRep = ({String key, String name, String company, String phone, int n, int ok, int bad, int open, int late});

/// fuReps: how each rep kept their promises, the worst first.
List<FuRep> fuReps(List<Json> all, DateTime today, int days) {
  final m = <String, FuRep>{};
  for (final r in all) {
    if (r['type'] != 'promise' || str(r['rep']).isEmpty) continue;
    final k = missedNorm(str(r['rep']));
    final g = m[k] ?? (key: k, name: str(r['rep']), company: '', phone: '', n: 0, ok: 0, bad: 0, open: 0, late: 0);
    final got = r['status'] == 'received', failed = r['status'] == 'failed';
    m[k] = (
      key: k,
      name: g.name,
      company: g.company.isNotEmpty ? g.company : str(r['company']),
      phone: g.phone.isNotEmpty ? g.phone : str(r['phone']),
      n: g.n + 1,
      ok: g.ok + (got ? 1 : 0),
      bad: g.bad + (failed ? 1 : 0),
      open: g.open + (got || failed ? 0 : 1),
      late: g.late + (!got && !failed && fuLate(r, today, days) ? 1 : 0),
    );
  }
  return m.values.toList()
    ..sort((a, b) => b.bad != a.bad ? b.bad - a.bad : (b.late != a.late ? b.late - a.late : b.n - a.n));
}

const _texts = ['rep', 'company', 'phone', 'item', 'supplier', 'bonus', 'note', 'puId', 'puNo', 'puSup', 'puDate', 'person', 'settle'];

/// What may be written to pharmacy_followups from here: a whole promise, by the
/// manager or who holds «followups».
void checkFollowup(Role by, Json r) {
  Never no(String what) => throw ArgumentError('write refused: followup $what');
  if (!by.owner && !by.can('followups')) no('by this account');
  final id = r['id'];
  if (id is! String || !RegExp(r'^fu[a-z0-9]{6,24}$').hasMatch(id)) no('id');
  final type = r['type'];
  if (type != 'promise' && type != 'loan') no('type');
  if (type == 'promise' && !fuPromiseStates.containsKey(r['status'])) no('status');
  final date = r['date'];
  if (date is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) no('date');
  if (type == 'promise') {
    if (str(r['rep']).trim().isEmpty || str(r['item']).trim().isEmpty) no('rep or item');
  } else {
    if (!const {'open', 'returned', 'settled'}.contains(r['status'])) no('status');
    if (str(r['person']).trim().isEmpty) no('person');
    if (r['mode'] != 'item' && r['mode'] != 'amount') no('mode');
    for (final f in ['qty', 'loose', 'amount']) {
      final v = r[f] ?? 0;
      if (v is! num || !v.isFinite || v < 0) no(f);
    }
    if (r['events'] != null && r['events'] is! List) no('events');
  }
  for (final f in _texts) {
    final v = r[f];
    if (v != null && (v is! String || v.length > 500)) no(f);
  }
  if (r['upd'] is! String || r['_u'] != r['upd']) no('stamp');
}

void checkFollowupDelete(Role by, String id) {
  if ((!by.owner && !by.can('followups')) || !RegExp(r'^fu[a-z0-9]{6,24}$').hasMatch(id)) throw ArgumentError('write refused: followup delete');
}
