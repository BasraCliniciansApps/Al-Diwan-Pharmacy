// The Latin text of a package photo, read on the phone by the reader the app
// already has for suppliers' invoices (ML Kit, its model inside the app): it
// works with no network.
import 'package:flutter/services.dart';

const _channel = MethodChannel('diwan/import');

Future<String> _mlkit(String path) async {
  try {
    final words = await _channel.invokeMethod<List<Object?>>('image', {'path': path});
    return [for (final w in words ?? const []) if (w is Map) '${w['t']}'].join(' ');
  } on MissingPluginException {
    return '';
  } on PlatformException {
    return '';
  }
}

/// Tests replace it.
Future<String> Function(String path) readPackText = _mlkit;
