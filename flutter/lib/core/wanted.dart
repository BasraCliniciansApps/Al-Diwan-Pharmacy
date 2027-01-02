// «المطلوبة»'s rules (followups.js, the pharmacy_missed part): which requests are
// one item, how each item is judged, the doctors, and the 30-day trials.
import 'js.dart';
import 'missed.dart';
import 'roles.dart';

/// Another name typed for an item: [pid], or the [name] it stands for.
typedef WantedAlias = ({int? pid, String? name});

typedef WantedKey = ({String key, int? pid, String? name});

/// fmCanon. [byName]: the catalogue's names, normalised, to their ids.
WantedKey wantedCanon(Json r, Map<String, int> byName, Map<String, WantedAlias> aliases) {
  final pid = intOf(r['pid']);
  if (pid != 0) return (key: 'p$pid', pid: pid, name: null);
  final k = missedNorm(r['item']), al = aliases[k];
  if (al?.pid != null) return (key: 'p${al!.pid}', pid: al.pid, name: null);
  if (al?.name != null) return (key: 'n${missedNorm(al!.name)}', pid: null, name: al.name);
  final found = byName[k];
  if (found != null) return (key: 'p$found', pid: found, name: null);
  return (key: 'n$k', pid: null, name: null);
}

int wantedQty(Json r) {
  final q = intOf(r['qty']);
  return q < 1 ? 1 : q;
}

int _age(Json r, DateTime today) {
  final d = str(r['date']);
  final at = DateTime.tryParse(d.length > 10 ? d.substring(0, 10) : d);
  return at == null ? -1 : DateTime(today.year, today.month, today.day).difference(at).inDays;
}

enum Verdict { provide, watch, passing }

const verdictWords = {Verdict.provide: 'يستحق التوفير', Verdict.watch: 'راقب', Verdict.passing: 'عابر'};

class WantedGroup {
  WantedGroup(this.key, this.pid, this.name);
  final String key;
  final int? pid;
  String name;
  int n = 0, qty = 0, accepted = 0, rx = 0, recent = 0, older = 0;
  final days = <String>{}, customers = <String>{};
  final why = <String, int>{};
  final weeks = List<int>.filled(8, 0);
  final rows = <Json>[];
  num lost = 0;
  String last = '';
  Verdict verdict = Verdict.passing;
}

/// fmGroups over the last [period] days (0: all of them). [price]: an item's
/// selling price, for what was lost.
List<WantedGroup> wantedGroups(Iterable<Json> records, {required int period, required DateTime today, required Map<String, int> byName, required Map<String, WantedAlias> aliases, required num Function(int pid) price}) {
  final need = period == 0 || period >= 90 ? 4 : 3;
  final m = <String, WantedGroup>{};
  for (final r in records) {
    final a = _age(r, today);
    if (a < 0 || (period > 0 && a >= period)) continue;
    final c = wantedCanon(r, byName, aliases);
    final g = m.putIfAbsent(c.key, () => WantedGroup(c.key, c.pid, c.name ?? str(r['item'])));
    g.n++;
    g.qty += wantedQty(r);
    g.days.add(str(r['date']));
    if (str(r['customer']).isNotEmpty) g.customers.add(missedNorm(r['customer']));
    if (r['alt'] == 'accepted') g.accepted++;
    final why = str(r['reason']);
    if (why.isNotEmpty) g.why[why] = (g.why[why] ?? 0) + 1;
    if (truthy(r['rx'])) g.rx++;
    if (r['alt'] != 'accepted' && c.pid != null) g.lost += price(c.pid!) * wantedQty(r);
    if (str(r['date']).compareTo(g.last) > 0) g.last = str(r['date']);
    if (period > 0 && a < period / 2) {
      g.recent++;
    } else {
      g.older++;
    }
    final w = a ~/ 7;
    if (w < 8) g.weeks[7 - w]++;
    g.rows.add(r);
  }
  for (final g in m.values) {
    g.verdict = g.n >= 3 && g.days.length >= need && g.accepted / g.n <= .5 && (g.customers.isEmpty || g.customers.length >= 2)
        ? Verdict.provide
        : (g.n >= 2 ? Verdict.watch : Verdict.passing);
  }
  return m.values.toList()
    ..sort((a, b) {
      if (a.n != b.n) return b.n - a.n;
      if (a.days.length != b.days.length) return b.days.length - a.days.length;
      return b.last.compareTo(a.last);
    });
}

/// Customers with a phone: waiting ([open]) oldest first, or done newest first.
List<Json> wantedCalls(Iterable<Json> records, {required bool open}) => [
      for (final r in records)
        if (str(r['phone']).isNotEmpty && (open ? r['status'] == 'open' : r['status'] == 'called' || r['status'] == 'dropped')) r
    ]..sort((a, b) => open ? str(a['date']).compareTo(str(b['date'])) : str(b['date']).compareTo(str(a['date'])));

String _doctor(Json r) => str(r['dr']).replaceAll(RegExp(r'\s+'), ' ').trim();

/// fmDrNames: the doctors typed before, the most often first.
List<String> wantedDoctorNames(Iterable<Json> records) {
  final m = <String, Map<String, int>>{};
  for (final r in records) {
    final n = _doctor(r);
    if (n.isEmpty) continue;
    final names = m.putIfAbsent(missedNorm(n), () => {});
    names[n] = (names[n] ?? 0) + 1;
  }
  final all = m.values.toList()..sort((a, b) => b.values.fold(0, (x, y) => x + y) - a.values.fold(0, (x, y) => x + y));
  return [for (final names in all) (names.entries.toList()..sort((a, b) => b.value - a.value)).first.key];
}

typedef DoctorItem = ({String key, int? pid, String name, int n, int qty});
typedef DoctorGroup = ({String name, int n, int qty, String last, List<DoctorItem> items});

/// fmDrGroups.
List<DoctorGroup> wantedDoctors(Iterable<Json> records, {required int period, required DateTime today, required Map<String, int> byName, required Map<String, WantedAlias> aliases}) {
  final names = <String, String>{}, rows = <String, List<Json>>{};
  for (final r in records) {
    final nm = _doctor(r), a = _age(r, today);
    if (nm.isEmpty || a < 0 || (period > 0 && a >= period)) continue;
    final k = missedNorm(nm);
    names.putIfAbsent(k, () => nm);
    (rows[k] ??= []).add(r);
  }
  final out = <DoctorGroup>[];
  for (final e in rows.entries) {
    final items = <String, DoctorItem>{};
    var qty = 0, last = '';
    for (final r in e.value) {
      qty += wantedQty(r);
      if (str(r['date']).compareTo(last) > 0) last = str(r['date']);
      final c = wantedCanon(r, byName, aliases);
      final it = items[c.key];
      items[c.key] = (key: c.key, pid: c.pid, name: it?.name ?? c.name ?? str(r['item']), n: (it?.n ?? 0) + 1, qty: (it?.qty ?? 0) + wantedQty(r));
    }
    out.add((name: names[e.key]!, n: e.value.length, qty: qty, last: last, items: items.values.toList()..sort((a, b) => a.n != b.n ? b.n - a.n : b.qty - a.qty)));
  }
  return out..sort((a, b) => a.n != b.n ? b.n - a.n : b.last.compareTo(a.last));
}

/// spoMissCounts: how much of each item was asked for in the last 30 days.
Map<int, int> wantedCounts(Iterable<Json> records, DateTime today, Map<String, int> byName, Map<String, WantedAlias> aliases) {
  final m = <int, int>{};
  for (final r in records) {
    final a = _age(r, today);
    if (a < 0 || a > 30) continue;
    final pid = wantedCanon(r, byName, aliases).pid;
    if (pid != null) m[pid] = (m[pid] ?? 0) + wantedQty(r);
  }
  return m;
}

const _kept = {'id', 'type', 'pid', 'item', 'alt', 'reason', 'qty', 'rx', 'dr', 'customer', 'phone', 'status', 'date', 'ts', 'by', '_u', 'calledAt'};

/// A change of a request already sent: only the web's fields, by who follows up.
void checkWantedUpdate(Role by, Json r) {
  final ok = !by.provisional &&
      (by.owner || by.can('followups')) &&
      r.keys.toSet().difference(_kept).isEmpty &&
      r['id'] is String &&
      RegExp(r'^fm[0-9a-z]{4,24}$').hasMatch(r['id'] as String) &&
      r['type'] == 'miss' &&
      r['item'] is String &&
      (r['item'] as String).isNotEmpty &&
      (r['item'] as String).length <= 300 &&
      const {'', 'open', 'called', 'dropped', null}.contains(r['status']) &&
      r['_u'] is String;
  if (!ok) throw ArgumentError('write refused: missed request change');
}

void checkWantedDelete(Role by, String id) {
  if (by.provisional || !(by.owner || by.can('followups')) || !RegExp(r'^fm[0-9a-z]{4,24}$').hasMatch(id)) throw ArgumentError('write refused: missed request deletion');
}
