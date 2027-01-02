import 'dart:async';
import '../core/docpages.dart';
import '../data/doc_store.dart';
import '../data/follow_store.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/barcode.dart';
import '../core/customers.dart';
import '../core/print/document.dart';
import 'print/job.dart';
import '../core/discount.dart';
import '../core/display.dart';
import '../core/js.dart';
import '../core/list_edits.dart';
import '../core/list_pay.dart';
import '../core/merge.dart';
import '../core/pricing.dart';
import '../core/roles.dart';
import '../core/sale/bill.dart';
import '../core/sale/cart.dart';
import '../core/search.dart';
import '../core/sort.dart';
import '../core/stock.dart';
import '../core/stock_filter.dart';
import '../data/cloud_writer.dart';
import '../data/image_store.dart';
import '../data/invoice_repo.dart';
import '../data/list_pay.dart';
import '../data/count_store.dart';
import '../data/expense_store.dart';
import '../data/missed.dart';
import '../data/wanted_store.dart';
import '../data/write_queue.dart';
import 'purchase_queue.dart';
import 'web/progress.dart';
import '../data/local_db.dart';
import '../data/outbox.dart';
import '../data/purchase_repo.dart';
import '../data/supplier_pay.dart';
import '../data/remote_source.dart';
import '../data/sync_engine.dart';
import 'image_queue.dart';
import 'count_apply.dart';
import 'selling.dart';

enum StockFilter { all, out, low, expiring }

/// Without a writer nothing is ever sent.
class _NoWriter implements CloudWriter {
  @override
  Future<Json> commitShared(Role by, String field, Json changes) => throw RemoteError('unavailable');
  @override
  Future<void> commitNoRound(Role by, int pid, bool on, int mt) => throw RemoteError('unavailable');
  @override
  Future<bool> commitExpense(Role by, Json expense) async => throw RemoteError('unavailable');
  @override
  Future<bool> commitFollowup(Role by, Json doc, {required bool create}) async => throw RemoteError('unavailable');
  @override
  Future<void> deleteFollowup(Role by, String id) async => throw RemoteError('unavailable');
  @override
  Future<void> commitDoctorPage(Role by, String tok, Json doc) async => throw RemoteError('unavailable');
  @override
  Future<void> deleteDoctorPage(Role by, String tok) async => throw RemoteError('unavailable');
  @override
  Future<void> deleteDoctorMiss(Role by, String tok, String key) async => throw RemoteError('unavailable');
  @override
  Future<void> deleteDoctorRequest(Role by, String id) async => throw RemoteError('unavailable');
  @override
  Future<void> commitCountDelete(Role by, String id) async => throw RemoteError('unavailable');

  @override
  Future<void> commitSnap(Role by, Json snap) async => throw RemoteError('unavailable');

  @override
  Future<void> commitSnapDelete(Role by, String id) async => throw RemoteError('unavailable');
  @override
  Future<void> commitCountList(Role by, Json list, {required bool create}) async => throw RemoteError('unavailable');
  @override
  Future<void> commitMissed(Role by, Json request) async => throw RemoteError('unavailable');
  @override
  Future<bool> commitWanted(Role by, Json request) async => throw RemoteError('unavailable');
  @override
  Future<void> deleteWanted(Role by, String id) async => throw RemoteError('unavailable');
  @override
  Future<void> commitInvoiceDelete(Role by, String invId, Json marks) async => throw RemoteError('unavailable');
  @override
  Future<void> commitItemDelete(Role by, int pid, Json entry, Json log, String logId) async => throw RemoteError('unavailable');
  @override
  Future<void> commit(List<Map<String, dynamic>> writes) async => throw RemoteError('unavailable');

  @override
  Future<PayResult> commitPayment(String invId, Json pay) async => throw RemoteError('unavailable');

  @override
  Future<void> commitEdit(List<String> reads, EditPlan plan) async => throw RemoteError('unavailable');
  @override
  Future<void> commitPurchase(Role by, List<String> reads, EditPlan plan) async => throw RemoteError('unavailable');

  @override
  Future<bool> commitSupplierPay(Role by, Json pay) async => throw RemoteError('unavailable');

  @override
  Future<ListPayOutcome> commitListPay(Role by, Json pay, Map<String, double> linked) async => throw RemoteError('unavailable');
  @override
  Future<void> commitListChange(Role by, String listId, List<String> reads, ListPlan plan) async => throw RemoteError('unavailable');
}

class AppState extends ChangeNotifier {
  /// The write side, for the few writes that do not go through the outbox.
  late final CloudWriter cloud;

  /// [cloud]'s waiting changes (data/write_queue.dart).
  late final WriteQueue queued;

  Future<Json?> _serverDoc(String path) {
    final i = path.indexOf('/');
    return remote.getDoc(path.substring(0, i), path.substring(i + 1)).timeout(const Duration(seconds: 8), onTimeout: () => throw RemoteError('timeout'));
  }

  Future<bool> _online() async {
    try {
      await remote.getDoc('pharmacy', 'metadata').timeout(const Duration(seconds: 6));
      return true;
    } on RemoteError catch (e) {
      return e.isPermission;
    } on TimeoutException {
      return false;
    }
  }

  /// The phone's own copy of a server document, by its path.
  Json? localDoc(String path) {
    final i = path.indexOf('/');
    final col = path.substring(0, i), id = path.substring(i + 1);
    Json? byId(List<Json>? list) => list?.where((x) => jsStr(x['id']) == id).firstOrNull;
    return switch (col) {
      'pharmacy_products' => engine.pub[id],
      'pharmacy_stock' => id == '_setup' ? {'on': engine.setupMode} : engine.stock[id],
      'pharmacy_cost' => id == '_meta' ? (engine.cost.isEmpty ? null : {'on': true}) : engine.cost[id],
      'pharmacy' => engine.settings,
      'pharmacy_purchases' => purchases.raw('pu', id),
      'pharmacy_suppliers' => purchases.raw('pusup', id),
      'pharmacy_ledger' => purchases.raw('pulg', id),
      'pharmacy_invoices' => byId(invoices.list),
      _ => null,
    };
  }

  AppState({
    required this.db,
    required this.remote,
    required this.auth,
    CloudWriter? writer,
    this.images,
    this.loadDrugJson,
    DateTime Function()? now,
    this.version = '',
    String project = '',
    PrintPlatform? printer,
  })  : clock = now ?? DateTime.now,
        printer = printer ?? PrintPlatform() {
    engine = SyncEngine(db: db, remote: remote, now: clock, onChanged: _schedule);
    cloud = queued = WriteQueue(writer ?? _NoWriter(), db: db, local: localDoc, fresh: _serverDoc, online: _online, role: () => role, onChanged: _schedule);
    outbox = Outbox(db: db, writer: queued, remote: remote, uid: () => role?.uid, now: clock, onChanged: _schedule, onConfirmed: engine.adopt, onPaid: () => invoices.reload(), onListSaved: _listSaved);
    outbox.purchasePlan = (intent) => purchasePlanOf(intent);
    outbox.shownDoc = (path) {
      final i = path.indexOf('/');
      final col = path.substring(0, i), id = path.substring(i + 1);
      final docs = col == 'pharmacy_products' ? engine.pub : col == 'pharmacy_stock' && id != '_setup' ? engine.stock : null;
      if (docs == null) return localDoc(path);
      final d = outbox.overlay(queued.overlay(docs, col), col)[id];
      return d == null ? null : Map<String, dynamic>.of(d);
    };
    outbox.codeCheck = (codes, exceptId) => (ready: engine.ready, taken: itemWithCode(codes, exceptId) != null);
    engine.held = () => outbox.heldPaths;
    purchases = PurchaseRepo(db: db, remote: remote, overlay: (docs, col) => queued.overlay(docs, col), onChanged: _schedule, now: clock, onDenied: () => unawaited(recheckRole().catchError((Object _) => false)));
    supplierPay = SupplierPayments(db: db, remote: remote, writer: writer ?? _NoWriter(), role: () => role, enabled: () => outbox.sellingEnabled, onChanged: _schedule);
    expenses = ExpenseStore(db: db, remote: remote, writer: writer ?? _NoWriter(), role: () => role, enabled: () => outbox.sellingEnabled, onChanged: _schedule);
    follow = FollowStore(db: db, remote: remote, writer: writer ?? _NoWriter(), role: () => role, enabled: () => outbox.sellingEnabled, onChanged: _schedule);
    docs = DocStore(db: db, remote: remote, writer: writer ?? _NoWriter(), role: () => role, enabled: () => outbox.sellingEnabled, build: _docPage, onChanged: _schedule);
    counts = CountStore(db: db, writer: writer ?? _NoWriter(), role: () => role, enabled: () => outbox.sellingEnabled, onChanged: _schedule);
    missed = MissedRequests(db: db, writer: writer ?? _NoWriter(), role: () => role, enabled: () => outbox.sellingEnabled);
    wanted = WantedStore(db: db, remote: remote, writer: writer ?? _NoWriter(), missed: missed, role: () => role, enabled: () => outbox.sellingEnabled, onChanged: _schedule);
    missed.onSent = wanted.sent;
    listPay = ListPayments(db: db, remote: remote, writer: writer ?? _NoWriter(), role: () => role, enabled: () => outbox.sellingEnabled, now: clock, onChanged: _schedule);
    invoices = InvoiceRepo(
      db: db,
      remote: remote,
      onChanged: _schedule,
      project: project,
      keep: () => (
        changing: outbox.changingInvoices,
        pending: {for (final o in outbox.ops) ...o.invoiceIds},
      ),
    );
  }

  final LocalDb db;
  final RemoteSource remote;
  final AuthSource auth;
  final ImageStore? images;
  final Future<String> Function()? loadDrugJson;
  final DateTime Function() clock;
  final String version;
  late final SyncEngine engine;
  late final Outbox outbox;

  /// stockguard.js: settings of this phone, as the web keeps them per device.
  bool sgOn = true, sgOwnOver = false;
  int sgAlert = 2;

  Future<void> loadGuard() async {
    sgOn = await db.getMeta('pref_diwanSgOn') != '0';
    sgOwnOver = await db.getMeta('pref_diwanSgOwn') == '1';
    final n = int.tryParse(await db.getMeta('pref_diwanSgAlert') ?? '');
    sgAlert = n == null || n < 0 ? 2 : n;
  }

  Future<void> setGuard({bool? on, bool? ownOver, int? alert}) async {
    sgOn = on ?? sgOn;
    sgOwnOver = ownOver ?? sgOwnOver;
    sgAlert = alert != null && alert >= 0 ? alert : sgAlert;
    await db.commit(meta: {'pref_diwanSgOn': sgOn ? '1' : '0', 'pref_diwanSgOwn': sgOwnOver ? '1' : '0', 'pref_diwanSgAlert': '$sgAlert'});
    _notify();
  }

  /// The last purchase list found to be saved after its answer was lost.
  String? savedList;

  Future<void> _listSaved(String listId) async {
    await purchases.dropDraft(listId);
    savedList = listId;
  }
  late final InvoiceRepo invoices;

  /// «الوارد»: read only, and only for who may see cost prices there.
  late final PurchaseRepo purchases;

  /// «مسدَّد للمذاخر» (manager only).
  late final SupplierPayments supplierPay;

  /// «المصروفات» (manager only): saved on the phone, sent in the background.
  late final ExpenseStore expenses;
  late final FollowStore follow;
  late final DocStore docs;
  Timer? _docTimer;

  /// A doctor's public page from what is on the phone; null until all the
  /// quantities are here, so that nothing partial is ever published.
  Map<String, dynamic>? _docPage(DocPage p, Map<String, Json> av) {
    if (!engine.ready || products.isEmpty) return null;
    final subs = engine.settings['deptSubs'];
    return buildDocPage(p.ids,
        products: _byId,
        forms: forms,
        setupMode: engine.setupMode,
        name: p.name,
        prices: p.prices,
        qty: p.qty,
        days: p.days,
        off: p.off,
        meta: p.meta,
        av: av,
        deptSubs: {if (subs is Map) for (final e in subs.entries) '${e.key}': [if (e.value is List) for (final x in e.value as List) '$x']},
        now: outbox.serverNow.millisecondsSinceEpoch);
  }
  late final WantedStore wanted;

  /// «الجرد»: lists saved on the phone, sent in the background.
  late final CountStore counts;

  /// «لم تجد المادة؟».
  late final MissedRequests missed;

  /// «تسديد» on purchase lists (manager only).
  late final ListPayments listPay;
  Map<String, Json> _stockNow = const {};
  int _seenOutbox = -1, _seenImgRev = -1;
  int _seenQueued = 0;

  /// Pictures waiting to be sent (ui/image_queue.dart), by item, and a count
  /// that changes with them.
  final Map<String, Json> pendingImg = {};
  int imgRev = 0;
  bool imgSending = false;
  Timer? imgTimer;
  bool get isDisposed => _disposed;

  /// The stock document as it will be once the unsent sales arrive.
  Json? rawStock(int id) => _stockNow['$id'];

  List<Json> _view = const [];
  Map<String, CustomerGroup> _groups = const {};
  List<Json>? _viewOf, _groupsOf;
  int _viewRevision = -1, _viewQueued = -1;

  /// Invoices as the screens show them: unsent payments already on top.
  List<Json> get invoiceView {
    _derive();
    return _view;
  }

  Map<String, CustomerGroup> get customers {
    _derive();
    if (!identical(_view, _groupsOf)) {
      _groupsOf = _view;
      _groups = cuGroups(_view);
    }
    return _groups;
  }

  /// Customers who owe, for the home badge. Not recounted while home is
  /// covered: a sale must not walk years of history.
  int owingCount({required bool visible}) => visible || _owing == null ? _owing = customers.values.where((g) => g.owed > 0).length : _owing!;
  int? _owing;

  void _derive() {
    if (identical(invoices.list, _viewOf) && outbox.revision == _viewRevision && queued.revision == _viewQueued) return;
    _viewOf = invoices.list;
    _viewRevision = outbox.revision;
    _viewQueued = queued.revision;
    // edits and removals that wait are shown as done, in the same order
    final byId = queued.overlay({for (final i in invoices.list) str(i['id']): i}, 'pharmacy_invoices');
    final list = queued.waiting.isEmpty ? invoices.list : [for (final i in invoices.list) if (byId[str(i['id'])] != null && byId[str(i['id'])]!['deleted'] != true) {...byId[str(i['id'])]!, 'id': i['id']}];
    final waiting = <String>{for (final o in outbox.ops) if (o.isPayment) ...o.invoiceIds};
    _view = waiting.isEmpty ? list : [for (final i in list) waiting.contains(i['id']) ? mergePays(i, outbox.pendingPays(str(i['id']))) : i];
  }

  /// Rebuilds the derived data now instead of on the next tick.
  void refresh() => _rebuild();

  Role? role;
  bool booting = true;
  bool loginBusy = false;
  int _busy = 0;
  String? loginError, loginCode;

  List<Json> products = const [];
  final Map<String, Json> _byId = {};
  Forms forms = Forms();
  Json pricing = defaultPricing();
  Json scan = scanCfg(null);
  int lowThreshold = 2;
  List<int> alertMonths = const [1, 3, 6];
  BarcodeIndex barcodes = BarcodeIndex(const []);
  DrugDb? _drugDb;
  final _index = <String, (String, SearchIndex)>{};

  StreamSubscription<String?>? _authSub;
  Future<void> _authQueue = Future.value();
  Timer? _rebuildTimer, _roleTimer, _hourly;

  /// Changes on every sign in/out: a slow answer for an old account is dropped.
  int _session = 0;
  Object? _seenPub, _seenStock, _seenCost, _seenSettings;
  bool _seenReady = false;
  bool _disposed = false;

  Cart? _cart;

  /// The invoice being built; kept while moving between screens.
  Cart get cart {
    final c = _cart ??= Cart(Bill(), this.saleEnv());
    c.env = this.saleEnv();
    return c;
  }

  /// A sale is being stored or waited for.
  bool issuing = false;

  /// The sale is stored on the phone: the bill it came from is finished.
  void billStored(Bill bill) {
    if (identical(bill, _cart?.bill)) _cart!.clear();
  }

  /// Runs a user action with the gold progress line.
  Future<T> busy<T>(Future<T> Function() f) async {
    _busy++;
    _notify();
    try {
      return await f();
    } catch (_) {
      reportOp(OpEnd.failed);
      rethrow;
    } finally {
      _busy--;
      _notify();
    }
  }

  bool can(String p) => role?.can(p) ?? false;
  bool get isOwner => role?.owner ?? false;
  bool get seesStock => role?.seesStock ?? false;
  bool get ready => engine.ready;

  /// Gold line: user-pressed actions and the first load only.
  bool get showProgress => _busy > 0 || loginBusy || (role != null && !engine.ready && engine.loading);

  DateTime get today => clock();

  /// «وارد جديد»'s view (purchase2.js puView): the quick table, the web's
  /// first, or the cards. Kept on this phone, as the web keeps it.
  String purchaseView = 'table';

  Future<void> loadPurchaseView() async {
    final v = await db.getDevice('pu_view');
    if ((v == 'cards' || v == 'table') && v != purchaseView) {
      purchaseView = v!;
      notifyListeners();
    }
  }

  void setPurchaseView(String v) {
    purchaseView = v;
    notifyListeners();
    unawaited(db.setDevice('pu_view', v));
  }

  void start() {
    _authQueue = outbox.load().then((_) => queued.load()).then((_) => supplierPay.load()).then((_) => listPay.load()).then((_) => loadGuard()).then((_) => missed.load()).then((_) => expenses.load()).then((_) => follow.load()).then((_) => docs.load()).then((_) => wanted.load()).then((_) => counts.load()).then((_) => loadImages()).catchError((Object _) {});
    _authSub = auth.uidChanges.listen((uid) {
      _authQueue = _authQueue.then((_) => _onUid(uid)).catchError((Object e) {
        booting = false;
        _notify();
      });
    });
    _startHourly();
  }

  void _startHourly() {
    _hourly?.cancel();
    _hourly = Timer.periodic(const Duration(hours: 1), (_) {
      if (role != null && !engine.loading && clock().millisecondsSinceEpoch - engine.lastFull > reconcileMs) {
        unawaited(engine.resume());
      }
    });
  }

  Future<void> loadReference() async {
    final load = loadDrugJson;
    if (load == null) return;
    try {
      final json = await compute(jsonDecode, await load());
      _drugDb = DrugDb(json as Map);
      _index.clear();
      _warm();
      _notify();
    } catch (_) {
      // search still works without the reference words
    }
  }

  Future<void> _onUid(String? uid) async {
    _session++;
    outbox.userChanged();
    if (_cart != null && (uid == null || uid != role?.uid)) _cart = null;
    await purchases.stop();
    if (uid == null) {
      _roleTimer?.cancel();
      await expenses.forget();
      await follow.forget();
      await wanted.forget();
      await invoices.stop();
      if (await db.getMeta('uid') != null) {
        await engine.wipe();
      } else {
        await engine.stop();
      }
      role = null;
      booting = false;
      _rebuild();
      return;
    }
    final last = await db.getMeta('uid');
    if (last != null && last != uid) await engine.wipe();
    await db.commit(meta: {'uid': uid});
    final cached = uid == ownerUid ? null : await _cachedRole(uid);
    final r = cached ?? await _resolveRole(uid);
    if (r == null) return;
    await purchases.setRole(r);
    role = r;
    booting = false;
    loginError = loginCode = null;
    _notify();
    unawaited(engine.start(r));
    unawaited(outbox.pump());
    unawaited(expenses.send());
    unawaited(follow.send());
    unawaited(wanted.send());
    unawaited(counts.send());
    unawaited(missed.flush());
    unawaited(queued.flush().catchError((Object _) {}));
    unawaited(supplierPay.flush().catchError((Object _) {}));
    unawaited(listPay.flush().catchError((Object _) {}));
    unawaited(invoices.start(r));
    // A saved role opens the app at once; a disabled account is still signed
    // out and wiped when the server answers.
    if (cached != null) unawaited(recheckRole().catchError((Object _) => false));
  }

  Future<Role?> _cachedRole(String uid) async {
    final saved = await db.getMeta('role');
    if (saved == null) return null;
    final c = jsonDecode(saved) as Map;
    return c['uid'] == uid ? Role.fromDoc(uid, c) : null;
  }

  /// Null: the account was refused, or another sign in/out happened meanwhile.
  Future<Role?> _resolveRole(String uid) async {
    if (uid == ownerUid) return Role.owner(uid);
    final session = _session;
    try {
      final doc = await remote.getDoc('pharmacy_users', uid).timeout(const Duration(seconds: 6));
      if (session != _session) return null;
      if (doc == null || doc['active'] == false) {
        loginError = doc != null ? 'هذا الحساب معطّل. راجع المدير.' : 'هذا الحساب غير مفعّل في النظام. راجع المدير.';
        loginCode = null;
        await purchases.stop();
        await engine.wipe();
        role = null;
        booting = false;
        await auth.signOut();
        _rebuild();
        return null;
      }
      final r = Role.fromDoc(uid, doc);
      await db.commit(meta: {'role': jsonEncode(r.toJson())});
      return r;
    } catch (_) {
      if (session != _session) return null;
      final cached = await _cachedRole(uid);
      if (cached != null) return cached;
      _roleTimer?.cancel();
      _roleTimer = Timer(const Duration(seconds: 20), () => unawaited(recheckRole()));
      return Role.provisional(uid);
    }
  }

  /// Re-reads a staff role; restarts the sync when it changed.
  Future<bool> recheckRole() async {
    final current = role;
    if (current == null || current.owner) return false;
    final r = await _resolveRole(current.uid);
    if (r == null || role?.uid != current.uid) return true;
    if (r.sameAs(current)) return false;
    await purchases.setRole(r);
    role = r;
    _notify();
    unawaited(invoices.start(r));
    await engine.start(r);
    unawaited(outbox.pump());
    return true;
  }

  Future<void> resume() async {
    if (role == null) return;
    _startHourly();
    unawaited(outbox.pump());
    unawaited(expenses.send());
    unawaited(follow.send());
    unawaited(wanted.send());
    unawaited(counts.send());
    unawaited(missed.flush());
    unawaited(queued.flush().catchError((Object _) {}));
    unawaited(invoices.resume());
    unawaited(supplierPay.check().then((_) => supplierPay.flush(), onError: (Object _) {}));
    unawaited(listPay.check().then((_) => listPay.flush(), onError: (Object _) {}));
    if (!await recheckRole() && role != null) await engine.resume();
  }

  void pause() {
    _hourly?.cancel();
    onPause?.call();
  }

  /// Set by background.dart.
  void Function()? onPause;

  /// How many saves of this account are still to go up by themselves. Refused
  /// ones and those the user must check are not counted.
  int get waitingUploads {
    final me = role?.uid;
    if (me == null || !outbox.sellingEnabled) return 0;
    bool clean(Object? error) => str(error).isEmpty;
    return outbox.ops.where((o) => o.uid == me && !o.failed && o.kind != 'edit' && !outbox.isStale(o)).length +
        queued.waiting.where((q) => q['uid'] == me && clean(q['error'])).length +
        supplierPay.queue.waiting.where((q) => clean(q['error'])).length +
        listPay.queue.waiting.where((q) => clean(q['error'])).length +
        missed.waiting.where((w) => w['uid'] == me).length +
        (expenses.refused ? 0 : expenses.waiting.where((w) => w['uid'] == me).length) +
        (follow.refused ? 0 : follow.waiting.where((w) => w['uid'] == me).length) +
        (counts.refused ? 0 : counts.waiting.where((w) => w['uid'] == me).length);
  }

  /// Sends what waits and says whether nothing is left: the background worker's
  /// one run, which ends after [limit] either way.
  Future<bool> uploadNow({Duration limit = const Duration(seconds: 45), Duration step = const Duration(seconds: 1)}) async {
    final end = DateTime.now().add(limit);
    await _authQueue;
    while (DateTime.now().isBefore(end)) {
      if (role != null && engine.ready) {
        try {
          await outbox.pump();
          await queued.flush();
          await supplierPay.flush();
          await listPay.flush();
          await missed.flush();
          await expenses.send();
          await follow.send();
          await wanted.send();
          await counts.send();
        } catch (_) {
          // tried again below, or on the next run
        }
        if (waitingUploads == 0) return true;
      } else if (!booting && role == null) {
        return true; // signed out: nothing can be sent
      }
      await Future<void>.delayed(step);
    }
    return role != null && engine.ready && waitingUploads == 0;
  }

  Future<void> login(String user, String password) async {
    var email = user.trim();
    loginError = loginCode = null;
    if (email.isEmpty || password.isEmpty) {
      loginError = 'أدخل اسم المستخدم (أو البريد) وكلمة المرور';
      _notify();
      return;
    }
    loginBusy = true;
    _notify();
    try {
      if (!email.contains('@')) {
        final doc = await remote.getDoc('pharmacy_logins', loginKey(email)).timeout(const Duration(seconds: 15), onTimeout: () => throw RemoteError('timeout'));
        email = str(doc?['email']);
        if (email.isEmpty) throw RemoteError('username-not-found');
      }
      await auth.signIn(email, password);
    } on RemoteError catch (e) {
      loginCode = e.code;
      if (e.code == 'network-request-failed') {
        loginError = 'تعذّر الاتصال بالخادم. تحقق من الإنترنت وأعد المحاولة.';
      } else if (const ['unavailable', 'timeout', 'deadline-exceeded'].contains(e.code)) {
        loginError = 'لا يوجد اتصال بالإنترنت. تسجيل الدخول الجديد يحتاج اتصالاً (لمرة واحدة فقط).';
      } else {
        loginError = 'بيانات الدخول غير صحيحة';
      }
    } catch (e) {
      loginError = 'تعذّر الاتصال بالخادم. تحقق من الإنترنت وأعد المحاولة.';
      loginCode = 'unknown';
    } finally {
      loginBusy = false;
      _notify();
    }
  }

  Future<void> logout() async {
    _busy++;
    _notify();
    try {
      _roleTimer?.cancel();
      _session++;
      outbox.userChanged();
      await invoices.stop();
      await purchases.stop();
      _cart = null;
      await engine.wipe();
      try {
        await auth.signOut().timeout(const Duration(seconds: 4));
      } catch (_) {}
      role = null;
      _rebuild();
    } finally {
      _busy--;
      _notify();
    }
  }

  Future<bool> fullReload() async {
    _busy++;
    _notify();
    try {
      final catalogue = await engine.fullReload();
      return await invoices.fullReload() && catalogue;
    } finally {
      _busy--;
      _notify();
    }
  }

  // ---- derived data ----
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  int _sendingWas = 0, _failedWas = 0;

  /// A queued write given up by hand is not one that arrived.
  void forgetQueue() => _sendingWas = 0;

  /// Reports what the queue did by itself: all sent, or one refused.
  void _watchQueue() {
    final ops = outbox.ops;
    final failed = ops.where((o) => o.failed).length, sending = ops.length - failed;
    if (role != null) {
      if (failed > _failedWas) {
        reportOp(OpEnd.failed);
      } else if (_sendingWas > 0 && ops.isEmpty) {
        reportOp(OpEnd.ok);
      }
    }
    _failedWas = role == null ? 0 : failed;
    _sendingWas = role == null ? 0 : sending;
  }

  void _schedule() {
    if (_disposed) return;
    _watchQueue();
    // a count typed earlier may go to the stock now
    if (counts.toApply.isNotEmpty) scheduleMicrotask(() => unawaited(applyCounts().then((_) {}, onError: (Object _) {})));
    _rebuildTimer ??= Timer(const Duration(milliseconds: 60), _rebuild);
  }

  void _rebuild() {
    _rebuildTimer?.cancel();
    _rebuildTimer = null;
    final s = engine.settings;
    if (!identical(s, _seenSettings)) {
      pricing = normPricingCfg(s['pricingCfg']);
      forms = Forms(s['formCfg']);
      scan = scanCfg(s['scan']);
      lowThreshold = s['lowStockThreshold'] is num ? (s['lowStockThreshold'] as num).toInt() : 2;
      final m = s['alertMonths'];
      alertMonths = m is List && m.length == 3 ? [for (final x in m) intOf(x)] : const [1, 3, 6];
    }
    final dataChanged = outbox.revision != _seenOutbox ||
        queued.revision != _seenQueued ||
        imgRev != _seenImgRev ||
        !identical(engine.pub, _seenPub) ||
        !identical(engine.stock, _seenStock) ||
        !identical(engine.cost, _seenCost) ||
        !identical(s, _seenSettings) ||
        engine.ready != _seenReady;
    _seenSettings = s;
    if (dataChanged) {
      _seenPub = engine.pub;
      _seenStock = engine.stock;
      _seenCost = engine.cost;
      _seenReady = engine.ready;
      _seenOutbox = outbox.revision;
      if (_seenQueued != queued.revision) purchases.reoverlay();
      _seenQueued = queued.revision;
      _seenImgRev = imgRev;
      // unsent sales are counted on top of the cache, never written into it
      final pub = outbox.overlay(queued.overlay(engine.pub, 'pharmacy_products'), 'pharmacy_products');
      _stockNow = outbox.overlay(queued.overlay(engine.stock, 'pharmacy_stock'), 'pharmacy_stock');
      // Never show partial quantities.
      products = engine.ready ? mergeProducts(pub, _stockNow, engine.cost) : const [];
      // a picture taken on this phone shows at once, before it is sent (catalog.js localPut)
      if (pendingImg.isNotEmpty) {
        products = [
          for (final p in products)
            if (pendingImg[jsStr(p['id'])] case final e? when str(p['img']) != str(e['url'])) {...p, 'img': e['url']} else p,
        ];
      }
      _byId
        ..clear()
        ..addAll({for (final p in products) jsStr(p['id']): p});
      // a change of stock or price reaches the doctors' pages after a quiet moment
      if (docs.pages.isNotEmpty && role?.owner == true) {
        _docTimer?.cancel();
        _docTimer = Timer(const Duration(seconds: 6), () => unawaited(docs.sync()));
      }
      barcodes = BarcodeIndex(products);
      _warm();
    }
    _notify();
  }

  Json? product(String id) => _byId[id];

  // ---------- printing ----------
  PrintPlatform printer;

  /// Written in the web app only; the phone reads it with the other settings.
  InvMeta get invMeta => InvMeta.of(engine.settings['invMeta']);

  /// Signature and stamp of the A4 sheet: pictures that stay on this phone, as
  /// the web keeps them in the browser.
  Uint8List? signature, stamp;

  Future<void> loadSigns() async {
    Future<Uint8List?> read(String k) async {
      final v = await db.getDevice(k);
      return v == null || v.isEmpty ? null : base64Decode(v);
    }

    signature = await read('inv_sig');
    stamp = await read('inv_stamp');
    notifyListeners();
  }

  Future<void> setSign({required bool isStamp, Uint8List? bytes}) async {
    await db.setDevice(isStamp ? 'inv_stamp' : 'inv_sig', bytes == null ? '' : base64Encode(bytes));
    if (isStamp) {
      stamp = bytes;
    } else {
      signature = bytes;
    }
    notifyListeners();
  }

  Future<PrintSettings> printSettings() async {
    final a4 = await db.getDevice('print_a4'), width = await db.getDevice('print_width'), first = await db.getDevice('print_preview');
    Future<PrinterDevice?> device(String k) async {
      final key = await db.getDevice(k);
      return key == null || key.isEmpty ? null : PrinterDevice(key, await db.getDevice('${k}_name') ?? key);
    }

    return PrintSettings(a4: a4 == '1', width: width == '384' ? 384 : 576, previewFirst: first == '1', bt: await device('print_bt'), usb: await device('print_usb'));
  }

  Future<void> savePrintSettings(PrintSettings v) async {
    await db.setDevice('print_a4', v.a4 ? '1' : '0');
    await db.setDevice('print_width', '${v.width}');
    await db.setDevice('print_preview', v.previewFirst ? '1' : '0');
    for (final (k, d) in [('print_bt', v.bt), ('print_usb', v.usb)]) {
      if (d == null) continue;
      await db.setDevice(k, d.key);
      await db.setDevice('${k}_name', d.name);
    }
  }

  Future<String?> pref(String key) => db.getMeta('pref_$key');
  Future<void> setPref(String key, String value) => db.commit(meta: {'pref_$key': value});

  /// The item other than [exceptId], archived ones too, that has one of
  /// [codes] in the phone's catalogue.
  Json? itemWithCode(List<String> codes, int exceptId) {
    final keys = {for (final c in codes) ...barcodeKeys(c)};
    for (final e in engine.pub.entries) {
      if (e.key != '$exceptId' && barcodesOf(e.value).any((b) => barcodeKeys(b).any(keys.contains))) return e.value;
    }
    return null;
  }

  /// Widget tests: show the given documents without a cloud or a database.
  @visibleForTesting
  void seed(Role r, {Map<String, Json> pub = const {}, Map<String, Json> stock = const {}, Map<String, Json> cost = const {}, Json? settings}) {
    role = r;
    booting = false;
    engine
      ..pub = pub
      ..stock = stock
      ..cost = cost
      ..settings = settings ?? {}
      ..ready = true;
    if (r.can('purchases')) unawaited(purchases.setRole(r));
    _rebuild();
  }

  SearchIndex indexOf(Json p) {
    final key = jsStr(p['id']);
    final sig = '${p['name']}|${p['brand']}|${p['details']}|${p['meta']}|${p['category']}|${p['extraCategories']}|${p['keywords']}|${p['activeIngredient']}|${p['barcode']}|${p['barcodes']}';
    final hit = _index[key];
    if (hit != null && hit.$1 == sig) return hit.$2;
    final x = SearchIndex(p, _drugDb);
    _index[key] = (sig, x);
    return x;
  }

  Timer? _warmTimer;

  /// Builds the search index in small slices so typing is fast.
  void _warm() {
    _warmTimer?.cancel();
    var i = 0;
    final list = products;
    void step() {
      if (_disposed || !identical(list, products)) return;
      final end = i + 150 < list.length ? i + 150 : list.length;
      for (; i < end; i++) {
        indexOf(list[i]);
      }
      if (i < list.length) _warmTimer = Timer(const Duration(milliseconds: 8), step);
    }

    if (list.isNotEmpty) _warmTimer = Timer(const Duration(milliseconds: 100), step);
  }

  /// data.js getFiltered: non-archived, by score while searching, else by sort.
  /// [archived]: the archived items too (the web's searches over every product, as lgrSearchInput).
  /// The stock list's filters: they stay while the app is open (data.js keeps
  /// them while its page is).
  final stockFilters = StockFilters();

  List<Json> search(String query, {StockFilter filter = StockFilter.all, String sort = '', bool archived = false, bool Function(Json p)? where}) {
    final qNorm = normSearch(query);
    final qTokens = qNorm.isEmpty ? const <String>[] : qNorm.split(' ');
    final t = today;
    final scored = <(Json, int)>[];
    for (final p in products) {
      if (!archived && truthy(p['arch'])) continue;
      if (filter == StockFilter.out && isInStock(p)) continue;
      if (filter == StockFilter.low && !isLowStock(p, lowThreshold)) continue;
      if (filter == StockFilter.expiring && alertKinds(p, alertMonths, lowThreshold, t)['m6'] != true) continue;
      if (where != null && !where(p)) continue;
      final s = qTokens.isEmpty ? 1 : searchScore(indexOf(p), qNorm, qTokens);
      if (s > 0) scored.add((p, s));
    }
    if (qTokens.isNotEmpty) {
      return [for (final x in stableSorted(scored, (a, b) => b.$2 - a.$2)) x.$1];
    }
    final out = [for (final x in scored) x.$1];
    final f = sorts[sort];
    return f == null ? out : stableSorted(out, f.cmp);
  }

  ({int out, int low, int expiring, int alerts}) kpis() {
    final t = today;
    var out = 0, low = 0, alerts = 0;
    for (final p in products) {
      if (!truthy(p['arch']) && !isInStock(p)) out++;
      if (isLowStock(p, lowThreshold)) low++;
      if (alertKinds(p, alertMonths, lowThreshold, t)['any'] == true) alerts++;
    }
    return (out: out, low: low, expiring: getExpiringProducts(products, t).length, alerts: alerts);
  }

  @override
  void dispose() {
    _docTimer?.cancel();
    _disposed = true;
    _authSub?.cancel();
    _rebuildTimer?.cancel();
    _roleTimer?.cancel();
    _hourly?.cancel();
    imgTimer?.cancel();
    _warmTimer?.cancel();
    outbox.close();
    expenses.close();
    follow.close();
    wanted.close();
    counts.close();
    missed.close();
    queued.close();
    supplierPay.queue.close();
    listPay.queue.close();
    unawaited(invoices.stop());
    unawaited(engine.stop());
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
