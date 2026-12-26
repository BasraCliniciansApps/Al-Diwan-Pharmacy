// The web's posBeep: square-wave patterns played by the small native channel
// written by tool/configure_android.py, plus a vibration.
import 'package:flutter/services.dart';

enum Beep { ok, low, unknown, block }

const _patterns = {
  // [frequency, milliseconds, start delay]
  Beep.ok: [
    [1800, 150, 0]
  ],
  Beep.low: [
    [1500, 110, 0],
    [1500, 110, 190]
  ],
  Beep.unknown: [
    [350, 380, 0]
  ],
  Beep.block: [
    [900, 80, 0],
    [900, 80, 130],
    [900, 80, 260]
  ],
};

const _channel = MethodChannel('diwan/beep');
DateTime _lastOk = DateTime(0), _lastAlert = DateTime(0);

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
    if (kind != Beep.ok) await HapticFeedback.heavyImpact();
    await _channel.invokeMethod<void>('play', _patterns[kind]);
  } catch (_) {
    // no sound is never an error (tests, other platforms)
  }
}
