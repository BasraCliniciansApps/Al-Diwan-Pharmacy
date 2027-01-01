import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'background.dart';
import 'boot.dart';
import 'data/upload_lease.dart';
import 'ui/app.dart';
import 'ui/app_state.dart';
import 'ui/startup_error.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Tajawal', 'Aref Ruqaa'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  // Without this a failure here leaves a blank screen for ever.
  final AppState state;
  try {
    // a background upload under way finishes first
    await UploadLease().claimUi();
    state = await createState();
    await watchUploads(state);
  } catch (e) {
    runApp(StartupError('$e'));
    return;
  }
  runApp(DiwanApp(state));
}
