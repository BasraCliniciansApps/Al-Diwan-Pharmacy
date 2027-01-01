// The printed «الحسابات الختامية السنوية»: the screen's sections, with what is
// estimated or missing said on the paper too.
import '../final_accounts.dart';
import 'document.dart';

List<Block> finalDoc(int year, List<FinalSection> sections, InvMeta m, {required List<String> missing, String title = 'الحسابات الختامية السنوية', String? period}) => [
      const Block('shop', ['صيدلية الديوان']),
      if (m.addr.isNotEmpty) Block('line', [m.addr]),
      if (m.phone.isNotEmpty) Block('line', ['هاتف: ${ltr(m.phone)}']),
      Block('title', [title]),
      Block('date', [period ?? '$year']),
      if (missing.isNotEmpty) ...[
        const Block('cap', ['بيانات ناقصة تؤثر على صافي الربح']),
        for (final t in missing) Block('pair', [t, '']),
      ],
      for (final s in sections) ...[
        Block('cap', [s.title]),
        for (final r in s.rows) ...[
          Block('pair', [r.badge == null ? r.name : '${r.name} [${r.badge}]', r.value]),
          if (r.note != null) Block('pair', [r.note!, '']),
        ],
      ],
    ];

/// The same lines as a sheet Excel opens (UTF-8 with its mark, as the web's
/// exports): amounts as plain numbers, so they can be added up.
String finalCsv(List<FinalSection> sections, {required String title, required List<String> missing}) {
  String q(String v) => '"${v.replaceAll('"', '""')}"';
  String number(String v) => v.replaceAll('\u200E', '').replaceAll(',', '');
  final lines = <List<String>>[
    [title],
    if (missing.isNotEmpty) ...[
      [],
      ['بيانات ناقصة تؤثر على صافي الربح'],
      for (final m in missing) [m],
    ],
    for (final s in sections) ...[
      [],
      [s.title, 'المبلغ', 'ملاحظة'],
      for (final r in s.rows) [r.name, number(r.value), [if (r.badge != null) r.badge, if (r.note != null) r.note].join(' ')],
    ],
  ];
  return '\uFEFF${lines.map((l) => l.map(q).join(',')).join('\r\n')}';
}
