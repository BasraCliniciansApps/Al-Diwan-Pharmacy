import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'data/firebase_source.dart';
import 'data/firestore_source.dart';
import 'data/image_store.dart';
import 'data/local_db.dart';
import 'ui/app.dart';
import 'ui/app_state.dart';

const _build = String.fromEnvironment('BUILD_NUMBER', defaultValue: '0');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Tajawal', 'Aref Ruqaa'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  await Firebase.initializeApp(options: firebaseOptions);
  final db = await LocalDb.open(databaseFactory, path.join(await getDatabasesPath(), 'diwan.db'));
  final support = await getApplicationSupportDirectory();
  final state = AppState(
    db: db,
    remote: FirestoreSource(),
    auth: FirebaseAuthSource(),
    images: ImageStore(Directory(path.join(support.path, 'images'))),
    loadDrugJson: () => rootBundle.loadString('assets/drugdb.json'),
    version: '0.1.0 ($_build)',
  )..start();
  runApp(DiwanApp(state));
}
