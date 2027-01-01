// «تسديد» on purchase lists. Manager only, with the write switch on, online
// only, never sent again by itself. The phone remembers what it paid: if a
// payment later vanishes from its list (an old web copy saved over it) the
// manager is told; nothing is rewritten.
import 'dart:async';
import 'dart:convert';

import '../core/js.dart';
import '../core/list_pay.dart';
import '../core/purchases.dart';
import '../core/roles.dart';
import 'cloud_writer.dart';
import 'local_db.dart';
import 'pay_queue.dart';
import 'remote_source.dart';
import 'supplier_pay.dart' show PayCheck;

enum ListSent {
  saved,

  /// Nothing was sent (no connection).
  notSent,

  /// No connection: kept on the phone, sent by itself later.
  queued,

  /// Sent without an answer: kept, to be checked.
  unclear,

  /// Refused; nothing was written.
  denied,
  missing,
  cancelled,
  tooMuch,

  /// Over more lists than one payment may touch: nothing was sent.
  tooMany,
}

class ListPayments {
  ListPayments(
      {required this.db, required this.remote, required this.writer, required this.role, required this.enabled, required this.now, required this.onChanged, this.timeout = const Duration(seconds: 20)});
  final LocalDb db;
  final RemoteSource remote;
  final CloudWriter writer;
  final Role? Function() role;
  final bool Function() enabled;
  final DateTime Function() now;
  final void Function() onChanged;
  final Duration timeout;

  // both survive logout, as the outbox does
  static const _pendingKey = 'list_pay', _madeKey = 'list_pids';
  static const _lists = 'pharmacy_purchases', _ledger = 'pharmacy_ledger';

  /// The payment not yet confirmed (one at a time).
  Json? pending;
  bool missing = false, sending = false;

  /// Payments this phone made: pid, list, supplier, number, amount, when.
  List<Json> made = const [];

  late final PayQueue queue = PayQueue(db, 'list_pay_queue', onChanged: () => onChanged(), flush: flush);

  Future<void> load() async {
    await queue.load();
    final p = await db.getDevice(_pendingKey), m = await db.getDevice(_madeKey);
    pending = p == null || p.isEmpty ? null : (jsonDecode(p) as Map).cast<String, dynamic>();
    made = m == null || m.isEmpty ? const [] : [for (final x in jsonDecode(m) as List) (x as Map).cast<String, dynamic>()];
  }

  Future<void> _keep(Json? pay) async {
    await db.setDevice(_pendingKey, pay == null ? '' : jsonEncode(pay));
    pending = pay;
    missing = false;
    onChanged();
  }

  Future<void> _store(List<Json> list) async {
    await db.setDevice(_madeKey, jsonEncode(list));
    made = list;
    onChanged();
  }

  Future<void> _remember(Json pay) async {
    if (made.any((m) => m['pid'] == pay['pid'])) return;
    final ms = now().millisecondsSinceEpoch;
    await _store([
      ...made,
      for (final p in listPayParts(pay)) {'pid': pay['pid'], 'id': p['id'], 'no': p['no'], 'amount': p['amount'], 'supplier': pay['supplier'], 'at': pay['at'], 'ms': ms},
    ]);
  }

  /// Payments that a copy read AFTER they were made no longer holds.
  List<Json> lost(PurData data, DateTime? read) {
    if (read == null) return const [];
    return [
      for (final m in made)
        if (read.millisecondsSinceEpoch > intOf(m['ms']) && !hasPayment(data.list('${m['id']}'), m['pid'])) m
    ];
  }

  /// The manager has seen that warning.
  Future<void> forget(Json m) => _store([for (final x in made) if (x['pid'] != m['pid'] || x['id'] != m['id']) x]);

  String? get blocked {
    final r = role();
    if (r == null || !r.owner) return 'تسجيل التسديد للمدير فقط';
    if (!enabled()) return 'الكتابة متوقفة. فعّلها من الإعدادات.';
    return null;
  }

  Future<T> _net<T>(Future<T> f) => f.timeout(timeout, onTimeout: () => throw RemoteError('timeout'));

  Future<Map<String, Json?>> _read(Json pay) async => {for (final p in listPayParts(pay)) p['id'] as String: await _net(remote.getDoc(_lists, p['id'] as String))};

  /// Returns linked to each list, asked of the server just before writing.
  Future<Map<String, double>> _linked(Json pay) async => {
        for (final p in listPayParts(pay))
          p['id'] as String: (await _net(remote.fetchWhere(_ledger, 'listId', p['id'] as String)))
              .where((d) => d.data['kind'] == 'ret' && !truthy(d.data['del']))
              .fold(0.0, (s, d) => s + puNum(d.data['amount']))
      };

  static ListSent _sent(ListPayOutcome o) => switch (o) {
        ListPayOutcome.applied || ListPayOutcome.duplicate => ListSent.saved,
        ListPayOutcome.missing => ListSent.missing,
        ListPayOutcome.cancelled => ListSent.cancelled,
        ListPayOutcome.tooMuch => ListSent.tooMuch,
      };

  Future<ListSent> send(Json pay) async {
    if (pending != null) throw StateError('an unconfirmed payment comes first');
    final sent = await _send(pay);
    if (sent != ListSent.notSent || blocked != null) return sent;
    await queue.add(pay);
    return ListSent.queued;
  }

  /// Sends what waits, oldest first; stops at the first that cannot go. One the
  /// lists no longer take stays, with the reason, until the manager removes it.
  Future<void> flush() async {
    while (pending == null && !sending && blocked == null) {
      final pay = queue.next;
      if (pay == null) break;
      final sent = await _send(pay);
      if (sent == ListSent.notSent) break;
      final why = switch (sent) {
        ListSent.denied => 'رفض الخادم التسديد',
        ListSent.missing => 'القائمة لم تعد موجودة',
        ListSent.cancelled => 'القائمة ملغاة',
        ListSent.tooMuch => 'المتبقي تغيّر',
        ListSent.tooMany => 'المبلغ يشمل قوائم كثيرة',
        _ => null,
      };
      if (why != null) {
        await queue.refuse(pay, why);
      } else {
        await queue.remove(pay);
      }
    }
    queue.later();
  }

  /// The manager's decision: the same pid, so it cannot count twice.
  Future<ListSent> resend() async => pending == null ? ListSent.notSent : _send(pending!);

  Future<ListSent> _send(Json pay) async {
    final why = blocked;
    if (why != null) throw StateError(why);
    if (sending) throw StateError('already sending');
    // such a payment can never have been sent: a record of one is dropped
    if (listPayParts(pay).length > maxPayLists) {
      if (pending != null) await _keep(null);
      return ListSent.tooMany;
    }
    sending = true;
    try {
      final Map<String, double> linked;
      try {
        final docs = await _read(pay);
        linked = await _linked(pay);
        final before = listPayDecision(docs, pay, linked).outcome;
        if (before != ListPayOutcome.applied) {
          if (before == ListPayOutcome.duplicate) await _remember(pay);
          await _keep(null);
          return _sent(before);
        }
      } catch (e) {
        // nothing was sent yet
        return e is RemoteError && e.isPermission ? ListSent.denied : ListSent.notSent;
      }
      final r = role();
      if (r == null || !enabled()) return ListSent.notSent;
      await _keep(pay);
      try {
        final outcome = await _net(writer.commitListPay(r, pay, linked));
        final sent = _sent(outcome);
        if (sent == ListSent.saved) await _remember(pay);
        await _keep(null);
        return sent;
      } catch (e) {
        // whatever it was, it may have been written
        if (e is! RemoteError || !e.isPermission) return ListSent.unclear;
        await _keep(null);
        return ListSent.denied;
      }
    } finally {
      sending = false;
      onChanged();
    }
  }

  /// Reads the lists of the unconfirmed payment. Never sends.
  Future<PayCheck> check() async {
    final pay = pending;
    if (pay == null || sending || role()?.owner != true) return PayCheck.none;
    try {
      final docs = await _read(pay);
      if (!identical(pending, pay)) return PayCheck.none;
      if (docs.values.any((d) => hasPayment(d, pay['pid']))) {
        await _remember(pay);
        await _keep(null);
        return PayCheck.saved;
      }
      missing = true;
      onChanged();
      return PayCheck.missing;
    } catch (_) {
      return PayCheck.unknown;
    }
  }

  Future<void> discard() => _keep(null);
}
