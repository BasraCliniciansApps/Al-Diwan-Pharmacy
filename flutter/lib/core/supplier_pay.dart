/// «مسدَّد للمذاخر»: the arithmetic and the record of ledger2.js lgPayForm.
library;

import 'dart:math';

import 'customers.dart' show parseAmount;
import 'js.dart';
import 'purchases.dart';

/// [net] is what was really paid; [gross] is before the discount.
typedef PayMath = ({double net, double disc, double gross, Object pct});

/// lgPayCalc and preConfirm. A typed discount ([manual]) overrides the percent
/// and records the percent it really is. Null: no amount.
PayMath? supplierPayMath({required String net, String pct = '', String disc = '', bool manual = false}) {
  final n = parseAmount(net);
  if (!(n > 0)) return null;
  final p = parseAmount(pct);
  final typed = manual ? parseAmount(disc) : (p > 0 && p < 100 ? (n * p / (100 - p) + 1e-6).floorToDouble() : double.nan);
  final d = typed > 0 ? typed : 0.0;
  final gross = n + d;
  final stored = manual && d > 0 ? (d / gross * 10000).round() / 100 : p;
  return (net: n, disc: d, gross: gross, pct: stored >= 0 ? tidy(stored) : '');
}

/// Fixed when the form opens, so a second try is the same record.
String newLedgerId(DateTime now, [Random? random]) => 'lg${now.millisecondsSinceEpoch}${(random ?? Random.secure()).nextInt(999)}';

String _iso(DateTime now) => '${now.toUtc().toIso8601String().substring(0, 23)}Z';

/// The document as lgSave writes it (`_su` is added by the writer).
Json buildSupplierPay({
  required String id,
  required DateTime now,
  required String supplier,
  required String date,
  required PayMath math,
  required String by,
  String no = '',
  String note = '',
  bool stmt = false,
}) =>
    {
      'id': id,
      'kind': 'pay',
      'createdTs': _iso(now),
      'supplier': supplier,
      'date': date,
      'gross': tidy(math.gross),
      'pct': math.pct,
      'disc': tidy(math.disc),
      'net': tidy(math.gross - math.disc),
      'by': by,
      'no': no.trim(),
      'note': note.trim(),
      'stmt': stmt,
      'upd': _iso(now),
      '_u': _iso(now),
    };

/// A payment already there with the same supplier, date and amount before
/// discount.
bool samePaymentExists(PurData data, Json pay) =>
    data.pays.any((e) => e['id'] != pay['id'] && puKey(e['supplier']) == puKey(pay['supplier']) && str(e['date']) == pay['date'] && puNum(e['gross']) == puNum(pay['gross']));
