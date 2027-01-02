// «المتابعات» (followups.js, fuloan.js): the promises of medical reps, how each
// rep kept them, and «الاستبدال». «المطلوبة» is not built yet.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/followups.dart';
import '../../core/js.dart';
import '../../core/ledger.dart';
import '../../core/missed.dart';
import '../../core/needs.dart';
import '../../core/search.dart';
import '../../core/stock.dart';
import '../../core/wanted.dart';
import '../app_state.dart';
import '../theme.dart';
import '../web/bottom_bar.dart';
import '../web/css.dart';
import '../web/date_pick.dart';
import '../web/dialogs.dart';
import '../web/drop_list.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import '../web/tab_strip.dart';
import '../web/tools.dart';
import '../stock_changes.dart';
import '../wanted_data.dart';
import 'needs.dart';
import 'purchase_entry.dart';
import 'sale_missed.dart';

part 'followups_swap.dart';
part 'followups_wanted.dart';

const _mute = Color(0xFF64748B), _bg = Color(0xFFF2F4F8), _line = Color(0xFFCBD5E1), _good = Color(0xFF047857), _bad = Color(0xFFB91C1C), _wait = Color(0xFF9A3412);

/// followups.js fuDays: days after which an open one is late.
final fuDays = ValueNotifier<int>(7);

Future<void> _readDays(AppState s) async {
  final n = int.tryParse(await s.pref('fuDays') ?? '') ?? 7;
  fuDays.value = n > 0 ? n : 7;
}

/// fuBadge: late ones, shown on the home tile.
final fuBadge = ValueNotifier<int>(0);

Future<void> refreshFuBadge(AppState s) async {
  if (!s.ready) return;
  await _readDays(s);
  fuBadge.value = s.follow.records.where((r) => fuLate(r, s.today, fuDays.value)).length;
}

void openFollowups(BuildContext context) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const FollowupsScreen()));

bool _reminding = false;

/// fuRemind: once a day, on the home screen, when something is late.
Future<void> fuRemind(BuildContext context, AppState s) async {
  final n = fuBadge.value;
  if (_reminding || n == 0 || !s.ready) return;
  _reminding = true;
  try {
    final today = isoDay(s.today);
    if (await s.pref('fuSeen') == today || !context.mounted || ModalRoute.of(context)?.isCurrent == false) return;
    await s.setPref('fuSeen', today);
    if (!context.mounted) return;
    final show = await webSheet(context, kind: SheetKind.warning, title: 'متابعات متأخرة', text: 'لديك ${fmtNum(n)} من المتابعات تجاوزت مدة التذكير.', confirm: 'عرضها', cancel: 'لاحقاً');
    if (show == 'ok' && context.mounted) openFollowups(context);
  } finally {
    _reminding = false;
  }
}

/// fuAfterPurchase: a new list holds an item a rep promised a bonus on; what
/// became of the promise is asked. [items]: the saved list's lines.
Future<void> fuAfterPurchase(BuildContext context, AppState s, List<Json> items, {required bool gift}) async {
  if (!s.ready || !(s.isOwner || s.role!.can('followups'))) return;
  final hits = <(Json, Json)>[];
  for (final r in s.follow.records) {
    if (r['type'] != 'promise' || !fuOpen(r) || intOf(r['pid']) == 0) continue;
    final line = items.where((l) => intOf(l['pid']) == intOf(r['pid'])).firstOrNull;
    if (line != null) hits.add((r, line));
  }
  if (hits.isEmpty) return;
  // after the page that saved has left
  await Future<void>.delayed(const Duration(milliseconds: 700));
  for (final (r, line) in hits) {
    if (!context.mounted) return;
    final got = intOf(line['bonus']), waitBonus = r['status'] == 'wait_bonus';
    final receive = waitBonus || gift || got > 0;
    final answer = await showDialog<String>(context: context, builder: (_) => _PromiseAsk(r: r, qty: intOf(line['qty']), got: got, yes: receive && waitBonus ? 'تم استلام البونص' : 'تم السحب (بانتظار البونص)'));
    if (answer == null || !context.mounted) continue;
    final today = isoDay(s.today);
    if (answer == 'no') {
      if (await webSheet(context, kind: SheetKind.danger, title: 'تسجيل أنه لم يُوفِ؟', text: '\u2066${str(r['item'])}\u2069', confirm: 'نعم', cancel: 'إلغاء') != 'ok' || !context.mounted) continue;
    }
    final change = answer == 'no'
        ? {'status': 'failed', 'doneAt': today}
        : (waitBonus ? {'status': 'received', 'doneAt': today} : {'status': 'wait_bonus', 'pulledAt': today});
    final now = _stamp(s);
    await _save(context, () => s.follow.put({...r, ...change, 'upd': now, '_u': now}, create: false));
  }
  await refreshFuBadge(s);
}

class _PromiseAsk extends StatelessWidget {
  const _PromiseAsk({required this.r, required this.qty, required this.got, required this.yes});
  final Json r;
  final int qty, got;
  final String yes;

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: _bg,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('هذه المادة عليها وعد بونص', textAlign: TextAlign.center, style: css(16, FontWeight.w800, navy, 24)),
            const SizedBox(height: 10),
            _Facts([
              ('المادة', str(r['item'])),
              ('المندوب', [str(r['rep']), str(r['company'])].where((v) => v.isNotEmpty).join(' • ')),
              ('البونص الموعود', str(r['bonus'])),
              ('في هذا الوارد', 'كمية ${fmtNum(qty)}${got > 0 ? ' + بونص ${fmtNum(got)}' : ''}'),
            ]),
            const SizedBox(height: 12),
            _button('fu-ask-yes', yes, () => Navigator.pop(context, 'yes'), color: _good, on: true),
            const SizedBox(height: 8),
            _button('fu-ask-no', 'لم يُوفِ', () => Navigator.pop(context, 'no'), color: _bad),
            const SizedBox(height: 8),
            _button('fu-ask-later', 'تجاهل الآن', () => Navigator.pop(context)),
          ]),
        ),
      );
}

String _dmy(String iso) => iso.length < 10 ? iso : '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';

enum _Tab { miss, promise, loan, rep }

Color _stateColor(Json r, bool late) => late || r['status'] == 'failed' ? _bad : (r['status'] == 'received' ? _good : _wait);

BoxDecoration _card([Color edge = _line]) => BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: edge, width: edge == _line ? 1 : 1.5));

Widget _small(String t) => Padding(padding: const EdgeInsets.only(top: 2), child: Text(t, style: css(12, FontWeight.w400, _mute, 18)));

Widget _button(String key, String label, VoidCallback onTap, {Color color = navy, bool on = false}) => GestureDetector(
      key: Key(key),
      onTap: onTap,
      child: Container(
        height: 46,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: on ? color : Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: color, width: 1.5)),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13, FontWeight.w800, on ? Colors.white : color, 20)),
      ),
    );

InputDecoration _field(String hint) => InputDecoration(
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      hintText: hint,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line, width: 1.5)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: navy, width: 1.5)),
    );

/// Saves and says so; false: nothing was kept.
Future<bool> _save(BuildContext context, Future<void> Function() write) async {
  try {
    await write();
  } catch (_) {
    if (context.mounted) webToast(context, 'تعذر الحفظ: الكتابة موقوفة على هذا الجهاز', kind: SheetKind.warning);
    return false;
  }
  if (context.mounted) webToast(context, 'تم الحفظ');
  return true;
}

String _stamp(AppState s) => DateTime.now().toUtc().toIso8601String();

class FollowupsScreen extends StatefulWidget {
  const FollowupsScreen({super.key});
  @override
  State<FollowupsScreen> createState() => _FollowupsScreenState();
}

class _FollowupsScreenState extends State<FollowupsScreen> {
  final _q = TextEditingController(), _days = TextEditingController();
  _Tab _tab = _Tab.promise;
  String _seg = 'open';

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    unawaited(_readDays(s).then((_) {
      if (mounted) _days.text = '${fuDays.value}';
    }));
    unawaited(s.follow.refresh());
    unawaited(s.follow.send());
    unawaited(s.wanted.refresh());
    unawaited(s.wanted.send());
  }

  @override
  void dispose() {
    _q.dispose();
    _days.dispose();
    super.dispose();
  }

  Widget _empty(String t) => Padding(padding: const EdgeInsets.symmetric(vertical: 36), child: Text(t, textAlign: TextAlign.center, style: css(14, FontWeight.w700, _mute, 22)));

  Widget _row(Json r, DateTime today) {
    final late = fuLate(r, today, fuDays.value), color = _stateColor(r, late), ago = daysAgo(fuSince(r), today);
    final who = [str(r['rep']), str(r['company'])].where((v) => v.isNotEmpty).join(' • ');
    return GestureDetector(
      key: Key('fu-${r['id']}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _DetailPage(id: str(r['id'])))),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: _card(late ? _bad : _line),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(str(r['item']), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14, FontWeight.w800, navy, 20)),
              _small([who, if (str(r['bonus']).isNotEmpty) 'بونص: ${r['bonus']}'].join(' • ')),
              _small('${_dmy(str(r['date']))}${fuOpen(r) && ago > 0 ? ' • منذ ${fmtNum(ago)} يوم' : ''}'),
            ]),
          ),
          const SizedBox(width: 8),
          Text(late ? 'متأخرة' : (fuPromiseStates[r['status']] ?? ''), style: css(12, FontWeight.w800, color, 18)),
        ]),
      ),
    );
  }

  Widget _promises(List<Json> all, DateTime today) {
    final late = all.where((r) => r['type'] == 'promise' && fuLate(r, today, fuDays.value)).length;
    final query = missedNorm(_q.text);
    final list = [
      for (final r in all)
        if (r['type'] == 'promise' &&
            !(_seg == 'open' && !fuOpen(r)) &&
            !(_seg == 'late' && !fuLate(r, today, fuDays.value)) &&
            !(_seg == 'done' && fuOpen(r)) &&
            (query.isEmpty || missedNorm([r['rep'], r['company'], r['item'], r['supplier'], r['note']].map(str).join(' ')).contains(query)))
          r,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _button('fu-new', '+ وعد جديد من مندوب', () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _FormPage())), on: true),
      const SizedBox(height: 8),
      _Segments(on: _seg, late: late, onTap: (v) => setState(() => _seg = v)),
      const SizedBox(height: 8),
      TextField(key: const Key('fu-search'), controller: _q, onChanged: (_) => setState(() {}), style: css(15, FontWeight.w700, navy), decoration: _field('بحث بالمندوب أو الشركة أو المادة')),
      const SizedBox(height: 10),
      for (final r in list) _row(r, today),
      if (list.isEmpty) _empty('لا توجد عناصر.'),
    ]);
  }

  Widget _reps(List<Json> all, DateTime today) {
    final reps = fuReps(all, today, fuDays.value);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final g in reps)
        GestureDetector(
          key: Key('fu-rep-${g.key}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() {
            _tab = _Tab.promise;
            _seg = 'all';
            _q.text = g.name;
          }),
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: _card(),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(g.name, style: css(14, FontWeight.w800, navy, 20)),
                  _small('${g.company.isEmpty ? 'شركة غير مسجّلة' : g.company}${g.phone.isEmpty ? '' : ' • \u2066${g.phone}\u2069'}'),
                  _small('وعود: ${fmtNum(g.n)} • وفّى: ${fmtNum(g.ok)} • لم يُوفِ: ${fmtNum(g.bad)} • مفتوحة: ${fmtNum(g.open)}'),
                ]),
              ),
              const SizedBox(width: 8),
              Text(g.bad > 0 ? 'خلف ${fmtNum(g.bad)}' : (g.late > 0 ? 'متأخر' : 'جيد'), style: css(12, FontWeight.w800, g.bad > 0 ? _bad : (g.late > 0 ? _wait : _good), 18)),
            ]),
          ),
        ),
      if (reps.isEmpty) _empty('يظهر المندوبون هنا بعد تسجيل أول وعد.'),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final may = s.ready && (s.isOwner || s.role!.can('followups'));
    return Scaffold(
      backgroundColor: _bg,
      bottomNavigationBar: BottomTabBar<_Tab>(
        tabs: const [(_Tab.miss, 'fu-t-miss', 'lu_search', 'المطلوبة'), (_Tab.promise, 'fu-t-promise', 'lu_clipboard_list', 'الوعود'), (_Tab.loan, 'fu-t-loan', 'lu_arrow_left_right', 'الاستبدال'), (_Tab.rep, 'fu-t-rep', 'lu_users', 'المندوبون')],
        on: _tab,
        onTap: (t) => setState(() => _tab = t),
      ),
      body: Column(children: [
        WebHeader(title: 'المتابعات', icon: const WebIc('lu_clock', size: 20, color: titleGrey), actions: headerTools(context)),
        Expanded(
          child: !may
              ? _empty('لا تملك صلاحية المتابعات.')
              : ValueListenableBuilder<int>(
                  valueListenable: fuDays,
                  builder: (context, _, _) {
                    final all = s.follow.records;
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      children: [
                        if (s.follow.unsent > 0)
                          _small(s.follow.refused ? 'رفض الخادم الحفظ: البيانات على هذا الهاتف فقط.' : '${fmtNum(s.follow.unsent)} تغيير ينتظر الإرسال عند توفر الاتصال.'),
                        switch (_tab) {
                          _Tab.promise => _promises(all, s.today),
                          _Tab.loan => _LoanList(all: all, today: s.today),
                          _Tab.rep => _reps(all, s.today),
                          _Tab.miss => const _Wanted(),
                        },
                        if (s.isOwner && _tab != _Tab.miss) ...[
                          const SizedBox(height: 14),
                          Row(children: [
                            Expanded(child: Text('مدة التذكير (أيام)', style: css(13, FontWeight.w800, navy, 20))),
                            SizedBox(
                              width: 72,
                              child: TextField(
                                key: const Key('fu-days'),
                                controller: _days,
                                keyboardType: TextInputType.number,
                                textAlign: TextAlign.center,
                                style: css(15, FontWeight.w800, navy),
                                decoration: _field(''),
                                onChanged: (v) {
                                  final n = int.tryParse(v) ?? 0;
                                  if (n < 1 || n > 365) return;
                                  fuDays.value = n;
                                  unawaited(s.setPref('fuDays', '$n'));
                                },
                              ),
                            ),
                          ]),
                        ],
                      ],
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

/// One promise and what can be done with it.
class _DetailPage extends StatelessWidget {
  const _DetailPage({required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = s.follow.records.where((x) => x['id'] == id).firstOrNull;
    if (r == null) return const Scaffold(backgroundColor: _bg);
    final late = fuLate(r, s.today, fuDays.value), today = isoDay(s.today);

    Future<void> set(void Function(Json n) change) async {
      final now = _stamp(s);
      final n = {...r, 'upd': now, '_u': now};
      change(n);
      await _save(context, () => s.follow.put(n, create: false));
    }

    Future<bool> sure(String title, String text, String confirm, SheetKind kind) async => await webSheet(context, kind: kind, title: title, text: text, confirm: confirm, cancel: 'إلغاء') == 'ok' && context.mounted;

    final rows = [
      ('المندوب', str(r['rep'])),
      ('الشركة', str(r['company'])),
      ('الهاتف', str(r['phone']).isEmpty ? '' : '\u2066${r['phone']}\u2069'),
      ('المادة', str(r['item'])),
      ('الكمية المطلوب سحبها', intOf(r['qty']) > 0 ? fmtNum(intOf(r['qty'])) : ''),
      ('المذخر', str(r['supplier'])),
      ('البونص الموعود', str(r['bonus'])),
      ('الفاتورة', str(r['puId']).isEmpty ? '' : [str(r['puSup']), str(r['puNo'])].where((v) => v.isNotEmpty).join(' — ')),
      ('تاريخ الوعد', _dmy(str(r['date']))),
      ('تاريخ السحب', _dmy(str(r['pulledAt']))),
      ('تاريخ الإنهاء', _dmy(str(r['doneAt']))),
      ('ملاحظة', str(r['note'])),
    ];
    final status = r['status'];
    final acts = <Widget>[
      if (status == 'wait_pull')
        _button('fu-pulled', 'تم سحب المادة', () => set((n) {
              n['status'] = 'wait_bonus';
              n['pulledAt'] = today;
            }), color: _good, on: true),
      if (status == 'wait_bonus')
        _button('fu-received', 'تم استلام البونص', () => set((n) {
              n['status'] = 'received';
              n['doneAt'] = today;
            }), color: _good, on: true),
      if (fuOpen(r))
        _button('fu-failed', 'لم يُوفِ بالوعد', () async {
          if (!await sure('تسجيل أنه لم يُوفِ؟', 'ستُسجَّل على المندوب ${r['rep']} كوعد لم يتحقق.', 'نعم، لم يُوفِ', SheetKind.danger)) return;
          await set((n) {
            n['status'] = 'failed';
            n['doneAt'] = today;
          });
        }, color: _bad)
      else
        _button('fu-reopen', 'إعادة فتح', () => set((n) {
              n['status'] = str(n['pulledAt']).isNotEmpty ? 'wait_bonus' : 'wait_pull';
              n.remove('doneAt');
            })),
      _button('fu-edit', 'تعديل', () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _FormPage(old: r)))),
      _button('fu-del', 'حذف', () async {
        if (!await sure('حذف هذا السجل؟', 'لا يمكن التراجع عن الحذف.', 'نعم، احذف', SheetKind.danger)) return;
        if (!context.mounted) return;
        final nav = Navigator.of(context);
        if (await _save(context, () => s.follow.delete(id))) nav.pop();
      }, color: _bad),
    ];
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        const WebHeader(title: 'وعد بونص', icon: WebIc('lu_clock', size: 20, color: titleGrey)),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(14), children: [
            Text('${late ? 'متأخرة — ' : ''}${fuPromiseStates[status] ?? ''}', textAlign: TextAlign.center, style: css(16, FontWeight.w800, _stateColor(r, late), 24)),
            const SizedBox(height: 10),
            _Facts(rows),
            const SizedBox(height: 14),
            for (final a in acts) Padding(padding: const EdgeInsets.only(bottom: 8), child: a),
          ]),
        ),
      ]),
    );
  }
}

class _FormPage extends StatefulWidget {
  const _FormPage({this.old});
  final Json? old;
  @override
  State<_FormPage> createState() => _FormPageState();
}

class _FormPageState extends State<_FormPage> {
  late final Json? _old = widget.old;
  late final _c = {for (final k in ['rep', 'company', 'phone', 'item', 'supplier', 'bonus', 'note']) k: TextEditingController(text: str(_old?[k]))};
  late final _qty = TextEditingController(text: intOf(_old?['qty']) > 0 ? '${intOf(_old?['qty'])}' : '');
  late int _pid = intOf(_old?['pid']);
  late bool _pulled = _old?['status'] == 'wait_bonus';
  late String _date = str(_old?['date']);
  bool _saving = false;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    _qty.dispose();
    super.dispose();
  }

  String _v(String k) => _c[k]!.text.trim();

  Widget _label(String t, Widget child) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Text(t, style: css(12, FontWeight.w800, _mute, 18)), const SizedBox(height: 4), child]));

  Widget _text(String k, String hint, {TextInputType? type, ValueChanged<String>? onChanged}) =>
      TextField(key: Key('fu-f-$k'), controller: _c[k], keyboardType: type, onChanged: onChanged, style: css(14, FontWeight.w700, navy), decoration: _field(hint));

  /// A field with a list of names already used, attached under it.
  Widget _named(String k, String hint, List<String> names, {ValueChanged<String>? picked}) => Row(children: [
        Expanded(child: _text(k, hint, onChanged: picked)),
        if (names.isNotEmpty)
          Builder(
            builder: (at) => GestureDetector(
              key: Key('fu-pick-$k'),
              behavior: HitTestBehavior.opaque,
              onTap: () async {
                dropFrom(at);
                final v = await dropList<String>(at, [for (final n in names) (n, n)], _v(k), 'fu-$k-o');
                if (v == null || !mounted) return;
                setState(() => _c[k]!.text = v.$1);
                picked?.call(v.$1);
              },
              child: const Padding(padding: EdgeInsets.all(10), child: WebIc('lu_chevron_down', size: 20, color: _mute)),
            ),
          ),
      ]);

  /// Choosing a known rep fills the company and the phone kept last.
  void _repPicked(String name, List<Json> all) {
    final k = missedNorm(name);
    for (final r in all) {
      if (missedNorm(str(r['rep'])) != k) continue;
      if (_v('company').isEmpty) _c['company']!.text = str(r['company']);
      if (_v('phone').isEmpty) _c['phone']!.text = str(r['phone']);
    }
  }

  Future<void> _submit(AppState s) async {
    if (_saving) return;
    String? miss;
    if (_v('rep').isEmpty) miss = 'اكتب اسم المندوب';
    if (miss == null && _v('item').isEmpty) miss = 'اختر المادة أو اكتب اسمها';
    if (miss != null) {
      webAlert(context, miss);
      return;
    }
    final today = isoDay(s.today), now = _stamp(s), r = Random();
    final rec = <String, dynamic>{
      ...?_old,
      'id': _old == null ? 'fu${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${r.nextInt(1679616).toRadixString(36).padLeft(4, '0')}' : _old['id'],
      'type': 'promise',
      'rep': _v('rep'),
      'company': _v('company'),
      'phone': _v('phone'),
      'pid': _pid == 0 ? null : _pid,
      'item': _v('item'),
      'qty': int.tryParse(_qty.text) ?? 0,
      'supplier': _v('supplier'),
      'bonus': _v('bonus'),
      'date': _date.isEmpty ? today : _date,
      'note': _v('note'),
      'upd': now,
      '_u': now,
    };
    if (_old == null) {
      rec.addAll({'status': _pulled ? 'wait_bonus' : 'wait_pull', 'ts': now, 'by': s.role!.name.isEmpty ? 'المدير' : s.role!.name, if (_pulled) 'pulledAt': today});
    } else if (_pulled && rec['status'] == 'wait_pull') {
      rec['status'] = 'wait_bonus';
      rec['pulledAt'] = today;
    } else if (!_pulled && rec['status'] == 'wait_bonus') {
      rec['status'] = 'wait_pull';
      rec.remove('pulledAt');
    }
    setState(() => _saving = true);
    final nav = Navigator.of(context);
    final ok = await _save(context, () => s.follow.put(rec, create: _old == null));
    if (ok) {
      nav.pop();
    } else if (mounted) {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final all = s.follow.records;
    List<String> used(String k) {
      final m = <String, String>{};
      for (final r in all) {
        if (str(r[k]).isNotEmpty) m.putIfAbsent(missedNorm(str(r[k])), () => str(r[k]));
      }
      return m.values.toList();
    }

    final data = s.purchases.data;
    final sups = data == null ? used('supplier') : supplierNames(data);
    final query = normSearch(_v('item'));
    var found = const <({Json p, int score})>[];
    if (query.isNotEmpty && _pid == 0) {
      final tokens = query.split(' ');
      found = [for (final p in s.products) if (!truthy(p['arch'])) (p: p, score: searchScore(s.indexOf(p), query, tokens))].where((x) => x.score > 0).toList()..sort((a, b) => b.score - a.score);
    }
    final today = s.today;
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        WebHeader(title: _old == null ? 'وعد جديد' : 'تعديل وعد', icon: const WebIc('lu_clock', size: 20, color: titleGrey)),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(14), children: [
            _label('المندوب', _named('rep', 'اسم المندوب', used('rep'), picked: (v) => _repPicked(v, all))),
            _label('الشركة', _text('company', 'شركة الأدوية')),
            _label('الهاتف (اختياري)', _text('phone', '', type: TextInputType.phone)),
            _label('المادة المطلوب سحبها', _text('item', 'ابحث عن المادة بالاسم أو اكتب اسمها', onChanged: (_) => setState(() => _pid = 0))),
            for (final x in found.take(6))
              GestureDetector(
                key: Key('fu-res-${x.p['id']}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _pid = intOf(x.p['id']);
                  _c['item']!.text = s.forms.dispName(x.p);
                  FocusManager.instance.primaryFocus?.unfocus();
                }),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(10),
                  decoration: _card(),
                  child: Text(s.forms.dispName(x.p), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(13, FontWeight.w800, navy, 20)),
                ),
              ),
            _label('الكمية المطلوب سحبها', TextField(key: const Key('fu-f-qty'), controller: _qty, keyboardType: TextInputType.number, style: css(14, FontWeight.w700, navy), decoration: _field(''))),
            _label('المذخر الذي تسحب منه', _named('supplier', '', sups)),
            _label('البونص الموعود', _text('bonus', 'مثال: 2 عبوة، أو خصم 10٪')),
            _label(
              'تاريخ الوعد',
              GestureDetector(
                key: const Key('fu-f-date'),
                onTap: () async {
                  final got = await regPickDate(context, initial: DateTime.tryParse(_date) ?? today, first: DateTime(today.year - 3), last: DateTime(today.year + 1, 12, 31));
                  if (got != null && mounted) setState(() => _date = isoDay(got));
                },
                child: Container(height: 46, alignment: Alignment.center, decoration: _card(), child: Text(_dmy(_date.isEmpty ? isoDay(today) : _date), style: css(14, FontWeight.w800, navy, 22))),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [
                Expanded(child: Text('تم سحب المادة بالفعل', style: css(13, FontWeight.w800, navy, 20))),
                WebSwitch(key: const Key('fu-f-pulled'), on: _pulled, onTap: () => setState(() => _pulled = !_pulled)),
              ]),
            ),
            _label('ملاحظة (اختياري)', _text('note', '')),
            _button('fu-save', 'حفظ', () => unawaited(_submit(s)), on: true),
          ]),
        ),
      ]),
    );
  }
}

/// المفتوحة، المتأخرة، المنتهية، الكل.
class _Segments extends StatelessWidget {
  const _Segments({required this.on, required this.late, required this.onTap});
  final String on;
  final int late;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) => TabStrip(tabs: [
        for (final g in [('open', 'المفتوحة'), ('late', 'المتأخرة${late > 0 ? ' (${fmtNum(late)})' : ''}'), ('done', 'المنتهية'), ('all', 'الكل')]) (g.$1, 'fu-seg-${g.$1}', g.$2),
      ], on: on, onTap: onTap);
}

/// Name and value, one per line; empty values are left out.
class _Facts extends StatelessWidget {
  const _Facts(this.rows);
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: _card(),
        child: Column(children: [
          for (final x in rows)
            if (x.$2.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(x.$1, style: css(13, FontWeight.w400, _mute, 20)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(x.$2, textAlign: TextAlign.left, style: css(13, FontWeight.w800, navy, 20))),
                ]),
              ),
        ]),
      );
}
