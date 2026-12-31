// «صورة المادة» without a connection, as the web's quickImgUpload: the
// picture is kept on this phone at once and shows on the item; it is sent to
// the picture folder, and its address saved on the item, when the internet
// is back (every minute while one waits, and right after a new one).
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/js.dart';
import '../data/image_upload.dart';
import 'app_state.dart';
import 'stock_changes.dart';

const imgKeyName = 'diwan_gh_token';

/// How a picture is sent (tests put a fake here).
Future<String> Function({required String key, required String path, required Uint8List jpeg}) imageSender = ({required key, required path, required jpeg}) => uploadImage(key: key, path: path, jpeg: jpeg);
const _queueName = 'img_queue';

extension ImageQueue on AppState {
  /// Reads the waiting pictures kept on this phone.
  Future<void> loadImages() async {
    try {
      final raw = await db.getDevice(_queueName);
      final list = raw == null || raw.isEmpty ? const [] : jsonDecode(raw) as List;
      pendingImg
        ..clear()
        ..addAll({for (final e in list.whereType<Map>()) jsStr(e['pid']): e.cast<String, dynamic>()});
    } catch (_) {
      pendingImg.clear();
    }
    _changed();
    _watch();
  }

  Future<void> _save() => db.setDevice(_queueName, jsonEncode(pendingImg.values.toList()));

  void _changed() {
    imgRev++;
    refresh();
  }

  void _watch() {
    imgTimer?.cancel();
    if (pendingImg.isEmpty || isDisposed) return;
    imgTimer = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(sendImages()));
  }

  /// A new picture for [pid]: kept here and shown now, then sent.
  Future<void> queueImage(int pid, Uint8List jpeg) async {
    final path = imagePath(outbox.serverNow);
    final url = '$imageRaw$path';
    await images?.put(url, jpeg);
    pendingImg['$pid'] = {'pid': pid, 'url': url, 'path': path, 'at': outbox.serverNow.millisecondsSinceEpoch};
    await _save();
    _changed();
    _watch();
    unawaited(sendImages());
  }

  /// The picture of [pid] that waits, dropped (a delete or a new one wins).
  Future<void> dropImage(int pid) async {
    if (pendingImg.remove('$pid') == null) return;
    await _save();
    _changed();
    _watch();
  }

  /// Sends what waits, one at a time. Stops at the first missing connection
  /// or refused key; keeps the rest for the next try.
  Future<void> sendImages() async {
    if (imgSending || pendingImg.isEmpty || !ready || !canEditStock) return;
    imgSending = true;
    try {
      for (final e in [...pendingImg.values]) {
        final pid = intOf(e['pid']), url = str(e['url']), path = str(e['path']);
        final key = await db.getDevice(imgKeyName) ?? '';
        if (key.isEmpty) return;
        final bytes = await images?.load(url);
        if (bytes == null) {
          await _done(pid, url);
          continue;
        }
        try {
          await imageSender(key: key, path: path, jpeg: bytes);
        } on ImageKeyRefused {
          await db.setDevice(imgKeyName, '');
          return;
        } on ImageUploadFailed {
          return;
        } on ArgumentError {
          await _done(pid, url);
          continue;
        }
        try {
          final now = product('$pid');
          if (now != null) await saveStock(pid: pid, type: 'edit', body: {'edit': {'img': url}});
        } on StockRefused catch (x) {
          // no connection or not yet in step: try again later; anything else
          // (the item gone, the same picture already there) ends the wait
          if (x.message.contains('اتصال') || x.message.contains('المزامنة')) return;
        }
        await _done(pid, url);
      }
    } finally {
      imgSending = false;
      _watch();
    }
  }

  Future<void> _done(int pid, String url) async {
    if (str(pendingImg['$pid']?['url']) != url) return;
    pendingImg.remove('$pid');
    await _save();
    _changed();
  }
}
