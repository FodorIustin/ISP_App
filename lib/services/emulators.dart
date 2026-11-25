import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
// part of firebase_core (no new package); only used here, in debug builds
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
// ignore: depend_on_referenced_packages, implementation_imports
import 'package:firebase_core_platform_interface/src/pigeon/messages.pigeon.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

/// Points the app at the local Firebase emulators:
///
///   flutter run --dart-define=USE_EMULATORS=true --dart-define=EMULATOR_USER=ana
///
/// Debug builds only: [kDebugMode] is a compile-time constant, so in profile and
/// release builds this is `false` whatever is passed, and the code below is not
/// even compiled in. See docs/world-map.md.
const bool useEmulators = kDebugMode && bool.fromEnvironment('USE_EMULATORS');

/// Seeded test account to sign in as (scripts/seed-map-emulators.sh).
const String _emulatorUser = String.fromEnvironment('EMULATOR_USER');

/// A "demo-" project exists only in the emulators, so nothing here can reach the
/// real project, even if an emulator is not running.
const String emulatorProject = 'demo-ispapp';
const String emulatorDatabaseUrl = 'https://$emulatorProject-default-rtdb.firebaseio.com';

const String _host = '127.0.0.1'; // the Simulator shares the Mac's network

/// The real options with everything that leads to the real project replaced. The
/// app id differs too, so a real account signed in on this Simulator is not picked
/// up (the sign-in is stored per app id).
FirebaseOptions emulatorOptions(FirebaseOptions real) => FirebaseOptions(
      apiKey: 'AIzaSyDemoDemoDemoDemoDemoDemoDemoDemo0',
      appId: real.appId.replaceFirst(RegExp(r'[0-9a-f]+$'), '00000000000000000000de'),
      messagingSenderId: real.messagingSenderId,
      projectId: emulatorProject,
      storageBucket: '$emulatorProject.appspot.com',
      databaseURL: emulatorDatabaseUrl,
      iosBundleId: real.iosBundleId,
    );

/// Firebase.initializeApp for the emulators; call it instead of that one.
Future<void> startWithEmulators(FirebaseOptions real) async {
  final demo = emulatorOptions(real);
  try {
    await Firebase.initializeApp(options: demo);
  } on FirebaseException catch (e) {
    if (e.code != 'duplicate-app') rethrow;
    // iOS sets up the default app from GoogleService-Info.plist before Dart runs, and
    // FlutterFire won't delete a default app: replace it with the demo one.
    await FirebaseAppHostApi().delete(defaultFirebaseAppName);
    // ignore: invalid_use_of_visible_for_testing_member
    MethodChannelFirebase.appInstances.remove(defaultFirebaseAppName);
    await Firebase.initializeApp(options: demo);
  }
  await _connect();
}

Future<void> _connect() async {
  final project = Firebase.app().options.projectId;
  if (project != emulatorProject) {
    throw StateError('USE_EMULATORS: expected $emulatorProject, got $project');
  }
  await FirebaseAuth.instance.useAuthEmulator(_host, 9099);
  FirebaseFirestore.instance.useFirestoreEmulator(_host, 8080);
  FirebaseDatabase.instanceFor(app: Firebase.app(), databaseURL: emulatorDatabaseUrl)
      .useDatabaseEmulator(_host, 9000);
  FirebaseFunctions.instanceFor(region: 'us-central1').useFunctionsEmulator(_host, 5001);
  // no Storage emulator is started: uploads fail instead of going anywhere
  await FirebaseStorage.instance.useStorageEmulator(_host, 9199);

  if (_emulatorUser.isEmpty) return;
  const email = '$_emulatorUser@example.com';
  if (FirebaseAuth.instance.currentUser?.email != email) {
    await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: 'emulator');
  }
  debugPrint('EMULATORS: $emulatorProject, signed in as $email');
}
