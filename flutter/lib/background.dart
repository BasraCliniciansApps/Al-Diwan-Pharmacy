// Uploading with the app closed: Android's WorkManager runs [uploadDispatcher]
// once there is a network, and again later while something still waits.
import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import 'boot.dart';
import 'data/upload_lease.dart';
import 'ui/app_state.dart';

const _task = 'diwan.upload';

/// This isolate's app, when it has one: the worker then only tells it to send.
AppState? _open;

@pragma('vm:entry-point')
void uploadDispatcher() => Workmanager().executeTask((task, input) async {
      final open = _open;
      if (open != null) return open.uploadNow();
      WidgetsFlutterBinding.ensureInitialized();
      DartPluginRegistrant.ensureInitialized();
      final lease = UploadLease();
      // the app is open: it sends by itself, and this is asked again later
      if (!await lease.claimWorker()) return false;
      AppState? state;
      try {
        state = await createState();
        return await state.uploadNow();
      } catch (_) {
        return false;
      } finally {
        state?.dispose();
        lease.release();
      }
    });

/// Asks Android for one run whenever [state] has something waiting. The app
/// works the same when this cannot be set up.
Future<void> watchUploads(AppState state) async {
  _open = state;
  try {
    await Workmanager().initialize(uploadDispatcher);
  } catch (_) {
    return;
  }
  Future<void> ask(ExistingWorkPolicy policy) async {
    try {
      await Workmanager().registerOneOffTask(_task, _task,
          constraints: Constraints(networkType: NetworkType.connected), existingWorkPolicy: policy, backoffPolicy: BackoffPolicy.exponential, backoffPolicyDelay: const Duration(minutes: 1));
    } catch (_) {}
  }

  var asked = false;
  state.addListener(() {
    final waiting = state.waitingUploads > 0;
    if (waiting && !asked) unawaited(ask(ExistingWorkPolicy.keep));
    asked = waiting;
  });
  // leaving the app: a fresh run, without an earlier one's long wait
  state.onPause = () {
    if (state.waitingUploads > 0) unawaited(ask(ExistingWorkPolicy.replace));
  };
}
