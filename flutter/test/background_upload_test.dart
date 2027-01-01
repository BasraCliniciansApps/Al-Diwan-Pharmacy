// The worker and the app never upload together.
import 'package:diwan_next/data/upload_lease.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const short = Duration(milliseconds: 200);
  UploadLease lease(String n) => UploadLease(ui: '$n.ui', worker: '$n.worker', reply: short, longest: const Duration(seconds: 2));

  test('the worker steps aside while the app is open', () async {
    final app = lease('a'), worker = lease('a');
    await app.claimUi();
    expect(await worker.claimWorker(), isFalse);
    app.release();
    expect(await worker.claimWorker(), isTrue);
    worker.release();
  });

  test('the app waits for a worker that is uploading', () async {
    final app = lease('b'), worker = lease('b');
    expect(await worker.claimWorker(), isTrue);
    var started = false;
    final opening = app.claimUi().then((_) => started = true);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(started, isFalse);
    worker.release();
    await opening;
    expect(started, isTrue);
    app.release();
  });
}
