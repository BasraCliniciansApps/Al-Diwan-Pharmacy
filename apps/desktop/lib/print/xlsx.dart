import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// يجمع أجزاء ملف xlsx التي بناها مولّد الويب (xlBuild) في ZIP بلا ضغط، كدالة xlZip في الويب.
Uint8List zipStore(List<({String name, List<int> data})> files) {
  final table = List<int>.generate(256, (n) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = c & 1 != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    return c;
  });
  int crc(List<int> b) {
    var c = 0xFFFFFFFF;
    for (final x in b) {
      c = table[(c ^ x) & 255] ^ (c >> 8);
    }
    return c ^ 0xFFFFFFFF;
  }

  List<int> u16(int v) => [v & 255, (v >> 8) & 255];
  List<int> u32(int v) => [v & 255, (v >> 8) & 255, (v >> 16) & 255, (v >> 24) & 255];
  final out = BytesBuilder(), cen = BytesBuilder();
  var off = 0;
  for (final f in files) {
    final name = utf8.encode(f.name), c = crc(f.data), n = f.data.length;
    final head = [0x50, 0x4b, 3, 4, 20, 0, 0, 8, 0, 0, 0, 0, 0x21, 0, ...u32(c), ...u32(n), ...u32(n), ...u16(name.length), 0, 0];
    out
      ..add(head)
      ..add(name)
      ..add(f.data);
    cen
      ..add([0x50, 0x4b, 1, 2, 20, 0, 20, 0, 0, 8, 0, 0, 0, 0, 0x21, 0, ...u32(c), ...u32(n), ...u32(n), ...u16(name.length), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, ...u32(off)])
      ..add(name);
    off += head.length + name.length + n;
  }
  final dir = cen.takeBytes();
  out
    ..add(dir)
    ..add([0x50, 0x4b, 5, 6, 0, 0, 0, 0, ...u16(files.length), ...u16(files.length), ...u32(dir.length), ...u32(off), 0, 0]);
  return out.takeBytes();
}

/// يحفظ الملف في المستندات\صيدلية الديوان\Excel ويفتحه. يرجع المسار.
Future<String> saveXlsx(String name, List parts) async {
  final home = Platform.environment['USERPROFILE'] ?? '.';
  final dir = Directory('$home\\Documents\\صيدلية الديوان\\Excel');
  await dir.create(recursive: true);
  final f = File('${dir.path}\\${name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}.xlsx');
  await f.writeAsBytes(zipStore([for (final p in parts) (name: '${(p as Map)['name']}', data: utf8.encode('${p['data']}'))]));
  await Process.run('cmd', ['/c', 'start', '', f.path]);
  return f.path;
}
