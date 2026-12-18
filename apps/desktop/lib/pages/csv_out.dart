import 'dart:convert';
import 'dart:io';


String _cell(Object? v) {
  final s = '${v ?? ''}';
  return s.contains(RegExp(r'[",\n\r]')) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// يحفظ جدولاً بصيغة CSV (UTF-8 مع BOM ليفتح بالعربية في Excel) في المستندات\صيدلية الديوان\CSV ويفتحه. يرجع المسار.
Future<String> saveCsv(String name, List<List<Object?>> rows) async {
  final home = Platform.environment['USERPROFILE'] ?? '.';
  final dir = Directory('$home\\Documents\\صيدلية الديوان\\CSV');
  await dir.create(recursive: true);
  final f = File('${dir.path}\\${name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.csv');
  final text = rows.map((r) => r.map(_cell).join(',')).join('\r\n');
  await f.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]);
  await Process.run('cmd', ['/c', 'start', '', f.path]);
  return f.path;
}
