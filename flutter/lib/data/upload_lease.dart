// The app and the phone's background worker never upload at the same time:
// each is a separate isolate of one process, and they find each other by name.
import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

class UploadLease {
  UploadLease({this.ui = 'diwan.ui', this.worker = 'diwan.worker', this.reply = const Duration(seconds: 5), this.longest = const Duration(seconds: 60)});

  final String ui, worker;
  final Duration reply, longest;

  ReceivePort? _port;
  String? _name;
  final _told = <SendPort>[];

  /// The app is starting: a worker already uploading is waited for.
  Future<void> claimUi() async {
    _register(ui);
    final other = IsolateNameServer.lookupPortByName(worker);
    if (other == null) return;
    final answers = ReceivePort();
    final got = StreamIterator<dynamic>(answers);
    try {
      other.send([answers.sendPort, 'wait']);
      // 'alive' at once, then 'done'; nothing at all: a dead worker's name
      if (await got.moveNext().timeout(reply) && got.current == 'alive') await got.moveNext().timeout(longest);
    } on TimeoutException {
      // it does not answer: the app does not stay closed for it
    } finally {
      answers.close();
    }
  }

  /// False: the app is open and uploads by itself.
  Future<bool> claimWorker() async {
    _register(worker);
    final app = IsolateNameServer.lookupPortByName(ui);
    if (app == null) return true;
    final answers = ReceivePort();
    try {
      app.send([answers.sendPort, 'wait']);
      await answers.first.timeout(reply);
      release();
      return false;
    } on TimeoutException {
      return true;
    } finally {
      answers.close();
    }
  }

  void _register(String name) {
    final port = _port = ReceivePort();
    _name = name;
    IsolateNameServer.removePortNameMapping(name);
    IsolateNameServer.registerPortWithName(port.sendPort, name);
    port.listen((m) {
      if (m is! List || m.first is! SendPort) return;
      final to = m.first as SendPort;
      to.send('alive');
      if (name == worker) _told.add(to);
    });
  }

  void release() {
    final port = _port, name = _name;
    if (port == null || name == null) return;
    if (IsolateNameServer.lookupPortByName(name) == port.sendPort) IsolateNameServer.removePortNameMapping(name);
    for (final to in _told) {
      to.send('done');
    }
    _told.clear();
    port.close();
    _port = null;
  }
}
