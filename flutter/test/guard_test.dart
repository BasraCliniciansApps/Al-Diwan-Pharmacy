// The no-write guard itself: it must fail when a second writing route is planted.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Future<int> guard(Map<String, String> plant) async {
  final dir = await Directory.systemTemp.createTemp('guard');
  addTearDown(() => dir.delete(recursive: true));
  for (final sub in ['lib', 'test', 'tool', 'integration_test']) {
    final r = await Process.run('cp', ['-r', sub, '${dir.path}/$sub']);
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }
  for (final e in plant.entries) {
    final f = File('${dir.path}/${e.key}');
    f.writeAsStringSync('${f.existsSync() ? f.readAsStringSync() : ''}\n${e.value}\n');
  }
  return (await Process.run('bash', ['${dir.path}/tool/no_write_guard.sh'])).exitCode;
}

void main() {
  // spelled in two halves: the guard also reads the test folder
  const union = 'array' 'Union', transaction = 'run' 'Transaction';
  test('passes as the code is', () async => expect(await guard({}), 0));
  test('a planted $union fails', () async {
    expect(await guard({'lib/data/outbox.dart': '// FieldValue.$union([x])'}), isNot(0));
    expect(await guard({'lib/data/firestore_source.dart': '// $union'}), isNot(0));
  });
  test('a second $transaction or a payment sent elsewhere fails', () async {
    expect(await guard({'lib/ui/selling.dart': '// _db.$transaction'}), isNot(0));
    expect(await guard({'lib/data/firestore_writer.dart': '// $transaction'}), isNot(0));
    expect(await guard({'lib/ui/selling.dart': '// writer.commitPayment(a, b)'}), isNot(0));
  });
}
