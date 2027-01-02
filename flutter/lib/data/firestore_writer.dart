// The only file that writes to the cloud: one batch, one invoice edit, one debt
// payment, one new supplier payment, one payment on purchase lists, or one new
// purchase list.
import '../core/followups.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/customers.dart';
import '../core/js.dart';
import '../core/list_edits.dart';
import '../core/list_pay.dart';
import '../core/roles.dart';
import '../core/count_list.dart';
import 'cloud_writer.dart';
import 'firestore_source.dart';
import 'remote_source.dart';

class FirestoreWriter implements CloudWriter {
  FirestoreWriter([FirebaseFirestore? db]) : _db = db ?? FirebaseFirestore.instance;
  final FirebaseFirestore _db;

  static Object? _value(Object? v) {
    if (v is Map) {
      if (v.containsKey(r'$inc')) return FieldValue.increment(v[r'$inc'] as num);
      if (v.containsKey(r'$serverTs')) return FieldValue.serverTimestamp();
      if (v.containsKey(r'$del')) return FieldValue.delete();
      return <String, dynamic>{for (final e in v.entries) '${e.key}': _value(e.value)};
    }
    if (v is List) return [for (final x in v) _value(x)];
    return v;
  }

  @override
  Future<void> commit(List<Map<String, dynamic>> writes) async {
    final batch = _db.batch();
    for (final w in writes) {
      final path = w['path'] as String;
      path.startsWith('pharmacy_cost/') ? checkCostWrite(w) : checkWritePath(path);
      final ref = _db.doc(path);
      final data = <String, dynamic>{for (final e in (w['data'] as Map).entries) '${e.key}': _value(e.value)};
      switch (w['m']) {
        case 'set':
          batch.set(ref, data);
        case 'setMerge':
          batch.set(ref, data, SetOptions(merge: true));
        case 'update':
          batch.update(ref, data);
        default:
          throw ArgumentError('unknown write ${w['m']}');
      }
    }
    try {
      await batch.commit();
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  // Keep these five last, in this order: the guard allows a transaction in each
  // and nowhere else.
  @override
  Future<void> commitEdit(List<String> reads, EditPlan plan) async {
    Object? refused;
    StackTrace? where;
    try {
      await _db.runTransaction((t) async {
        refused = null;
        final docs = <String, Json?>{};
        for (final read in reads) {
          final data = (await t.get(_db.doc(read))).data();
          docs[read] = data == null ? null : (FirestoreSource.jsonOf(data)..remove('_su'));
        }
        final List<Map<String, dynamic>> writes;
        try {
          writes = plan(docs);
        } catch (e, s) {
          refused = e;
          where = s;
          return;
        }
        for (final w in writes) {
          final path = w['path'] as String;
          checkWritePath(path);
          final ref = _db.doc(path);
          final data = _value(w['data']) as Map<String, dynamic>;
          switch (w['m']) {
            case 'set':
              t.set(ref, data);
            case 'setMerge':
              t.set(ref, data, SetOptions(merge: true));
            case 'update':
              t.update(ref, data);
            default:
              throw ArgumentError('unknown write ${w['m']}');
          }
        }
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
    if (refused != null) Error.throwWithStackTrace(refused!, where!);
  }

  @override
  Future<PayResult> commitPayment(String invId, Json pay) async {
    final path = 'pharmacy_invoices/$invId';
    checkWritePath(path);
    final ref = _db.doc(path);
    try {
      return await _db.runTransaction((t) async {
        final data = (await t.get(ref)).data();
        final doc = data == null ? null : (FirestoreSource.jsonOf(data)..remove('_su'));
        final outcome = payDecision(doc, pay['pid']);
        if (outcome != PayOutcome.applied) return PayResult(outcome, doc);
        // a computed number, never increment: `paid` may be stored as a string
        final paid = paidAfter(doc!, numberOf(pay['amount']));
        final at = DateTime.now().toUtc().toIso8601String();
        t.update(ref, {
          'payments': FieldValue.arrayUnion([pay]),
          'paid': paid,
          '_u': at,
          '_su': FieldValue.serverTimestamp(),
        });
        return PayResult(outcome, {...doc, 'payments': [...paymentsOf(doc), pay], 'paid': paid, '_u': at});
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  @override
  Future<bool> commitSupplierPay(Role by, Json pay) async {
    checkSupplierPay(by, pay);
    final ref = _db.doc('pharmacy_ledger/${pay['id']}');
    try {
      return await _db.runTransaction((t) async {
        if ((await t.get(ref)).exists) return false;
        t.set(ref, {...pay, '_su': FieldValue.serverTimestamp()});
        return true;
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  @override
  Future<ListPayOutcome> commitListPay(Role by, Json pay, Map<String, double> linked) async {
    checkListPay(by, pay);
    final refs = {for (final p in listPayParts(pay)) p['id'] as String: _db.doc('pharmacy_purchases/${p['id']}')};
    try {
      return await _db.runTransaction((t) async {
        final docs = <String, Json?>{};
        for (final e in refs.entries) {
          final data = (await t.get(e.value)).data();
          docs[e.key] = data == null ? null : (FirestoreSource.jsonOf(data)..remove('_su'));
        }
        final d = listPayDecision(docs, pay, linked);
        final at = DateTime.now().toUtc().toIso8601String();
        for (final e in d.updates.entries) {
          t.update(refs[e.key]!, {
            'payments': FieldValue.arrayUnion([e.value.entry]),
            'paid': e.value.paid,
            '_u': at,
            '_su': FieldValue.serverTimestamp(),
          });
        }
        return d.outcome;
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  @override
  Future<void> commitPurchase(Role by, List<String> reads, EditPlan plan) async {
    Object? refused;
    StackTrace? where;
    try {
      await _db.runTransaction((t) async {
        refused = null;
        final docs = <String, Json?>{};
        // side by side, a few at a time: all reads still precede every write
        for (var i = 0; i < reads.length; i += 15) {
          await Future.wait([
            for (final read in reads.skip(i).take(15))
              () async {
                final data = (await t.get(_db.doc(read))).data();
                docs[read] = data == null ? null : (FirestoreSource.jsonOf(data)..remove('_su'));
              }()
          ]);
        }
        final List<Map<String, dynamic>> writes;
        try {
          writes = plan(docs);
          checkPurchaseWrites(by, reads, writes);
          // what is created must not be there
          for (final w in writes) {
            final path = w['path'] as String;
            if (w['m'] == 'set' && reads.contains(path) && docs[path] != null) throw ArgumentError('write refused: $path exists');
          }
        } catch (e, s) {
          refused = e;
          where = s;
          return;
        }
        for (final w in writes) {
          final ref = _db.doc(w['path'] as String);
          final data = _value(w['data']) as Map<String, dynamic>;
          switch (w['m']) {
            case 'set':
              t.set(ref, data);
            case 'setMerge':
              t.set(ref, data, SetOptions(merge: true));
            case 'update':
              t.update(ref, data);
            default:
              throw ArgumentError('unknown write ${w['m']}');
          }
        }
      }, timeout: const Duration(seconds: 60));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
    if (refused != null) Error.throwWithStackTrace(refused!, where!);
  }

  @override
  Future<void> commitListChange(Role by, String listId, List<String> reads, ListPlan plan) async {
    Object? refused;
    StackTrace? where;
    try {
      await _db.runTransaction((t) async {
        refused = null;
        final docs = <String, Json?>{};
        // side by side, a few at a time: all reads still precede every write
        for (var i = 0; i < reads.length; i += 15) {
          await Future.wait([
            for (final read in reads.skip(i).take(15))
              () async {
                final data = (await t.get(_db.doc(read))).data();
                docs[read] = data == null ? null : (FirestoreSource.jsonOf(data)..remove('_su'));
              }()
          ]);
        }
        final List<Map<String, dynamic>> writes;
        try {
          writes = plan(docs);
          // no list: «سجل الطلبيات»'s marks, order and closed months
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
        } catch (e, s) {
          refused = e;
          where = s;
          return;
        }
        // the ledger's events (and the bonus register's) carry the server's time
        final stamp = listId.isEmpty || listId == backfillChange || listId == supplierChange || listId == bonusChange || listId == unifyChange || listId == xferChange || listId == impMapChange;
        for (final w in writes) {
          final ref = _db.doc(w['path'] as String);
          final data = _value(w['data']) as Map<String, dynamic>;
          switch (w['m']) {
            // «سجل الطلبيات»'s events as the web's fsSet: the server's time, for the other devices' reads
            case 'set':
              t.set(ref, stamp ? (data..['_su'] = FieldValue.serverTimestamp()) : data);
            case 'setMerge':
              t.set(ref, stamp ? (data..['_su'] = FieldValue.serverTimestamp()) : data, SetOptions(merge: true));
            case 'update':
              t.update(ref, data..['_su'] = FieldValue.serverTimestamp());
            case 'delete':
              t.delete(ref);
            default:
              throw ArgumentError('unknown write ${w['m']}');
          }
        }
      }, timeout: const Duration(seconds: 60));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
    if (refused != null) Error.throwWithStackTrace(refused!, where!);
  }

  @override
  Future<void> commitInvoiceDelete(Role by, String invId, Json marks) async {
    final ref = _db.doc('pharmacy_invoices/$invId');
    final bin = _db.doc('pharmacy_trash/invoice_$invId');
    String? refused;
    try {
      await _db.runTransaction((t) async {
        refused = null;
        final data = (await t.get(ref)).data();
        if (data == null || data['deleted'] == true) return;
        final now = FirestoreSource.jsonOf(data)..remove('_su');
        try {
          checkInvoiceDelete(by, {...now, 'id': invId});
        } on Error catch (e) {
          refused = '$e';
          return;
        }
        // the rules let the manager and «stockEdit» keep a copy in the trash
        if (by.owner || by.can('stockEdit')) t.set(bin, {'id': 'invoice_$invId', 'kind': 'invoice', 'data': {...now, 'id': invId}, 'deletedAt': marks['deletedAt'], 'deletedBy': marks['deletedBy']});
        t.update(ref, {'deleted': marks['deleted'], 'deletedAt': marks['deletedAt'], 'deletedBy': marks['deletedBy'], '_u': marks['_u'], '_su': FieldValue.serverTimestamp()});
      });
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
    if (refused != null) throw RemoteError('refused', refused!);
  }

  @override
  Future<void> commitItemDelete(Role by, int pid, Json entry, Json log, String logId) async {
    final pub = _db.doc('pharmacy_products/$pid');
    final stock = _db.doc('pharmacy_stock/$pid');
    final cost = _db.doc('pharmacy_cost/$pid');
    final bin = _db.doc('pharmacy_trash/$pid');
    final tomb = _db.doc('pharmacy_tomb/$pid');
    final line = _db.doc('pharmacy_log/$logId');
    String? refused;
    try {
      await _db.runTransaction((t) async {
        refused = null;
        // already deleted (another phone, or this one before an answer was lost)
        if (!(await t.get(pub)).exists) return;
        // the cost has its own document once the manager split it (data.js costSplitOn)
        final withCost = by.owner && (await t.get(cost)).exists;
        try {
          checkItemDelete(by, pid, entry, log, logId, cost: withCost);
        } on Error catch (e) {
          refused = '$e';
          return;
        }
        t.set(bin, entry);
        t.set(tomb, {'id': '$pid', 'c': 'products', 'at': log['at'], '_su': FieldValue.serverTimestamp()});
        t.set(line, log);
        t.delete(pub);
        t.delete(stock);
        if (withCost) t.delete(cost);
      });
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
    if (refused != null) throw RemoteError('refused', refused!);
  }

  @override
  Future<Json> commitShared(Role by, String field, Json changes) async {
    checkShared(by, field, changes);
    final ref = _db.doc('pharmacy/metadata');
    var out = <String, dynamic>{};
    var missing = false;
    try {
      await _db.runTransaction((t) async {
        final old = (await t.get(ref)).data()?[field];
        missing = old is! Map;
        if (old is! Map) return;
        out = {...old.cast<String, dynamic>(), ...changes};
        t.set(ref, {field: out}, SetOptions(mergeFields: [field]));
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
    if (missing) throw RemoteError('no-field');
    return out;
  }

  @override
  Future<void> commitNoRound(Role by, int pid, bool on, int mt) async {
    checkNoRound(by, pid);
    final ref = _db.doc('pharmacy_products/$pid');
    try {
      await _db.runTransaction((t) async {
        if (!(await t.get(ref)).exists) return;
        t.update(ref, {'noRound': on ? true : FieldValue.delete(), 'mt': mt, '_su': FieldValue.serverTimestamp()});
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  @override
  Future<bool> commitExpense(Role by, Json expense) async {
    checkExpense(by, expense);
    final ref = _db.doc('pharmacy_expenses/${expense['id']}');
    // only a new record says when it was made
    final create = expense.containsKey('ts');
    var done = false;
    try {
      await _db.runTransaction((t) async {
        final old = (await t.get(ref)).data();
        done = create ? old == null : old != null && old['del'] != true;
        if (done) t.set(ref, {...expense, '_su': FieldValue.serverTimestamp()}, SetOptions(merge: true));
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
    return done;
  }

  @override
  Future<void> commitCountList(Role by, Json list, {required bool create}) async {
    checkCountList(by, list);
    final ref = _db.doc('pharmacy_counts/${list['id']}');
    try {
      await _db.runTransaction((t) async {
        final old = (await t.get(ref)).data();
        if (old == null && !create) return;
        final out = old == null ? list : countMerge(list, {...old}..remove('_su'));
        t.set(ref, {...out, '_u': DateTime.now().toUtc().toIso8601String(), '_su': FieldValue.serverTimestamp()});
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  @override
  Future<void> commitCountDelete(Role by, String id) async {
    checkCountDelete(by, id);
    final gone = _db.doc('pharmacy_counts/$id');
    try {
      await _db.runTransaction((t) async {
        if ((await t.get(gone)).exists) t.delete(gone);
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  @override
  Future<void> commitSnap(Role by, Json snap) async {
    checkSnap(by, snap);
    final kept = _db.doc('pharmacy_snaps/${snap['id']}');
    try {
      await _db.runTransaction((t) async {
        if (!(await t.get(kept)).exists) t.set(kept, snap);
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  @override
  Future<void> commitSnapDelete(Role by, String id) async {
    checkSnapDelete(by, id);
    final old = _db.doc('pharmacy_snaps/$id');
    try {
      await _db.runTransaction((t) async {
        if ((await t.get(old)).exists) t.delete(old);
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  @override
  Future<bool> commitWanted(Role by, Json request) async {
    checkWantedUpdate(by, request);
    final ref = _db.doc('pharmacy_missed/${request['id']}');
    try {
      return await _db.runTransaction((t) async {
        final now = await t.get(ref);
        final done = now.exists && str(now.data()?['_u']).compareTo(str(request['_u'])) <= 0;
        if (done) t.set(ref, {...request, '_su': FieldValue.serverTimestamp()});
        return done;
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  @override
  Future<void> deleteWanted(Role by, String id) async {
    checkWantedDelete(by, id);
    try {
      await _db.runTransaction((t) async => t.delete(_db.doc('pharmacy_missed/$id')), timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  @override
  Future<bool> commitFollowup(Role by, Json doc, {required bool create}) async {
    checkFollowup(by, doc);
    final ref = _db.doc('pharmacy_followups/${doc['id']}');
    var done = false;
    try {
      await _db.runTransaction((t) async {
        final old = (await t.get(ref)).data();
        done = old == null ? create : '${old['upd'] ?? ''}'.compareTo('${doc['upd']}') <= 0;
        if (done) t.set(ref, {...doc, '_su': FieldValue.serverTimestamp()});
      }, timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
    return done;
  }

  @override
  Future<void> deleteFollowup(Role by, String id) async {
    checkFollowupDelete(by, id);
    try {
      await _db.runTransaction((t) async => t.delete(_db.doc('pharmacy_followups/$id')), timeout: const Duration(seconds: 15));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  @override
  Future<void> commitDoctorPage(Role by, String tok, Json doc) {
    checkDoctorPage(by, tok, doc);
    return _doctor((t) => t.set(_db.doc('doctor_pages/$tok'), doc));
  }

  @override
  Future<void> deleteDoctorPage(Role by, String tok) {
    checkDoctorDelete(by, tok);
    return _doctor((t) => t.delete(_db.doc('doctor_pages/$tok')));
  }

  @override
  Future<void> deleteDoctorMiss(Role by, String tok, String key) {
    checkDoctorDelete(by, tok, key);
    return _doctor((t) => t.delete(_db.doc('doctor_pages/$tok/misses/$key')));
  }

  @override
  Future<void> deleteDoctorRequest(Role by, String id) {
    checkDoctorRequest(by, id);
    return _doctor((t) => t.delete(_db.doc('pharmacy_search_misses/$id')));
  }

  // a transaction needs the server, so a change made offline is not taken for sent
  Future<void> _doctor(void Function(Transaction t) write) async {
    try {
      await _db.runTransaction((t) async => write(t), timeout: const Duration(seconds: 30));
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }

  @override
  Future<void> commitMissed(Role by, Json request) async {
    checkMissed(by, request);
    final ref = _db.doc('pharmacy_missed/${request['id']}');
    final data = {...request, '_su': FieldValue.serverTimestamp()};
    try {
      if (by.owner || by.can('followups')) {
        // who may change a request reads it first, so a second send changes nothing
        await _db.runTransaction((t) async {
          if (!(await t.get(ref)).exists) t.set(ref, data);
        }, timeout: const Duration(seconds: 15));
      } else {
        // a seller may only create: the rules refuse a second write of the id
        await ref.set(data).timeout(const Duration(seconds: 15), onTimeout: () => throw RemoteError('timeout'));
      }
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }
}
