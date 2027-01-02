// Fakes for tests. Nothing here starts Firebase.
import 'package:diwan_next/core/followups.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:diwan_next/core/count_list.dart';
import 'package:diwan_next/ui/print/job.dart';
import 'package:diwan_next/core/customers.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/list_edits.dart';
import 'package:diwan_next/core/list_pay.dart';
import 'package:diwan_next/core/purchases.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/core/sale/apply.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/data/remote_source.dart';
import 'package:diwan_next/ui/app_state.dart';
import 'package:flutter/services.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeRemote implements RemoteSource {
  final Map<String, Map<String, Json>> data = {};
  final Map<String, StreamController<RemoteSnapshot>> watchers = {};
  final Map<String, int> watchedSince = {};
  final Map<String, int> pageCalls = {};

  /// Collection name -> number of page calls that succeed before it fails.
  final Map<String, int> failAfter = {};
  String failCode = 'unavailable';

  /// While set, reading a pharmacy_users document waits for it (slow network).
  Completer<void>? usersGate;

  /// While set, reading a pharmacy_stock document waits for it.
  Completer<void>? stockGate;

  /// No network: single reads fail.
  bool down = false;

  /// Collections the rules do not let this account read.
  final denied = <String>{};

  /// Runs after a single read is answered (something arriving just then).
  void Function(String path)? afterRead;

  /// 'collection/id' with a write of this phone still waiting: as
  /// FirestoreSource.getDoc, such a read is refused.
  final pending = <String>{};

  int invoiceFetches = 0;

  Map<String, Json> col(String c) => data.putIfAbsent(c, () => {});

  void put(String c, String id, Json d) => col(c)[id] = d;

  @override
  Future<Json?> getDoc(String collection, String id) async {
    if (down || pending.contains('$collection/$id')) throw RemoteError('unavailable');
    if (collection == 'pharmacy_users') await usersGate?.future;
    if (collection == 'pharmacy_stock') await stockGate?.future;
    if (denied.contains(collection)) throw RemoteError('permission-denied');
    final doc = col(collection)[id];
    afterRead?.call('$collection/$id');
    return doc;
  }

  @override
  Future<List<RemoteDoc>> fetchPage(String collection, String? afterId, int limit) async {
    if (down) throw RemoteError('unavailable');
    if (denied.contains(collection)) throw RemoteError('permission-denied');
    final n = pageCalls[collection] = (pageCalls[collection] ?? 0) + 1;
    if (failAfter.containsKey(collection) && n > failAfter[collection]!) throw RemoteError(failCode);
    final ids = col(collection).keys.toList()..sort();
    return [for (final id in ids.where((i) => afterId == null || i.compareTo(afterId) > 0).take(limit)) RemoteDoc(id, col(collection)[id]!)];
  }

  @override
  Future<int> latestSu(String collection) async {
    if (down) throw RemoteError('unavailable');
    return col(collection).values.fold<int>(0, (m, d) => d['_su'] is int && (d['_su'] as int) > m ? d['_su'] as int : m);
  }

  @override
  Future<List<RemoteDoc>> fetchWhere(String collection, String field, Object value) async {
    if (down) throw RemoteError('unavailable');
    if (denied.contains(collection)) throw RemoteError('permission-denied');
    return [for (final e in col(collection).entries) if (e.value[field] == value) RemoteDoc(e.key, e.value)];
  }

  /// Collection name -> delta reads.
  final Map<String, int> sinceCalls = {};

  @override
  Future<List<RemoteDoc>> fetchSince(String collection, int sinceMs) async {
    if (down) throw RemoteError('unavailable');
    if (denied.contains(collection)) throw RemoteError('permission-denied');
    sinceCalls[collection] = (sinceCalls[collection] ?? 0) + 1;
    return [
      for (final e in col(collection).entries)
        if (e.value['_su'] is int && (e.value['_su'] as int) > sinceMs) RemoteDoc(e.key, e.value)
    ];
  }

  @override
  Stream<RemoteSnapshot> watchSince(String collection, int sinceMs) {
    watchedSince[collection] = sinceMs;
    final c = watchers[collection] = StreamController<RemoteSnapshot>();
    return c.stream;
  }

  void emit(String collection, Map<String, Json> docs, {bool removed = false}) => watchers[collection]!.add(RemoteSnapshot([
        for (final e in docs.entries)
          if (removed || (e.value['_su'] as int) > watchedSince[collection]!) RemoteChange(RemoteDoc(e.key, e.value), removed: removed)
      ]));

  @override
  Stream<Json?> watchDoc(String collection, String id) => Stream.value(col(collection)[id]);

  @override
  Future<List<RemoteDoc>> fetchMovesSince(String since) async => [
        for (final e in col('pharmacy_moves').entries)
          if ('${e.value['ts']}'.compareTo(since) >= 0) RemoteDoc(e.key, Map.of(e.value))
      ];

  @override
  Future<List<RemoteDoc>> fetchInvoicesSince(String from) async => [
        for (final e in col('pharmacy_invoices').entries)
          if ('${e.value['date']}'.compareTo(from) >= 0) RemoteDoc(e.key, e.value)
      ];

  @override
  Future<List<RemoteDoc>> fetchInvoices({String? byUid, int limit = 300}) async {
    invoiceFetches++;
    return [
      for (final e in col('pharmacy_invoices').entries)
        if (byUid == null || e.value['byUid'] == byUid) RemoteDoc(e.key, e.value)
    ];
  }
}

class FakeAuth implements AuthSource {
  final _c = StreamController<String?>.broadcast();
  @override
  Stream<String?> get uidChanges => _c.stream;
  @override
  String? get email => 'sample@demo.invalid';
  @override
  Future<void> signIn(String email, String password) async => _c.add('u1');
  @override
  Future<void> signOut() async => _c.add(null);
}

Future<LocalDb> tempDb({bool noIsolate = false}) async {
  sqfliteFfiInit();
  final dir = await Directory.systemTemp.createTemp('diwan_test');
  return LocalDb.open(noIsolate ? databaseFactoryFfiNoIsolate : databaseFactoryFfi, '${dir.path}/t.db');
}

/// The real fonts, so that layout overflows in tests are real overflows.
Future<void> loadAppFonts() async {
  const families = {
    'Tajawal': ['Tajawal-400', 'Tajawal-500', 'Tajawal-700', 'Tajawal-800'],
    'TajawalLatin': ['TajawalLatin-400', 'TajawalLatin-500', 'TajawalLatin-700', 'TajawalLatin-800'],
    'ArefRuqaa': ['ArefRuqaa-700'],
    'ArefRuqaaLatin': ['ArefRuqaaLatin-700'],
    'Symbols': ['Symbols-400', 'Symbols-700'],
  };
  for (final f in families.entries) {
    final loader = FontLoader(f.key);
    for (final name in f.value) {
      loader.addFont(Future.value(ByteData.sublistView(File('assets/fonts/$name.ttf').readAsBytesSync())));
    }
    await loader.load();
  }
}

/// lost: written, the answer is a network error. retried: an edit written whose
/// transaction then runs a second time.
enum Mode { ok, offline, hangAfterApply, hang, deny, lost, retried }

/// Applies batches to the fake server the way the rules do: a move is created
/// once, and a batch that would overwrite one is refused as a whole.
class FakeWriter implements CloudWriter {
  @override
  Future<Json> commitShared(Role by, String field, Json changes) async {
    checkShared(by, field, changes);
    if (mode == Mode.offline) throw RemoteError('unavailable');
    if (mode == Mode.deny) throw RemoteError('permission-denied');
    final old = server.col('pharmacy')['metadata']?[field];
    if (old is! Map) throw RemoteError('no-field');
    final out = <String, dynamic>{...old.cast<String, dynamic>(), ...changes};
    server.put('pharmacy', 'metadata', {...?server.col('pharmacy')['metadata'], field: out});
    return out;
  }

  @override
  Future<void> commitNoRound(Role by, int pid, bool on, int mt) async {
    checkNoRound(by, pid);
    if (mode == Mode.offline) throw RemoteError('unavailable');
    if (mode == Mode.deny) throw RemoteError('permission-denied');
    final doc = server.col('pharmacy_products')['$pid'];
    if (doc == null) return;
    server.put('pharmacy_products', '$pid', {for (final e in doc.entries) if (e.key != 'noRound') e.key: e.value, if (on) 'noRound': true, 'mt': mt});
  }

  @override
  Future<void> commitDoctorPage(Role by, String tok, Json doc) async {
    checkDoctorPage(by, tok, doc);
    if (mode == Mode.offline) throw RemoteError('unavailable');
    if (mode == Mode.deny) throw RemoteError('permission-denied');
    server.put('doctor_pages', tok, {...doc});
  }

  @override
  Future<void> deleteDoctorPage(Role by, String tok) async {
    checkDoctorDelete(by, tok);
    if (mode == Mode.offline) throw RemoteError('unavailable');
    server.col('doctor_pages').remove(tok);
  }

  @override
  Future<void> deleteDoctorMiss(Role by, String tok, String key) async {
    checkDoctorDelete(by, tok, key);
    if (mode == Mode.offline) throw RemoteError('unavailable');
    server.col('doctor_pages/$tok/misses').remove(key);
  }

  @override
  Future<void> deleteDoctorRequest(Role by, String id) async {
    checkDoctorRequest(by, id);
    if (mode == Mode.offline) throw RemoteError('unavailable');
    server.col('pharmacy_search_misses').remove(id);
  }

  FakeWriter(this.server);
  final FakeRemote server;

  @override
  Future<void> commitCountDelete(Role by, String id) async {
    checkCountDelete(by, id);
    if (mode == Mode.offline) throw RemoteError('unavailable');
    if (mode == Mode.deny) throw RemoteError('permission-denied');
    server.col('pharmacy_counts').remove(id);
  }

  @override
  Future<void> commitSnap(Role by, Json snap) async {
    checkSnap(by, snap);
    if (mode == Mode.offline) throw RemoteError('unavailable');
    if (mode == Mode.deny) throw RemoteError('permission-denied');
    server.col('pharmacy_snaps').putIfAbsent('${snap['id']}', () => {...snap});
  }

  @override
  Future<void> commitSnapDelete(Role by, String id) async {
    checkSnapDelete(by, id);
    if (mode == Mode.offline) throw RemoteError('unavailable');
    if (mode == Mode.deny) throw RemoteError('permission-denied');
    server.col('pharmacy_snaps').remove(id);
  }

  @override
  Future<void> commitCountList(Role by, Json list, {required bool create}) async {
    checkCountList(by, list);
    if (mode == Mode.offline) throw RemoteError('unavailable');
    if (mode == Mode.deny) throw RemoteError('permission-denied');
    final old = server.col('pharmacy_counts')['${list['id']}'];
    if (old == null && !create) return;
    server.put('pharmacy_counts', '${list['id']}', {...(old == null ? list : countMerge(list, old))});
  }

  /// As the rules: a second write of an id by a seller is refused.
  @override
  Future<void> commitMissed(Role by, Json request) async {
    checkMissed(by, request);
    calls++;
    final m = script.isEmpty ? mode : script.removeAt(0);
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (server.col('pharmacy_missed').containsKey(request['id'])) {
      if (!(by.owner || by.can('followups'))) throw RemoteError('permission-denied');
      return;
    }
    server.put('pharmacy_missed', request['id'] as String, Map.of(request));
    if (m != Mode.ok) throw RemoteError('unavailable');
  }

  /// Mode per call, then [mode].
  final List<Mode> script = [];
  Mode mode = Mode.ok;
  int calls = 0;

  /// Runs before a batch is judged (another device acting meanwhile).
  void Function()? onCommit;

  /// Payment transactions that changed a document.
  int paid = 0;

  /// Edit transactions that wrote something.
  int edited = 0;

  /// Supplier payments created.
  int ledgered = 0;

  /// List payments written.
  int listPaid = 0;

  @override
  Future<ListPayOutcome> commitListPay(Role by, Json pay, Map<String, double> linked) async {
    calls++;
    onCommit?.call();
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (m == Mode.deny) throw RemoteError('permission-denied');
    if (m == Mode.hang) return Completer<ListPayOutcome>().future;
    checkListPay(by, pay);
    final lists = server.col('pharmacy_purchases');
    final d = listPayDecision({for (final p in listPayParts(pay)) p['id'] as String: lists[p['id']]}, pay, linked);
    if (d.outcome == ListPayOutcome.applied) {
      for (final e in d.updates.entries) {
        final old = lists[e.key]!;
        lists[e.key] = {...old, 'paid': e.value.paid, 'payments': [...puPayments(old), e.value.entry], '_su': (old['_su'] as int? ?? 0) + 10000000};
      }
      listPaid++;
    }
    if (m == Mode.lost) throw RemoteError('unavailable');
    if (m == Mode.hangAfterApply) return Completer<ListPayOutcome>().future;
    return d.outcome;
  }

  @override
  Future<bool> commitWanted(Role by, Json request) async {
    checkWantedUpdate(by, request);
    calls++;
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (m == Mode.deny) throw RemoteError('permission-denied');
    final now = server.col('pharmacy_missed')['${request['id']}'];
    if (now == null || '${now['_u'] ?? ''}'.compareTo('${request['_u']}') > 0) return false;
    server.col('pharmacy_missed')['${request['id']}'] = {...request};
    return true;
  }

  @override
  Future<void> deleteWanted(Role by, String id) async {
    checkWantedDelete(by, id);
    calls++;
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    server.col('pharmacy_missed').remove(id);
  }

  @override
  Future<bool> commitFollowup(Role by, Json doc, {required bool create}) async {
    checkFollowup(by, doc);
    calls++;
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (m == Mode.deny) throw RemoteError('permission-denied');
    final id = '${doc['id']}';
    final old = server.col('pharmacy_followups')[id];
    final done = old == null ? create : '${old['upd'] ?? ''}'.compareTo('${doc['upd']}') <= 0;
    if (done) server.put('pharmacy_followups', id, {...doc});
    return done;
  }

  @override
  Future<void> deleteFollowup(Role by, String id) async {
    checkFollowupDelete(by, id);
    calls++;
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    server.col('pharmacy_followups').remove(id);
  }

  @override
  Future<bool> commitExpense(Role by, Json expense) async {
    checkExpense(by, expense);
    calls++;
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (m == Mode.deny) throw RemoteError('permission-denied');
    final id = '${expense['id']}';
    final old = server.col('pharmacy_expenses')[id];
    final done = expense.containsKey('ts') ? old == null : old != null && old['del'] != true;
    if (done) server.put('pharmacy_expenses', id, {...?old, ...expense});
    return done;
  }

  @override
  Future<bool> commitSupplierPay(Role by, Json pay) async {
    calls++;
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (m == Mode.deny) throw RemoteError('permission-denied');
    if (m == Mode.hang) return Completer<bool>().future;
    checkSupplierPay(by, pay);
    final ledger = server.col('pharmacy_ledger');
    final created = !ledger.containsKey(pay['id']);
    if (created) {
      ledger['${pay['id']}'] = {...pay, '_su': DateTime.parse('${pay['upd']}').millisecondsSinceEpoch};
      ledgered++;
    }
    if (m == Mode.lost) throw RemoteError('unavailable');
    if (m == Mode.hangAfterApply) return Completer<bool>().future;
    return created;
  }

  /// New purchase lists written.
  int purchased = 0;

  @override
  Future<void> commitPurchase(Role by, List<String> reads, EditPlan plan) async {
    calls++;
    onCommit?.call();
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (m == Mode.deny) throw RemoteError('permission-denied');
    if (m == Mode.hang) return Completer<void>().future;
    final docs = <String, Json?>{};
    for (final path in reads) {
      final p = path.split('/');
      final d = server.col(p[0])[p[1]];
      docs[path] = d == null ? null : (Map<String, dynamic>.of(d)..remove('_su'));
    }
    final writes = plan(docs);
    checkPurchaseWrites(by, reads, writes);
    for (final w in writes) {
      final p = (w['path'] as String).split('/');
      final old = server.col(p[0])[p[1]];
      final next = applyWrite(old ?? <String, dynamic>{}, w);
      // the server's clock runs ahead of what the phone has read
      next['_su'] = (old?['_su'] as int? ?? 0) + 10000000;
      server.col(p[0])[p[1]] = next;
    }
    purchased++;
    if (m == Mode.lost) throw RemoteError('unavailable');
    if (m == Mode.hangAfterApply) return Completer<void>().future;
  }

  @override
  Future<void> commitEdit(List<String> reads, EditPlan plan) async {
    calls++;
    onCommit?.call();
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (m == Mode.deny) throw RemoteError('permission-denied');
    if (m == Mode.hang) return Completer<void>().future;
    void run() {
      final docs = <String, Json?>{};
      for (final path in reads) {
        final p = path.split('/');
        final d = server.col(p[0])[p[1]];
        docs[path] = d == null ? null : (Map<String, dynamic>.of(d)..remove('_su'));
      }
      final writes = plan(docs);
      if (writes.isNotEmpty) {
        apply(writes);
        edited++;
      }
    }

    run();
    if (m == Mode.retried) run();
    if (m == Mode.lost) throw RemoteError('unavailable');
    if (m == Mode.hangAfterApply) return Completer<void>().future;
  }

  @override
  Future<PayResult> commitPayment(String invId, Json pay) async {
    calls++;
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (m == Mode.deny) throw RemoteError('permission-denied');
    if (m == Mode.hang) return Completer<PayResult>().future;
    checkWritePath('pharmacy_invoices/$invId');
    var doc = server.col('pharmacy_invoices')[invId];
    final outcome = payDecision(doc, pay['pid']);
    if (outcome == PayOutcome.applied) {
      paid++;
      doc = server.col('pharmacy_invoices')[invId] = {...doc!, 'payments': [...paymentsOf(doc), pay], 'paid': paidAfter(doc, pay['amount'] as num)};
    }
    if (m == Mode.hangAfterApply) return Completer<PayResult>().future;
    return PayResult(outcome, doc == null ? null : (Map.of(doc)..remove('_su')));
  }

  /// Lists changed through commitListChange.
  int listChanged = 0;

  @override
  Future<void> commitListChange(Role by, String listId, List<String> reads, ListPlan plan) async {
    calls++;
    onCommit?.call();
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (m == Mode.deny) throw RemoteError('permission-denied');
    if (m == Mode.hang) return Completer<void>().future;
    final docs = <String, Json?>{};
    for (final path in reads) {
      final p = path.split('/');
      final d = server.col(p[0])[p[1]];
      docs[path] = d == null ? null : (Map<String, dynamic>.of(d)..remove('_su'));
    }
    final writes = plan(docs);
    if (listId == backfillChange) {
      checkBackfillChange(by, writes, docs);
    } else if (listId == supplierChange) {
      checkSupplierChange(by, writes, docs);
    } else if (listId == bonusChange) {
      checkBonusChange(by, writes, docs);
    } else if (listId == unifyChange) {
      checkUnifyChange(by, writes, docs);
    } else if (listId == xferChange) {
      checkXferChange(by, writes, docs);
    } else if (listId == impMapChange) {
      checkImpMapChange(by, writes, docs);
    } else if (listId == mergeChange) {
      checkItemMerge(by, writes, docs);
    } else if (listId.isEmpty) {
      checkLedgerChange(by, writes, docs);
    } else {
      checkListChange(by, listId, writes);
    }
    for (final w in writes) {
      final p = (w['path'] as String).split('/');
      if (w['m'] == 'delete') {
        server.col(p[0]).remove(p[1]);
        continue;
      }
      final old = server.col(p[0])[p[1]];
      // Firestore's update replaces each named field whole (a map too)
      final next = listId == impMapChange && w['m'] == 'update' ? <String, dynamic>{...?old, ...(w['data'] as Map).cast<String, dynamic>()} : applyWrite(old ?? <String, dynamic>{}, w);
      // the server's clock: after everything already there
      next['_su'] = server.col(p[0]).values.fold<int>(0, (m, d) => d['_su'] is int && (d['_su'] as int) > m ? d['_su'] as int : m) + 10000000;
      server.col(p[0])[p[1]] = next;
    }
    listChanged++;
    if (m == Mode.lost) throw RemoteError('unavailable');
  }

  @override
  Future<void> commitInvoiceDelete(Role by, String invId, Json marks) async {
    calls++;
    onCommit?.call();
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (m == Mode.deny) throw RemoteError('permission-denied');
    if (m == Mode.hang) return Completer<void>().future;
    final doc = server.col('pharmacy_invoices')[invId];
    if (doc == null || doc['deleted'] == true) return;
    checkInvoiceDelete(by, {...doc, 'id': invId});
    if (by.owner || by.can('stockEdit')) server.col('pharmacy_trash')['invoice_$invId'] = {'id': 'invoice_$invId', 'kind': 'invoice', 'data': {...doc, 'id': invId}, 'deletedAt': marks['deletedAt']};
    server.col('pharmacy_invoices')[invId] = {...doc, ...marks};
  }

  @override
  Future<void> commitItemDelete(Role by, int pid, Json entry, Json log, String logId) async {
    calls++;
    onCommit?.call();
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (m == Mode.deny) throw RemoteError('permission-denied');
    if (m == Mode.hang) return Completer<void>().future;
    if (server.col('pharmacy_products')['$pid'] == null) return;
    final withCost = by.owner && server.col('pharmacy_cost')['$pid'] != null;
    try {
      checkItemDelete(by, pid, entry, log, logId, cost: withCost);
    } on Error catch (e) {
      throw RemoteError('refused', '$e');
    }
    server.col('pharmacy_trash')['$pid'] = jsonDecode(jsonEncode(entry)) as Map<String, dynamic>;
    server.col('pharmacy_tomb')['$pid'] = {'id': '$pid', 'c': 'products', 'at': log['at']};
    server.col('pharmacy_log')[logId] = jsonDecode(jsonEncode(log)) as Map<String, dynamic>;
    server.col('pharmacy_products').remove('$pid');
    server.col('pharmacy_stock').remove('$pid');
    if (withCost) server.col('pharmacy_cost').remove('$pid');
  }

  @override
  Future<void> commit(List<Map<String, dynamic>> writes) async {
    calls++;
    onCommit?.call();
    final m = script.isNotEmpty ? script.removeAt(0) : mode;
    if (m == Mode.offline) throw RemoteError('unavailable');
    if (m == Mode.deny) throw RemoteError('permission-denied');
    if (m == Mode.hang) return Completer<void>().future;
    apply(writes);
    if (m == Mode.hangAfterApply) return Completer<void>().future;
  }

  void apply(List<Map<String, dynamic>> writes) {
    for (final w in writes) {
      (w['path'] as String).startsWith('pharmacy_cost/') ? checkCostWrite(w) : checkWritePath(w['path'] as String);
      final p = (w['path'] as String).split('/');
      if (p[0] == 'pharmacy_moves' && server.col(p[0]).containsKey(p[1])) throw RemoteError('permission-denied');
    }
    for (final w in writes) {
      final p = (w['path'] as String).split('/');
      server.col(p[0])[p[1]] = applyWrite(server.col(p[0])[p[1]], w);
    }
  }
}

/// State for widget tests: preferences live in memory.
class TestState extends AppState {
  TestState(LocalDb db, {CloudWriter? writer, FakeRemote? server, DateTime Function()? now, super.images})
      : super(db: db, remote: server ?? FakeRemote(), auth: FakeAuth(), writer: writer, now: now ?? () => DateTime(2026, 12, 26, 12), version: 'test');
  final _prefs = <String, String>{};
  @override
  Future<String?> pref(String key) async => _prefs[key];
  @override
  Future<void> setPref(String key, String value) async => _prefs[key] = value;
}

/// Synthetic items only (the repository is public).
({Map<String, Json> pub, Map<String, Json> stock, Map<String, Json> cost}) sampleData() {
  final pub = <String, Json>{}, stock = <String, Json>{}, cost = <String, Json>{};
  const names = [
    'Panadol Extra 500mg',
    'Augmentin 1g',
    'Total Sunblock Cream SPF 50 (Oil Free)',
    'Brufen 400mg',
    'Ventolin Inhaler',
    'Cetirizine 10mg',
  ];
  for (var i = 0; i < names.length; i++) {
    final id = 100 - i;
    pub['$id'] = {'id': id, 'name': names[i], 'brand': 'SAMPLE BRAND', 'meta': '30 | Tablet', 'price': 5000 + i * 750, 'details': 'مادة تجريبية للفحص.', 'barcode': i == 0 ? '6291041500213' : ''};
    stock['$id'] = {'id': id, 'qty': i == 5 ? 0 : i + 1, 'expiryDates': [i.isEven ? '2027-02' : '2029-03']};
    cost['$id'] = {'id': id, 'costPrice': 4000 + i * 500, 'lastPurchase': {'supplier': 'مذخر تجريبي', 'date': '2026-10-01', 'qty': 5, 'cost': 4000 + i * 500}};
  }
  // one retail item with batches
  pub['100']!.addAll({'subCount': 10, 'subType': 'حبة', 'activeIngredient': 'Paracetamol + Caffeine', 'dlim': 15});
  stock['100']!.addAll({'qty': 2, 'loose': 3, 'bt': {'2027_02': {'q': 1, 'l': 3}, '2029_03': {'q': 1, 'l': 0}}, 'expiryDates': ['2027-02', '2029-03']});
  return (pub: pub, stock: stock, cost: cost);
}

/// Records what would have gone to Android.
class FakePrinter extends PrintPlatform {
  final shared = <(String, String)>[], printed = <(String, ({double w, double h})?)>[], saved = <String>[];
  final files = <String, Uint8List>{};
  bool fail = false;

  /// What the phone finds on each link, and what was sent to a printer.
  final found = <Link, List<PrinterDevice>>{};
  final sent = <(Link, String, Uint8List)>[];
  PrinterError? refuse;

  @override
  Future<({List<PrinterDevice> devices, List<String> seen})> printers(Link link) async => (devices: found[link] ?? const <PrinterDevice>[], seen: const <String>[]);

  @override
  Future<void> send(Link link, String key, Uint8List data) async {
    final error = refuse;
    if (error != null) throw error;
    sent.add((link, key, data));
  }

  @override
  Future<String> write(String name, Uint8List bytes, {String ext = 'pdf'}) async {
    if (fail) throw StateError('لا مساحة');
    files['$name.$ext'] = bytes;
    return '$name.$ext';
  }

  @override
  Future<void> share(String path, String title) async => shared.add((path, title));
  @override
  Future<void> print(String path, String job, ({double w, double h})? paperMm) async => printed.add((path, paperMm));
  @override
  Future<bool> save(String path, String name, {String ext = 'pdf', String mime = 'application/pdf'}) async {
    saved.add(path);
    return true;
  }
}
