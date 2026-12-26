// Applies an abstract write (writes.dart) to a plain document, the way the
// server does: used for the pending-sales overlay and in tests.
import '../js.dart';

void _merge(Map<String, dynamic> into, Map data) {
  data.forEach((k, v) {
    final key = '$k';
    if (v is Map && v.containsKey(r'$del')) {
      into.remove(key);
    } else if (v is Map && v.containsKey(r'$inc')) {
      into[key] = tidy(num0(into[key]) + num0(v[r'$inc']));
    } else if (v is Map && v.containsKey(r'$serverTs')) {
      return;
    } else if (v is Map) {
      final cur = into[key];
      final m = cur is Map ? Map<String, dynamic>.from(cur) : <String, dynamic>{};
      _merge(m, v);
      into[key] = m;
    } else {
      into[key] = v;
    }
  });
}

/// The document after [write]; [doc] itself is not changed. `update` replaces
/// whole fields, `setMerge` merges maps.
Json applyWrite(Map<String, dynamic>? doc, Map write) {
  final data = write['data'] as Map;
  if (write['m'] == 'set') {
    final out = <String, dynamic>{};
    _merge(out, data);
    return out;
  }
  final out = Map<String, dynamic>.from(doc ?? const {});
  _merge(out, data);
  return out;
}
