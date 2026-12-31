// «صورة المادة» (catalog.js quickImgUpload, imgstore.js): the picture goes to
// the web's own picture folder on GitHub (images/med_<time>.jpg on main), with
// the key («مفتاح GitHub») pasted once on this phone, as the web keeps it on
// each device. The one other route to the internet in this app: one address,
// one PUT of one new file, the key never leaves the phone otherwise.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const imageRepo = 'BasraCliniciansApps/Al-Diwan-Pharmacy';
const imageRaw = 'https://raw.githubusercontent.com/$imageRepo/main/';

/// The key was refused (401): it is forgotten, and asked for again.
class ImageKeyRefused implements Exception {}

/// The upload did not go through; [offline] without a connection.
class ImageUploadFailed implements Exception {
  ImageUploadFailed(this.offline);
  final bool offline;
}

/// The path of a new picture: images/med_<ms>.jpg.
String imagePath(DateTime now) => 'images/med_${now.millisecondsSinceEpoch}.jpg';

/// A key as the web takes it: pasted, without spaces around it.
bool imageKeyLooksRight(String key) => RegExp(r'^(ghp_|github_pat_)[A-Za-z0-9_]{20,}$').hasMatch(key.trim());

/// PUTs [jpeg] at [path] (images/…) and returns its raw address. As the web:
/// a file already there (422 about its sha) counts as sent; 409 is tried again.
Future<String> uploadImage({required String key, required String path, required Uint8List jpeg, HttpClient? client}) async {
  if (!RegExp(r'^images/med_\d{10,16}\.jpg$').hasMatch(path)) throw ArgumentError('upload refused: $path');
  final http = client ?? HttpClient();
  http.connectionTimeout = const Duration(seconds: 15);
  final uri = Uri.https('api.github.com', '/repos/$imageRepo/contents/$path');
  final body = utf8.encode(jsonEncode({'message': 'صورة دواء: ${path.split('/').last}', 'content': base64Encode(jpeg)}));
  try {
    for (var i = 0; i < 5; i++) {
      final req = await http.openUrl('PUT', uri);
      req.headers
        ..set(HttpHeaders.authorizationHeader, 'token ${key.trim()}')
        ..set(HttpHeaders.contentTypeHeader, 'application/json')
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..set(HttpHeaders.userAgentHeader, 'diwan-pharmacy-app');
      req.add(body);
      final res = await req.close().timeout(const Duration(seconds: 60));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode == 200 || res.statusCode == 201 || (res.statusCode == 422 && RegExp('sha', caseSensitive: false).hasMatch(text))) return '$imageRaw$path';
      if (res.statusCode == 401) throw ImageKeyRefused();
      if (res.statusCode == 409 || RegExp(r'but expected|is at').hasMatch(text)) {
        await Future<void>.delayed(Duration(milliseconds: 1200 * (i + 1)));
        continue;
      }
      throw ImageUploadFailed(false);
    }
    throw ImageUploadFailed(false);
  } on SocketException {
    throw ImageUploadFailed(true);
  } on HandshakeException {
    throw ImageUploadFailed(true);
  } on HttpException {
    throw ImageUploadFailed(true);
  } on TimeoutException {
    throw ImageUploadFailed(true);
  } finally {
    if (client == null) http.close();
  }
}
