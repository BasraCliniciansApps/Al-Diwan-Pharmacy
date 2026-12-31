// Product images: downloaded once into app-private storage (not the gallery).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const webBase = 'https://basracliniciansapps.github.io/Al-Diwan-Pharmacy/';

class ImageStore {
  ImageStore(this.dir);
  final Directory dir;
  final _jobs = <String, Future<Uint8List?>>{};
  var _active = 0;

  static String _name(String s) {
    var h = 0xcbf29ce484222325;
    for (final c in s.codeUnits) {
      h = (h ^ c) * 0x100000001b3;
    }
    return '${h.toUnsigned(63).toRadixString(16)}_${s.length}';
  }

  /// A picture this phone just sent (data/image_upload.dart): kept under its
  /// address at once, as the web's ImgStore.localPut, so it shows offline too.
  Future<void> put(String img, Uint8List bytes) async {
    final url = Uri.parse(webBase).resolve(img);
    if (url.scheme != 'https') return;
    final file = File('${dir.path}/${_name(base64.encode(utf8.encode(url.toString())))}');
    await dir.create(recursive: true);
    await file.writeAsBytes(bytes);
    _jobs[img] = Future.value(bytes);
  }

  Future<Uint8List?> load(String img) => _jobs.putIfAbsent(img, () async {
        final r = await _load(img);
        if (r == null) _jobs.remove(img); // retry next time
        if (_jobs.length > 200) _jobs.remove(_jobs.keys.first);
        return r;
      });

  Future<Uint8List?> _load(String img) async {
    try {
      if (img.startsWith('data:')) return UriData.parse(img).contentAsBytes();
      final url = Uri.parse(webBase).resolve(img);
      if (url.scheme != 'https') return null;
      final file = File('${dir.path}/${_name(base64.encode(utf8.encode(url.toString())))}');
      if (await file.exists()) return await file.readAsBytes();
      while (_active >= 4) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      _active++;
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      try {
        final res = await (await client.getUrl(url)).close().timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) return null;
        final out = BytesBuilder();
        await for (final chunk in res.timeout(const Duration(seconds: 30))) {
          out.add(chunk);
          if (out.length > 8 * 1024 * 1024) return null;
        }
        final bytes = out.takeBytes();
        await dir.create(recursive: true);
        final tmp = File('${file.path}.part');
        await tmp.writeAsBytes(bytes);
        await tmp.rename(file.path);
        return bytes;
      } finally {
        _active--;
        client.close(force: true);
      }
    } catch (_) {
      return null;
    }
  }
}
