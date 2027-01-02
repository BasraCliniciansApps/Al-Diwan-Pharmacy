// «المطلوبة»: what customers asked for and did not find (followups.js, the
// pharmacy_missed part): the items, who waits for a call, the doctors, the
// numbers and the 30-day trials.
part of 'followups.dart';

String _times(int n) => n == 1 ? 'مرة واحدة' : (n == 2 ? 'مرتين' : (n >= 3 && n <= 10 ? '${fmtNum(n)} مرات' : '${fmtNum(n)} مرة'));

const _periods = [(30, 'آخر 30 يوماً'), (90, 'آخر 90 يوماً'), (0, 'كل الفترات')];

Color _verdictColor(Verdict v) => v == Verdict.provide ? _good : (v == Verdict.watch ? _wait : _mute);

/// What the screen and its pages read: the requests and how names join.
class _WantedData {
  _WantedData(this.s, this.aliases) : names = catalogueNames(s);
  final AppState s;
  final Map<String, WantedAlias> aliases;
  final Map<String, int> names;

  List<Json> get records => s.wanted.records;
  Json? product(int? pid) => pid == null ? null : s.product('$pid');
  String name(WantedGroup g) {
    final p = product(g.pid);
    return p == null ? g.name : s.forms.dispName(p);
  }

  List<WantedGroup> groups(int period) => wantedGroups(records, period: period, today: s.today, byName: names, aliases: aliases, price: (id) => num0(product(id)?['price']));

  List<Json> rowsOf(String key) => [for (final r in records) if (wantedCanon(r, names, aliases).key == key) r];

  /// [label, colour] of what the stock holds of it now.
  (String, Color) state(int? pid) {
    final p = product(pid);
    if (p == null) return ('غير مسجلة بالكتالوج', _mute);
    return isInStock(p) ? ('متوفرة الآن', _good) : ('غير متوفرة', _bad);
  }

  /// A change stamped as the web's records are.
  Json stamped(Json r) => {...r, '_u': '${s.outbox.serverNow.toUtc().toIso8601String().substring(0, 23)}Z'};
}

Future<bool> _sureWanted(BuildContext context, String title, String text, String confirm, [SheetKind kind = SheetKind.danger]) async =>
    await webSheet(context, kind: kind, title: title, text: text, confirm: confirm, cancel: 'إلغاء') == 'ok' && context.mounted;

Future<void> _register(BuildContext context, {int? pid, String typed = ''}) async {
  final s = AppScope.read(context);
  final sent = await Navigator.push<bool>(context, MaterialPageRoute<bool>(builder: (_) => MissedPage(pid: pid, typed: typed, doctors: wantedDoctorNames(s.wanted.records))));
  if (sent == null || !context.mounted) return;
  webToast(context, sent ? 'تم تسجيل الطلب' : 'حُفظ على هذا الهاتف فقط، ويُرفع عند توفر الاتصال');
}

Widget _chip(String t, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(20)),
      child: Text(t, style: css(11, FontWeight.w800, c, 16)),
    );

Widget _periodField(int now, ValueChanged<int> to) => Builder(
      builder: (at) => GestureDetector(
        key: const Key('fw-period'),
        onTap: () async {
          dropFrom(at);
          final v = await dropList<String>(at, [for (final p in _periods) ('${p.$1}', p.$2)], '$now', 'fw-period-o');
          if (v != null) to(int.parse(v.$1));
        },
        child: Container(
          height: 44,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: _card(),
          child: Row(children: [
            Expanded(child: Text(_periods.firstWhere((p) => p.$1 == now).$2, style: css(13, FontWeight.w700, navy, 20))),
            const WebIc('lu_chevron_down', size: 16, color: _mute),
          ]),
        ),
      ),
    );

/// A row: a round count or mark, up to three lines, and a word at the end.
Widget _wRow(Key key, {String mark = '', String? icon, required Color color, required String title, required List<Widget> lines, Widget? end, required VoidCallback onTap}) => GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: _card(),
        child: Row(children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: color.withValues(alpha: .1), shape: BoxShape.circle),
            child: icon != null ? WebIc(icon, size: 16, color: color) : Text(mark, style: css(13, FontWeight.w800, color, 18)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14, FontWeight.w800, navy, 20)),
              ...lines,
            ]),
          ),
          if (end != null) ...[const SizedBox(width: 8), end],
        ]),
      ),
    );

class _Wanted extends StatefulWidget {
  const _Wanted();
  @override
  State<_Wanted> createState() => _WantedState();
}

class _WantedState extends State<_Wanted> {
  final _q = TextEditingController();
  String _view = 'all';
  int _period = 30;
  Map<String, WantedAlias> _aliases = {};
  List<Json> _trials = [];
  final _open = <Verdict>{Verdict.provide, Verdict.watch};

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    final s = AppScope.read(context);
    final a = await readAliases(s), t = await _readTrials(s);
    if (mounted) {
      setState(() {
        _aliases = a;
        _trials = t;
      });
    }
    // the trials count what was sold since they started
    if (t.isNotEmpty) {
      await s.invoices.loadSince(isoDay(s.today.subtract(const Duration(days: 60))));
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _group(String key) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _GroupPage(groupKey: key, period: _view == 'all' ? 0 : _period)));
    await _read();
  }

  Widget _empty(String t) => Padding(padding: const EdgeInsets.symmetric(vertical: 36), child: Text(t, textAlign: TextAlign.center, style: css(14, FontWeight.w700, _mute, 22)));

  Widget _all(_WantedData d) {
    final query = missedNorm(_q.text);
    final groups = d.groups(0);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (groups.isEmpty) _empty('لا توجد طلبات مسجّلة بعد.'),
      if (groups.isNotEmpty) ...[
        TextField(key: const Key('fw-search'), controller: _q, onChanged: (_) => setState(() {}), style: css(15, FontWeight.w700, navy), decoration: _field('بحث في المواد المطلوبة')),
        const SizedBox(height: 10),
      ],
      for (final g in groups)
        if (query.isEmpty || missedNorm(d.name(g)).contains(query))
          _wRow(
            Key('fw-g-${g.key}'),
            mark: fmtNum(g.n),
            color: _verdictColor(g.verdict),
            title: d.name(g),
            lines: [
              _small('طُلبت ${_times(g.n)} • آخر طلب: ${_dmy(g.last)}'),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  _chip(d.state(g.pid).$1, d.state(g.pid).$2),
                  if (g.rows.any((r) => str(r['phone']).isNotEmpty && r['status'] == 'open')) _chip('بانتظار الاتصال: ${fmtNum(g.rows.where((r) => str(r['phone']).isNotEmpty && r['status'] == 'open').length)}', _wait),
                ]),
              ),
            ],
            end: g.verdict == Verdict.passing ? null : Text(verdictWords[g.verdict]!, style: css(12, FontWeight.w800, _verdictColor(g.verdict), 18)),
            onTap: () => unawaited(_group(g.key)),
          ),
    ]);
  }

  Widget _calls(_WantedData d, bool open) {
    final rows = wantedCalls(d.records, open: open);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final r in rows)
        () {
          final pid = wantedCanon(r, d.names, d.aliases).pid;
          final p = d.product(pid), here = p != null && isInStock(p);
          final ago = daysAgo(str(r['date']), d.s.today);
          return _wRow(
            Key('fw-c-${r['id']}'),
            icon: 'lu_phone',
            color: open && !here ? _wait : _good,
            title: str(r['item']),
            lines: [
              _small([str(r['customer']), '\u2066${r['phone']}\u2069'].where((v) => v.isNotEmpty).join(' • ')),
              _small('${_dmy(str(r['date']))}${open && ago > 0 ? ' • منذ ${fmtNum(ago)} يوم' : ''}${r['status'] == 'called' ? ' • تم الاتصال' : (r['status'] == 'dropped' ? ' • لم يعد يريدها' : '')}'),
            ],
            end: open ? Text(here ? 'متوفرة الآن' : 'بانتظار التوفر', style: css(12, FontWeight.w800, here ? _good : _wait, 18)) : null,
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _CallPage(id: str(r['id'])))),
          );
        }(),
      if (rows.isEmpty) _empty(open ? 'لا توجد طلبات بانتظار الاتصال. أدخل رقم الزبون عند التسجيل لتظهر هنا.' : 'لا توجد طلبات منتهية.'),
    ]);
  }

  Widget _doctors(_WantedData d) {
    final groups = wantedDoctors(d.records, period: _period, today: d.s.today, byName: d.names, aliases: d.aliases);
    String item(DoctorItem it) {
      final p = d.product(it.pid);
      return p == null ? it.name : d.s.forms.dispName(p);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _periodField(_period, (v) => setState(() => _period = v)),
      for (final g in groups)
        _wRow(
          Key('fw-d-${g.name}'),
          mark: fmtNum(g.n),
          color: navy,
          title: 'د. ${g.name}',
          lines: [
            _small('الطلبات: ${fmtNum(g.n)} • المواد: ${fmtNum(g.items.length)} • آخر طلب: ${_dmy(g.last)}'),
            Text(g.items.take(3).map((it) => '${item(it)} ×${it.n}').join(' · '), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(12, FontWeight.w400, _mute, 18)),
          ],
          onTap: () => webSheet(context,
              kind: SheetKind.info,
              title: 'د. ${g.name}',
              text: ['إجمالي الكميات المطلوبة: ${fmtNum(g.qty)}', for (final it in g.items) '\u2066${item(it)}\u2069 — ${_times(it.n)} • ${d.state(it.pid).$1}'].join('\n'),
              confirm: 'حسناً'),
        ),
      if (groups.isEmpty) _empty('لا توجد طلبات مسجّلة باسم طبيب في هذه المدة. اكتب «اسم الطبيب» عند تسجيل الطلب لتظهر هنا.'),
    ]);
  }

  Widget _stats(_WantedData d) {
    final groups = d.groups(_period);
    final total = groups.fold(0, (a, g) => a + g.n), lost = groups.fold<num>(0, (a, g) => a + g.lost);
    final ok = groups.where((g) => g.verdict == Verdict.provide).length;
    Widget tile(String label, String v, [Color c = navy]) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            decoration: _card(),
            child: Column(children: [
              FittedBox(child: Text(v, style: css(15, FontWeight.w800, c, 22))),
              Text(label, maxLines: 1, style: css(11, FontWeight.w400, _mute, 16)),
            ]),
          ),
        );
    Widget row(WantedGroup g) {
      final trend = g.n >= 3 && g.days.length >= 2 ? (g.recent > g.older ? '↑' : (g.recent < g.older ? '↓' : '→')) : '•';
      return _wRow(
        Key('fw-s-${g.key}'),
        mark: trend,
        color: _verdictColor(g.verdict),
        title: d.name(g),
        lines: [
          _small('طُلبت ${_times(g.n)} • أيام مختلفة: ${fmtNum(g.days.length)}${g.customers.isEmpty ? '' : ' • زبائن: ${fmtNum(g.customers.length)}'}${g.accepted > 0 ? ' • قبل البديل: ${fmtNum(g.accepted)}' : ''}'),
          Padding(padding: const EdgeInsets.only(top: 4), child: Wrap(children: [_chip(d.state(g.pid).$1, d.state(g.pid).$2)])),
        ],
        end: g.verdict != Verdict.provide
            ? null
            : GestureDetector(
                key: Key('fw-add-${g.key}'),
                onTap: () => unawaited(_toNeeds(context, d, g)),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: _good, width: 1.5)),
                  child: Text('+ للنواقص', style: css(12, FontWeight.w800, _good, 18)),
                ),
              ),
        onTap: () => unawaited(_group(g.key)),
      );
    }

    Widget section(Verdict v, String title) {
      final of = groups.where((g) => g.verdict == v).toList();
      if (of.isEmpty) return const SizedBox.shrink();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          key: Key('fw-sec-${v.name}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _open.contains(v) ? _open.remove(v) : _open.add(v)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              Expanded(child: Text('$title (${fmtNum(of.length)})', style: css(14, FontWeight.w800, _verdictColor(v) == _mute ? navy : _verdictColor(v), 22))),
              WebIc(_open.contains(v) ? 'lu_chevron_up' : 'lu_chevron_down', size: 16, color: _mute),
            ]),
          ),
        ),
        if (_open.contains(v))
          for (final g in of) row(g),
      ]);
    }

    // names that may be one item written twice
    final pairs = <(WantedGroup, WantedGroup)>[];
    final first = groups.take(60).toList();
    for (var i = 0; i < first.length && pairs.length < 4; i++) {
      for (var j = i + 1; j < first.length && pairs.length < 4; j++) {
        if (missedSim(d.name(first[i]), d.name(first[j])) >= .72) pairs.add((first[i], first[j]));
      }
    }
    final need = _period == 0 || _period >= 90 ? 4 : 3;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _periodField(_period, (v) => setState(() => _period = v)),
      Row(children: [
        tile('طلبات', fmtNum(total)),
        const SizedBox(width: 6),
        tile('مواد', fmtNum(groups.length)),
        const SizedBox(width: 6),
        tile('للتوفير', fmtNum(ok), ok > 0 ? _good : navy),
        const SizedBox(width: 6),
        tile('مبيعات ضائعة', lost > 0 ? fmtNum(lost.round()) : '—'),
      ]),
      const SizedBox(height: 6),
      if (_trials.isNotEmpty) ...[
        Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('قيد التجربة (${fmtNum(_trials.length)})', style: css(14, FontWeight.w800, _wait, 22))),
        for (final t in _trials)
          () {
            final r = _trialResult(d.s, t);
            return _wRow(
              Key('fw-t-${t['id']}'),
              icon: 'lu_clock',
              color: r.color,
              title: str(t['name']),
              lines: [_small('اليوم ${fmtNum(min(r.days, 30))} من 30 • المباع ${fmtNum(r.sold)} من ${fmtNum(r.need)} عبوة')],
              end: Text(r.word, style: css(12, FontWeight.w800, r.color, 18)),
              onTap: () async {
                if (!await _sureWanted(context, 'حذف هذه التجربة؟', 'المادة: \u2066${t['name']}\u2069', 'نعم، احذف')) return;
                setState(() => _trials = [for (final x in _trials) if (x['id'] != t['id']) x]);
                await d.s.setPref('missedTrials', jsonEncode(_trials));
              },
            );
          }(),
      ],
      section(Verdict.provide, 'يستحق التوفير'),
      section(Verdict.watch, 'راقب'),
      section(Verdict.passing, 'طلبات عابرة'),
      if (pairs.isNotEmpty) ...[
        Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('أسماء قد تكون مكررة (${fmtNum(pairs.length)})', style: css(14, FontWeight.w800, _wait, 22))),
        for (final p in pairs)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: _card(),
            child: Row(children: [
              Expanded(child: Text('${d.name(p.$1)}\n${d.name(p.$2)}', textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(13, FontWeight.w700, navy, 20))),
              const SizedBox(width: 8),
              SizedBox(width: 80, child: _button('fw-merge-${p.$1.key}', 'دمج', () => unawaited(_mergePair(d, p.$1, p.$2)))),
            ]),
          ),
      ],
      if (groups.isEmpty) _empty('لا توجد طلبات مسجّلة في هذه المدة.'),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text('«يستحق التوفير»: $need طلبات فأكثر في $need أيام مختلفة، وقبول البديل لا يتجاوز النصف، ومن أكثر من زبون إن سُجّلت الأسماء.', style: css(12, FontWeight.w400, _mute, 18)),
      ),
    ]);
  }

  Future<void> _mergePair(_WantedData d, WantedGroup a, WantedGroup b) async {
    // into the one the catalogue knows, else the one asked for more
    final target = a.pid != null && b.pid == null ? a : (b.pid != null && a.pid == null ? b : (a.n >= b.n ? a : b));
    final source = identical(target, a) ? b : a;
    if (!await _sureWanted(context, 'دمج الاسمين؟', 'سيُدمج «\u2066${d.name(source)}\u2069» في «\u2066${d.name(target)}\u2069».', 'ادمج', SheetKind.warning)) return;
    if (!mounted) return;
    await _applyMerge(context, d, source.key, target.pid, d.name(target));
    await _read();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = _WantedData(s, _aliases);
    final waiting = wantedCalls(d.records, open: true).length;
    final views = [('all', 'الكل'), ('call', 'بانتظار الاتصال${waiting > 0 ? ' (${fmtNum(waiting)})' : ''}'), ('done', 'تم الاتصال'), ('dr', 'الأطباء'), ('stats', 'الإحصاء')];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (s.wanted.unsent > 0) _small(s.wanted.refused ? 'رفض الخادم الحفظ: التغيير على هذا الهاتف فقط.' : '${fmtNum(s.wanted.unsent)} تغيير ينتظر الإرسال.'),
      _button('fw-new', '+ تسجيل طلب غير متوفر', () async {
        await _register(context);
        if (mounted) setState(() {});
      }, on: true),
      const SizedBox(height: 8),
      TabStrip(tabs: [for (final v in views) (v.$1, 'fw-v-${v.$1}', v.$2)], on: _view, onTap: (v) => setState(() => _view = v)),
      const SizedBox(height: 10),
      switch (_view) {
        'call' => _calls(d, true),
        'done' => _calls(d, false),
        'dr' => _doctors(d),
        'stats' => _stats(d),
        _ => _all(d),
      },
    ]);
  }
}

Future<List<Json>> _readTrials(AppState s) async {
  try {
    return [for (final x in jsonDecode(await s.pref('missedTrials') ?? '[]') as List) (x as Map).cast<String, dynamic>()];
  } catch (_) {
    return [];
  }
}

/// fmTrialStat.
({int days, num sold, int need, String word, Color color}) _trialResult(AppState s, Json t) {
  final items = {for (final p in s.products) intOf(p['id']): p};
  final days = daysAgo(str(t['start']), s.today), need = max(2, intOf(t['base']));
  final sold = (((soldPacks(s.invoices.list, items, days, s.today)[intOf(t['pid'])] ?? 0) * 100).round() / 100);
  final done = sold >= need;
  return (days: days, sold: sold == sold.roundToDouble() ? sold.toInt() : sold, need: need, word: days < 30 ? 'جارية' : (done ? 'نجحت' : 'ضعيفة'), color: days < 30 ? _wait : (done ? _good : _bad));
}

/// fmToOrder: onto «النواقص»; a name the catalogue does not know goes as typed.
Future<bool> _toNeeds(BuildContext context, _WantedData d, WantedGroup g, {bool quiet = false}) async {
  if (!d.s.isOwner) {
    webToast(context, 'قائمة النواقص للمدير فقط', kind: SheetKind.warning);
    return false;
  }
  final store = NeedStore(d.s);
  await store.load();
  final st = store.state;
  if (g.pid != null) {
    st.add(g.pid!);
  } else {
    final key = missedNorm(g.name);
    var id = st.custom.where((c) => missedNorm(c.name) == key).firstOrNull?.id;
    if (id == null) {
      st.cseq++;
      id = -st.cseq;
      st.custom.add((id: id, name: g.name));
    }
    st.off.remove(id);
    st.qty.putIfAbsent(id, () => max(1, (g.qty / max(1, g.days.length)).round()));
  }
  await store.saveState();
  if (!context.mounted) return true;
  unawaited(refreshNeedBadge(d.s, force: true));
  if (!quiet) webToast(context, 'أُضيفت إلى قائمة النواقص');
  return true;
}

/// fmApplyMerge: every request of [source] takes this item and name, and the
/// names typed before keep leading to it.
Future<void> _applyMerge(BuildContext context, _WantedData d, String source, int? pid, String name) async {
  final rows = d.rowsOf(source);
  if (rows.isEmpty) return;
  final aliases = {...d.aliases};
  for (final r in rows) {
    aliases[missedNorm(r['item'])] = (pid: pid, name: name);
  }
  final ok = await _save(context, () async {
    for (final r in rows) {
      await d.s.wanted.put(d.stamped({...r, 'pid': pid, 'item': name}));
    }
  });
  if (ok) await saveAliases(d.s, aliases);
}

bool _wantedBusy = false;

/// One action at a time: a second tap while it runs does nothing.
Future<void> _wantedOnce(Future<void> Function() work) async {
  if (_wantedBusy) return;
  _wantedBusy = true;
  try {
    await work();
  } finally {
    _wantedBusy = false;
  }
}

/// A customer waiting for a call.
class _CallPage extends StatelessWidget {
  const _CallPage({required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.wanted.records.where((x) => x['id'] == id).firstOrNull;
    if (r == null) return const Scaffold(backgroundColor: _bg);
    final d = _WantedData(s, const {});
    final p = d.product(wantedCanon(r, d.names, const {}).pid), here = p != null && isInStock(p);
    final may = s.isOwner || s.role!.can('followups');

    Future<void> set(String status) async {
      final n = d.stamped({...r, 'status': status});
      if (status == 'called') {
        n['calledAt'] = isoDay(s.today);
      } else {
        n.remove('calledAt');
      }
      await _save(context, () => s.wanted.put(n));
    }

    Future<void> call() async {
      try {
        await const MethodChannel('diwan/print').invokeMethod<void>('open', {'url': 'tel:${str(r['phone']).replaceAll(RegExp(r'[^0-9+]'), '')}'});
      } catch (_) {
        if (context.mounted) webToast(context, 'تعذر فتح الاتصال على هذا الجهاز', kind: SheetKind.warning);
      }
    }

    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        const WebHeader(title: 'طلب زبون', icon: WebIc('lu_clock', size: 20, color: titleGrey)),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 24), children: [
            _Facts([
              ('المادة', str(r['item'])),
              ('الحالة', here ? 'متوفرة الآن بالمخزن' : ''),
              ('الزبون', str(r['customer'])),
              ('الهاتف', '\u2066${str(r['phone'])}\u2069'),
              ('التاريخ', _dmy(str(r['date']))),
              ('سجّله', str(r['by'])),
              ('ماذا فعل', missedAlt[r['alt']] ?? ''),
            ]),
            const SizedBox(height: 14),
            _button('fw-call', 'اتصال', () => unawaited(call()), color: _good, on: true),
            if (may) ...[
              if (r['status'] == 'open') ...[
                const SizedBox(height: 8),
                _button('fw-called', 'تم الاتصال', () => unawaited(_wantedOnce(() => set('called'))), color: _good),
                const SizedBox(height: 8),
                _button('fw-dropped', 'لم يعد يريدها', () => unawaited(_wantedOnce(() async {
                      if (await _sureWanted(context, 'إنهاء هذا الطلب؟', 'سيُنقل إلى المنتهية دون اتصال.', 'نعم، أنهِ', SheetKind.warning)) await set('dropped');
                    }))),
              ] else ...[
                const SizedBox(height: 8),
                _button('fw-reopen', 'إعادة للقائمة', () => unawaited(_wantedOnce(() => set('open')))),
              ],
              const SizedBox(height: 8),
              _button('fw-del', 'حذف', () => unawaited(_wantedOnce(() async {
                    if (!await _sureWanted(context, 'حذف هذا الطلب؟', 'لا يمكن التراجع عن الحذف.', 'نعم، احذف')) return;
                    if (!context.mounted) return;
                    final nav = Navigator.of(context);
                    if (await _save(context, () => s.wanted.delete(id))) nav.pop();
                  })), color: _bad),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// One item asked for: its figures, its requests and what to do about it.
class _GroupPage extends StatefulWidget {
  const _GroupPage({required this.groupKey, required this.period});
  final String groupKey;
  final int period;
  @override
  State<_GroupPage> createState() => _GroupPageState();
}

class _GroupPageState extends State<_GroupPage> {
  late String _key = widget.groupKey;
  Map<String, WantedAlias> _aliases = {};

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    final a = await readAliases(AppScope.read(context));
    if (mounted) setState(() => _aliases = a);
  }

  Future<void> _rename(_WantedData d, WantedGroup g) async {
    final name = await showDialog<String>(context: context, builder: (_) => _NameDialog(d.name(g)));
    if (name == null || name.isEmpty || name == d.name(g) || !mounted) return;
    await _applyMerge(context, d, g.key, g.pid, name);
    if (!mounted) return;
    setState(() => _key = g.pid != null ? 'p${g.pid}' : 'n${missedNorm(name)}');
    await _read();
  }

  Future<void> _link(_WantedData d, WantedGroup g) async {
    final p = await showDialog<Json>(context: context, builder: (_) => const _LinkDialog());
    if (p == null || !mounted) return;
    final name = d.s.forms.dispName(p);
    if (!await _sureWanted(context, 'ربط الطلبات بهذه المادة؟', '\u2066$name\u2069', 'اربط', SheetKind.warning) || !mounted) return;
    await _applyMerge(context, d, g.key, intOf(p['id']), name);
    if (!mounted) return;
    setState(() => _key = 'p${intOf(p['id'])}');
    await _read();
  }

  Future<void> _trial(_WantedData d, WantedGroup g) async {
    if (g.pid == null) return webAlert(context, 'اربطها بمادة من الكتالوج أولاً', text: 'تحتاج التجربة إلى مادة في المخزن لقياس مبيعاتها.');
    final trials = await _readTrials(d.s);
    if (!mounted) return;
    if (trials.any((t) => intOf(t['pid']) == g.pid && daysAgo(str(t['start']), d.s.today) < 30)) return webAlert(context, 'التجربة جارية بالفعل');
    if (!await _sureWanted(context, 'بدء تجربة توفير 30 يوماً؟', 'تُضاف المادة إلى قائمة النواقص، وتُقاس مبيعاتها خلال 30 يوماً. النجاح: بيع ما لا يقل عن ${fmtNum(max(2, g.days.length))} عبوة.', 'ابدأ', SheetKind.warning)) return;
    await d.s.setPref('missedTrials', jsonEncode([
      {'id': 'tr${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}', 'key': g.key, 'pid': g.pid, 'name': d.name(g), 'start': isoDay(d.s.today), 'base': g.days.length},
      ...trials,
    ]));
    if (!mounted) return;
    await _toNeeds(context, d, g, quiet: true);
    if (mounted) webToast(context, 'بدأت التجربة');
  }

  Future<void> _delete(_WantedData d) async {
    final rows = d.rowsOf(_key);
    if (!await _sureWanted(context, 'حذف سجلات هذه المادة؟', 'سيُحذف ${fmtNum(rows.length)} سجلاً نهائياً ولا يمكن التراجع.', 'نعم، احذف') || !mounted) return;
    final nav = Navigator.of(context);
    final ok = await _save(context, () async {
      for (final r in rows) {
        await d.s.wanted.delete(str(r['id']));
      }
    });
    if (ok) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final d = _WantedData(s, _aliases);
    final g = d.groups(widget.period).where((x) => x.key == _key).firstOrNull;
    if (g == null) return const Scaffold(backgroundColor: _bg);
    final all = d.rowsOf(_key).length;
    final rows = [...g.rows]..sort((a, b) => str(b['ts'] ?? b['date']).compareTo(str(a['ts'] ?? a['date'])));
    final top = g.weeks.fold(1, max);
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        const WebHeader(title: 'تفاصيل الطلب', icon: WebIc('lu_clock', size: 20, color: titleGrey)),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 24), children: [
            _Facts([
              ('المادة', d.name(g)),
              ('المخزن', d.state(g.pid).$1),
              ('عدد الطلبات (${_periods.firstWhere((p) => p.$1 == widget.period).$2})', fmtNum(g.n)),
              ('في كل الفترات', all > g.n ? fmtNum(all) : ''),
              ('الكمية الإجمالية', fmtNum(g.qty)),
              ('أيام مختلفة', fmtNum(g.days.length)),
              ('زبائن مسمّون', fmtNum(g.customers.length)),
              ('قبلوا البديل', fmtNum(g.accepted)),
              ('بوصفة طبية', g.rx > 0 ? fmtNum(g.rx) : ''),
              ('الأسباب', g.why.entries.map((e) => '${missedWhy[e.key] ?? e.key} ${fmtNum(e.value)}').join(' • ')),
              ('مبيعات ضائعة (تقدير)', g.lost > 0 ? '${fmtNum(g.lost.round())} د.ع' : ''),
            ]),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: _card(),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('آخر 8 أسابيع', style: css(12, FontWeight.w700, _mute, 18)),
                const SizedBox(height: 6),
                SizedBox(
                  height: 40,
                  child: Row(textDirection: TextDirection.ltr, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (final v in g.weeks)
                      Expanded(child: Container(margin: const EdgeInsets.symmetric(horizontal: 3), height: v > 0 ? max(4, v / top * 40) : 2, color: v > 0 ? _good : _line)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 10),
            _Facts([
              for (final r in rows.take(15)) (_dmy(str(r['date'])), [missedAlt[r['alt']] ?? '', str(r['customer']), str(r['phone']), if (str(r['dr']).isNotEmpty) 'د. ${r['dr']}', str(r['by'])].where((v) => v.isNotEmpty).join(' • ')),
            ]),
            const SizedBox(height: 14),
            if (s.isOwner) ...[
              _button('fw-order', 'أضف للنواقص', () => unawaited(_wantedOnce(() => _toNeeds(context, d, g))), color: _good, on: true),
              const SizedBox(height: 8),
              _button('fw-trial', 'تجربة توفير 30 يوماً', () => unawaited(_wantedOnce(() => _trial(d, g))), color: _good),
              const SizedBox(height: 8),
            ],
            _button('fw-again', 'تسجيل طلب آخر', () => unawaited(_wantedOnce(() async {
                  await _register(context, pid: g.pid, typed: g.pid == null ? d.name(g) : '');
                  if (mounted) setState(() {});
                }))),
            if (g.pid == null) ...[
              const SizedBox(height: 8),
              _button('fw-link', 'ربط بمادة من الكتالوج', () => unawaited(_wantedOnce(() => _link(d, g)))),
            ],
            const SizedBox(height: 8),
            _button('fw-rename', 'تعديل الاسم', () => unawaited(_wantedOnce(() => _rename(d, g)))),
            const SizedBox(height: 8),
            _button('fw-delete', 'حذف السجلات', () => unawaited(_wantedOnce(() => _delete(d))), color: _bad),
          ]),
        ),
      ]),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog(this.name);
  final String name;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _c = TextEditingController(text: widget.name);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text('تعديل اسم المادة', textAlign: TextAlign.center, style: css(16, FontWeight.w800, navy)),
        content: TextField(key: const Key('fw-name'), controller: _c, textDirection: TextDirection.ltr, style: css(15, FontWeight.w700, navy), decoration: _field('اسم المادة')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text('إلغاء', style: css(14, FontWeight.w800, _mute))),
          TextButton(key: const Key('fw-name-ok'), onPressed: () => Navigator.pop(context, _c.text.trim()), child: Text('حفظ الاسم', style: css(14, FontWeight.w800, _good))),
        ],
      );
}

class _LinkDialog extends StatefulWidget {
  const _LinkDialog();
  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final found = _c.text.trim().isEmpty ? const <Json>[] : s.search(_c.text.trim()).where((p) => !truthy(p['arch'])).take(10).toList();
    return AlertDialog(
      backgroundColor: Colors.white,
      title: Text('ربط بمادة من الكتالوج', textAlign: TextAlign.center, style: css(16, FontWeight.w800, navy)),
      content: SizedBox(
        width: 400,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(key: const Key('fw-link-q'), controller: _c, autofocus: true, onChanged: (_) => setState(() {}), style: css(15, FontWeight.w700, navy), decoration: _field('ابحث بالاسم أو الباركود')),
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              for (final p in found)
                GestureDetector(
                  key: Key('fw-link-${p['id']}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Navigator.pop(context, p),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(s.forms.dispName(p), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(13, FontWeight.w700, navy, 20)),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
