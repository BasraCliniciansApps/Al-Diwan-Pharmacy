// «صفحات الأطباء» with or without a connection (docpages.js docPg): what the
// manager chose is kept on the phone, shown at once and published when the
// server answers. The public page itself is always written whole.
import 'dart:async';
import 'dart:convert';

import '../core/docpages.dart';
import '../core/js.dart';
import '../core/roles.dart';
import 'cloud_writer.dart';
import 'local_db.dart';
import 'remote_source.dart';

class DocPage {
  DocPage(this.tok, {this.name = '', this.prices = false, this.qty = false, this.days = 7, this.off = false, List<String>? ids, Map<String, Json>? meta, this.upd = 0, this.sent = '', this.dirty = false, this.isNew = false, this.rev = 0, this.seen = 0})
      : ids = ids ?? [],
        meta = meta ?? {};
  final String tok;
  String name, sent;
  bool prices, qty, off, dirty, isNew;
  int days, upd, rev, seen;
  List<String> ids;

  /// What the page already says of each item: kept when it is written again.
  Map<String, Json> meta;

  Json toJson() => {'name': name, 'prices': prices, 'qty': qty, 'days': days, 'off': off, 'ids': ids, 'meta': meta, 'upd': upd, 'sent': sent, 'dirty': dirty, 'isNew': isNew, 'rev': rev, 'seen': seen};

  static DocPage of(String tok, Map m) => DocPage(tok,
      name: str(m['name']),
      prices: m['prices'] == true,
      qty: m['qty'] == true,
      days: cleanDocDays(m['days']),
      off: m['off'] == true,
      ids: [for (final x in (m['ids'] as List? ?? const [])) '$x'],
      meta: _maps(m['meta']),
      upd: intOf(m['upd']),
      sent: str(m['sent']),
      dirty: m['dirty'] == true,
      isNew: m['isNew'] == true,
      rev: intOf(m['rev']),
      seen: intOf(m['seen']));

  /// The settings and items as the server has them.
  void adopt(Json cloud) {
    final cfg = cloud['cfg'] is Map ? cloud['cfg'] as Map : const {};
    name = str(cloud['name']);
    prices = cfg['prices'] == true;
    qty = cfg['qty'] == true;
    days = cleanDocDays(cfg['days']);
    off = cloud['off'] == true;
    ids = _maps(cloud['items']).keys.toList();
  }
}

Map<String, Json> _maps(Object? v) => {if (v is Map) for (final e in v.entries) if (e.value is Map) '${e.key}': (e.value as Map).cast<String, dynamic>()};

/// Builds the public page from the items now on the phone; null: they are not
/// all here yet, so nothing may be published.
typedef DocBuild = Map<String, dynamic>? Function(DocPage page, Map<String, Json> av);

enum DocSend { sent, same, waiting, refused, lost }

class DocStore {
  DocStore({required this.db, required this.remote, required this.writer, required this.role, required this.enabled, required this.build, required this.onChanged});
  final LocalDb db;
  final RemoteSource remote;
  final CloudWriter writer;
  final Role? Function() role;

  /// The write switch.
  final bool Function() enabled;
  final DocBuild build;
  final void Function() onChanged;

  static const _key = 'docpages';

  /// In the order they were made.
  Map<String, DocPage> pages = {};

  /// {pid: {m: 1 المذخر | 0 الصيدلية, so: [pid]}}, for every page.
  Map<String, Json> av = {};
  String template = docShareTemplate;
  Future<void>? _loaded;
  Future<Object?> _chain = Future.value();

  Role? get _me => role()?.owner == true ? role() : null;

  Future<void> load() => _loaded ??= () async {
        final saved = await db.getDevice(_key);
        if (saved == null || saved.isEmpty) return;
        final m = (jsonDecode(saved) as Map).cast<String, dynamic>();
        pages = {for (final e in _maps(m['pages']).entries) e.key: DocPage.of(e.key, e.value)};
        av = _maps(m['av']);
        requests = [for (final x in (m['requests'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
        if (str(m['template']).isNotEmpty) template = str(m['template']);
        onChanged();
      }();

  Future<void> save() => db.setDevice(_key, jsonEncode({'pages': {for (final p in pages.values) p.tok: p.toJson()}, 'av': av, 'template': template, 'requests': requests}));

  /// «تنبيهات الأطباء»: what doctors asked for, the most asked first; as read last.
  List<Json> requests = [];

  Future<bool> refreshRequests() async {
    await load();
    if (_me == null) return false;
    try {
      final got = await remote.fetchWhere('pharmacy_search_misses', 'dr', 1).timeout(const Duration(seconds: 20));
      requests = [
        for (final d in got)
          if (d.data['kind'] != 'r' && d.data['kind'] != 'rs')
            {'id': d.id, 'name': str(d.data['name']), 'note': str(d.data['note']), 'qty': intOf(d.data['qty']), 'kind': str(d.data['kind']), 'count': intOf(d.data['count']) < 1 ? 1 : intOf(d.data['count']), 'at': str(d.data['lastAt'])}
      ]..sort((a, b) {
          final n = (b['count'] as int).compareTo(a['count'] as int);
          return n != 0 ? n : (b['at'] as String).compareTo(a['at'] as String);
        });
      await save();
      onChanged();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> deleteRequests(List<String> ids) async {
    final me = _me;
    if (me == null || !enabled()) return false;
    try {
      for (final id in ids) {
        await writer.deleteDoctorRequest(me, id);
        requests.removeWhere((r) => r['id'] == id);
      }
      await save();
      onChanged();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// One cloud operation at a time.
  Future<T> _next<T>(Future<T> Function() job) {
    final run = _chain.then((_) => job(), onError: (_) => job());
    _chain = run.then<Object?>((_) => null, onError: (_) => null);
    return run;
  }

  /// False: no answer, what is on the phone stays.
  Future<bool> refresh() => _next(() async {
        await load();
        if (_me == null) return false;
        try {
          final cloud = <String, Json>{};
          String? after;
          while (true) {
            final page = await remote.fetchPage('doctor_pages', after, 100).timeout(const Duration(seconds: 20));
            for (final d in page) {
              cloud[d.id] = d.data;
            }
            if (page.length < 100) break;
            after = page.last.id;
          }
          for (final e in cloud.entries) {
            final p = pages.putIfAbsent(e.key, () => DocPage(e.key));
            p.meta = _maps(e.value['items']);
            _adoptReasons(p.meta);
            if (!p.dirty) {
              p.adopt(e.value);
              p.upd = intOf(e.value['upd']);
              p.sent = docSignature(e.value.cast<String, dynamic>()..remove('_su'));
            }
            p.isNew = false;
          }
          pages.removeWhere((tok, p) => !cloud.containsKey(tok) && !p.isNew);
          await save();
          onChanged();
          return true;
        } catch (_) {
          return false;
        }
      });

  // what another device published: «من المذخر» and the substitutes shown
  void _adoptReasons(Map<String, Json> meta) {
    for (final e in meta.entries) {
      if (av.containsKey(e.key)) continue;
      if (e.value['s'] == 'nosup') av[e.key] = {'m': 1};
    }
  }

  Future<String> create(String name) async {
    await load();
    final tok = newDocToken();
    pages[tok] = DocPage(tok, name: name.trim(), dirty: true, isNew: true, rev: 1);
    await save();
    onChanged();
    return tok;
  }

  /// A change to one page, kept at once. [send] publishes it in the background.
  Future<void> change(String tok, void Function(DocPage p) edit, {bool send = true}) async {
    final p = pages[tok];
    if (p == null) return;
    edit(p);
    p.dirty = true;
    p.rev++;
    await save();
    onChanged();
    if (send) unawaited(publish(tok));
  }

  Future<void> setTemplate(String text) async {
    template = text.trim().isEmpty ? docShareTemplate : text;
    await save();
  }

  /// docAvSet: why an item is out, and what is offered instead.
  Future<void> setReason(String pid, {int? m, bool keepM = false, List<String>? so, bool keepSo = true}) async {
    final cur = {...?av[pid]};
    if (!keepM) cur['m'] = m ?? -1;
    if (!keepSo) {
      if (so == null) {
        cur.remove('so');
      } else {
        cur['so'] = so.where((x) => x != pid).toSet().take(3).toList();
      }
    }
    av[pid] = cur;
    await save();
    onChanged();
    unawaited(sync());
  }

  Future<DocSend> publish(String tok) => _next(() => _publish(tok));

  Future<DocSend> _publish(String tok) async {
    await load();
    final me = _me, p = pages[tok];
    if (me == null || p == null) return DocSend.waiting;
    if (!enabled()) return DocSend.waiting;
    try {
      final cloud = await remote.getDoc('doctor_pages', tok).timeout(const Duration(seconds: 20));
      if (cloud == null && !p.isNew) {
        pages.remove(tok); // deleted from another device
        await save();
        onChanged();
        return DocSend.lost;
      }
      if (cloud != null) {
        p.meta = _maps(cloud['items']);
        _adoptReasons(p.meta);
        if (!p.dirty && intOf(cloud['upd']) > p.upd) p.adopt(cloud);
      }
      final rev = p.rev, doc = build(p, av);
      if (doc == null) return DocSend.waiting;
      final items = doc['items'] as Map, sign = docSignature(doc);
      if (!p.dirty && sign == p.sent) return DocSend.same;
      // never empty a page on its own: a list half read would do exactly that
      final had = cloud == null ? 0 : _maps(cloud['items']).length;
      if (!p.dirty && had - items.length >= 2 && had - items.length > had * 0.2) return DocSend.refused;
      if (utf8.encode(jsonEncode(doc)).length > docMaxBytes) return DocSend.refused;
      await writer.commitDoctorPage(me, tok, doc);
      p.meta = _maps(items);
      p.sent = sign;
      p.upd = intOf(doc['upd']);
      p.isNew = false;
      if (p.rev == rev) p.dirty = false;
      await save();
      onChanged();
      return DocSend.sent;
    } on RemoteError catch (e) {
      return e.code == 'permission-denied' || e.code == 'invalid-argument' ? DocSend.refused : DocSend.waiting;
    } on TimeoutException {
      return DocSend.waiting;
    }
  }

  /// What is waiting, and what the stock or the prices have changed since.
  Future<void> sync() async {
    await load();
    if (_me == null || !enabled()) return;
    for (final p in pages.values.toList()) {
      if (!p.dirty) {
        if (p.off) continue;
        final doc = build(p, av);
        if (doc == null || docSignature(doc) == p.sent) continue;
      }
      if (await publish(p.tok) == DocSend.waiting) return;
    }
  }

  /// Needs the server: a page is not gone while its link still answers.
  Future<bool> delete(String tok, {bool withMisses = true}) => _next(() async {
        final me = _me, p = pages[tok];
        if (me == null || p == null || !enabled()) return false;
        try {
          if (withMisses && !p.isNew) {
            for (final m in await _fetchMisses(tok)) {
              await writer.deleteDoctorMiss(me, tok, str(m['key']));
            }
          }
          if (!p.isNew) await writer.deleteDoctorPage(me, tok);
          pages.remove(tok);
          await save();
          onChanged();
          return true;
        } catch (_) {
          return false;
        }
      });

  Future<List<Json>> _fetchMisses(String tok) async {
    final got = await remote.fetchPage('doctor_pages/$tok/misses', null, 500).timeout(const Duration(seconds: 20));
    return [for (final d in got) {'key': d.id, 'name': str(d.data['name']), 'count': intOf(d.data['count']) < 1 ? 1 : intOf(d.data['count']), 'day': str(d.data['day'])}]
      ..sort((a, b) {
        final n = (b['count'] as int).compareTo(a['count'] as int);
        return n != 0 ? n : (b['day'] as String).compareTo(a['day'] as String);
      });
  }

  /// Null: no answer.
  Future<List<Json>?> misses(String tok) async {
    if (_me == null) return null;
    try {
      return await _fetchMisses(tok);
    } catch (_) {
      return null;
    }
  }

  Future<bool> deleteMisses(String tok, List<String> keys) async {
    final me = _me;
    if (me == null || !enabled()) return false;
    try {
      for (final k in keys) {
        await writer.deleteDoctorMiss(me, tok, k);
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
