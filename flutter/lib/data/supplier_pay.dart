// Sending one «مسدَّد للمذاخر» record. Manager only, with the write switch on,
// online only, and NEVER sent again by itself: an unanswered send is kept on
// the phone and only read back until the manager decides.
import 'dart:async';
import 'dart:convert';

import '../core/js.dart';
import '../core/roles.dart';
import 'cloud_writer.dart';
import 'local_db.dart';
import 'remote_source.dart';

enum PaySent {
  /// On the server, once.
  saved,

  /// Nothing was sent (no connection): nothing to remember.
  notSent,

  /// Sent without an answer: kept, to be checked.
  unclear,

  /// The server refused it.
  denied,
}

/// What the check of an unclear record found. [missing]: not on the server.
enum PayCheck { none, saved, missing, unknown }

class SupplierPayments {
  SupplierPayments({required this.db, required this.remote, required this.writer, required this.role, required this.enabled, required this.onChanged, this.timeout = const Duration(seconds: 20)});
  final LocalDb db;
  final RemoteSource remote;
  final CloudWriter writer;
  final Role? Function() role;

  /// The write switch.
  final bool Function() enabled;
  final void Function() onChanged;
  final Duration timeout;

  /// Survives logout like the outbox: forgetting it invites a second entry.
  static const _key = 'supplier_pay';
  static const _path = 'pharmacy_ledger';

  /// The record not yet confirmed (one at a time).
  Json? pending;

  /// The last check saw the server without it.
  bool missing = false;
  bool sending = false;

  Future<void> load() async {
    final v = await db.getDevice(_key);
    pending = v == null || v.isEmpty ? null : (jsonDecode(v) as Map).cast<String, dynamic>();
  }

  Future<void> _keep(Json? pay) async {
    await db.setDevice(_key, pay == null ? '' : jsonEncode(pay));
    pending = pay;
    missing = false;
    onChanged();
  }

  /// Null, or why a payment cannot be recorded now.
  String? get blocked {
    final r = role();
    if (r == null || !r.owner) return 'تسجيل التسديد للمدير فقط';
    if (!enabled()) return 'الكتابة متوقفة. فعّلها من الإعدادات.';
    return null;
  }

  Future<Json?> _read(String id) => remote.getDoc(_path, id).timeout(timeout, onTimeout: () => throw RemoteError('timeout'));

  /// A new record. Refused while another is unconfirmed.
  Future<PaySent> send(Json pay) async {
    if (pending != null) throw StateError('an unconfirmed payment comes first');
    return _send(pay);
  }

  /// The manager's own decision to send the unconfirmed record again: the same
  /// id, so it cannot be there twice.
  Future<PaySent> resend() async => pending == null ? PaySent.notSent : _send(pending!);

  Future<PaySent> _send(Json pay) async {
    final why = blocked;
    if (why != null) throw StateError(why);
    if (sending) throw StateError('already sending');
    sending = true;
    try {
      try {
        // online only: with no server nothing is stored and nothing is sent
        if (await _read('${pay['id']}') != null) {
          await _keep(null);
          return PaySent.saved;
        }
      } catch (e) {
        // nothing was sent yet
        return e is RemoteError && e.isPermission ? PaySent.denied : PaySent.notSent;
      }
      final r = role();
      if (r == null || !enabled()) return PaySent.notSent;
      // stored first: a phone that dies now still knows
      await _keep(pay);
      try {
        await writer.commitSupplierPay(r, pay).timeout(timeout, onTimeout: () => throw RemoteError('timeout'));
        await _keep(null);
        return PaySent.saved;
      } catch (e) {
        // whatever it was, it may have been written
        if (e is! RemoteError || !e.isPermission) return PaySent.unclear;
        await _keep(null);
        return PaySent.denied;
      }
    } finally {
      sending = false;
      onChanged();
    }
  }

  /// Reads the unconfirmed record back. Never sends.
  Future<PayCheck> check() async {
    final pay = pending;
    if (pay == null || sending || role()?.owner != true) return PayCheck.none;
    try {
      final doc = await _read('${pay['id']}');
      if (!identical(pending, pay)) return PayCheck.none;
      if (doc != null) {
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

  /// Forgets a record the server does not have.
  Future<void> discard() => _keep(null);
}
