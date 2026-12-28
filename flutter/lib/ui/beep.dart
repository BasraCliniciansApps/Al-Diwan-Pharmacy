// The web's posBeep (pos.js). The sounds in assets/sounds are rendered from its
// own code by tool/gen_sounds.js; the small native channel written by
// tool/configure_android.py plays them and vibrates with the web's pattern.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum Beep { ok, low, unknown, block }

/// POS_SND's vibration patterns (navigator.vibrate: on, off, on...).
const beepVibration = {
  Beep.ok: [30],
  Beep.low: [40, 70, 40],
  Beep.unknown: [80, 50, 80],
  Beep.block: [50, 40, 50, 40, 50],
};

const _channel = MethodChannel('diwan/beep');
DateTime _lastOk = DateTime(0), _lastAlert = DateTime(0);

/// Forget when the last sound was, for tests.
@visibleForTesting
void beepReset() => _lastOk = _lastAlert = DateTime(0);

/// One sound for one action: an alert beats the plain one, and nothing repeats
/// straight away.
Future<void> beep(Beep kind) async {
  final now = DateTime.now();
  if (kind == Beep.ok) {
    if (now.difference(_lastAlert).inMilliseconds < 1200 || now.difference(_lastOk).inMilliseconds < 300) return;
    _lastOk = now;
  } else {
    if (now.difference(_lastAlert).inMilliseconds < 500) return;
    _lastAlert = now;
  }
  try {
    await _channel.invokeMethod<void>('play', {'sound': kind.name, 'vibrate': beepVibration[kind]});
  } catch (_) {
    // no sound is never an error (tests, other platforms)
  }
}
