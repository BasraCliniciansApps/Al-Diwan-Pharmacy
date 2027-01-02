// A typed count or price reaching the stock (web count.js cnApplyRow). One change
// of an item at a time goes to the outbox, so the rest waits in CountStore.
import 'dart:convert';

import '../core/count_list.dart';
import '../core/js.dart';
import '../core/pricing.dart';
import '../core/stock.dart';
import '../data/count_lists.dart';
import 'app_state.dart';
import 'selling.dart';
import 'stock_changes.dart';

final _running = Expando<bool>();

extension CountApply on AppState {
  /// After a merge: every count list that named [from] names [to].
  Future<void> repointCounts(int from, int to) async {
    await counts.dropApplyItem(from);
    if (!(isOwner || can('invList'))) return;
    for (final l in counts.overlay((await cachedCounts(db)).lists)) {
      final copy = (jsonDecode(jsonEncode(l)) as Map).cast<String, dynamic>();
      if (!countRepoint(copy, from, to)) continue;
      copy['upd'] = DateTime.now().toUtc().toIso8601String();
      await counts.put(copy);
    }
  }

  /// Applies what can be applied now; returns why one was refused.
  Future<String?> applyCounts() async {
    if (_running[this] == true || !canEditStock || !ready) return null;
    _running[this] = true;
    String? why;
    try {
      // the list's own switch, as it is now: off means the stock is not touched
      final off = {for (final l in counts.overlay((await cachedCounts(db)).lists)) if (l['apply'] == false) l['id']};
      for (final e in [...counts.toApply]) {
        if (e['uid'] != role?.uid) continue;
        if (off.contains(e['list'])) {
          await counts.applied(e);
          continue;
        }
        final pid = intOf(e['pid']);
        if (stockBlock(pid) != null) continue;
        final p = product('$pid');
        if (p == null) {
          await counts.applied(e);
          continue;
        }
        try {
          if (!await _applyOne(e, p, pid)) continue;
        } on Refused catch (x) {
          why = x.message;
        }
        await counts.applied(e);
      }
    } finally {
      _running[this] = false;
    }
    return why;
  }

  /// False: one part of it went, the rest stays for the next turn.
  Future<bool> _applyOne(Json e, Json p, int pid) async {
    final part = e['unit'] == 'part', retail = hasRetail(p), value = countNum(e['value']);
    if (part && !retail) return true;
    if (e['what'] == 'price') {
      if (value <= 0 || value == countNum(part ? subPriceOf(p) : p['price'])) return true;
      await saveStock(pid: pid, type: 'form', body: {'edit': part ? {'part': value} : {'price': value, if (isOwner) 'mode': 'free'}});
      return true;
    }
    final n = value.floor();
    if (part && n >= subCountOf(p)) throw StockRefused('عدد الأجزاء يجب أن يكون أقل من ${subCountOf(p)}');
    final d = n - countStock(p, e['unit']);
    if (d != 0) {
      await saveStock(pid: pid, type: 'quick', body: {'dq': part ? 0 : d, 'dl': part ? d : 0, 'win': true});
    } else if (p['counted'] != true) {
      await saveStock(pid: pid, type: 'form', body: {'edit': {'counted': true}});
    }
    return true;
  }
}
