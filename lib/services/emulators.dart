import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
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

/// Nothing in here leads to the real project. The app id matters too: iOS stores the
/// sign-in per app id. Same values as in ios/Runner/AppDelegate.swift.
const FirebaseOptions emulatorOptions = FirebaseOptions(
  apiKey: 'AIzaSyDemoDemoDemoDemoDemoDemoDemoDemo0',
  appId: '1:30164116362:ios:00000000000000000000de',
  messagingSenderId: '30164116362',
  projectId: emulatorProject,
  storageBucket: '$emulatorProject.appspot.com',
  databaseURL: emulatorDatabaseUrl,
);

/// Seeded accounts use this domain. It is reserved (RFC 2606), so no real account can.
const String emulatorEmailDomain = '@example.com';

/// Firebase.initializeApp for the emulators; call it instead of that one.
///
/// The default app was already set up natively (AppDelegate) with the same options;
/// this only attaches to it. If the native app is the real one (Android, or a build
/// without the native part), this throws and nothing is replaced: replacing it would
/// put the emulator sign-in where the real one is stored.
Future<void> startWithEmulators() async {
  await Firebase.initializeApp(options: emulatorOptions);
  final actual = Firebase.app().options;
  if (actual.projectId != emulatorProject || actual.appId != emulatorOptions.appId) {
    throw StateError('USE_EMULATORS: expected $emulatorProject, got ${actual.projectId}');
  }
  await FirebaseAuth.instance.useAuthEmulator(_host, 9099);
  FirebaseFirestore.instance.useFirestoreEmulator(_host, 8080);
  FirebaseDatabase.instanceFor(app: Firebase.app(), databaseURL: emulatorDatabaseUrl)
      .useDatabaseEmulator(_host, 9000);
  FirebaseFunctions.instanceFor(region: 'us-central1').useFunctionsEmulator(_host, 5001);
  // no Storage emulator is started: uploads fail instead of going anywhere
  await FirebaseStorage.instance.useStorageEmulator(_host, 9199);

  if (_emulatorUser.isEmpty) return;
  const email = '$_emulatorUser$emulatorEmailDomain';
  try {
    if (FirebaseAuth.instance.currentUser?.email != email) {
      await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: 'emulator1');
    }
    debugPrint('EMULATORS: $emulatorProject, signed in as $email');
  } on FirebaseAuthException catch (e) {
    debugPrint('EMULATORS: could not sign in as $email (started and seeded?): $e');
  }
}

/// Real project, debug builds: an emulator account must never be used here. (Builds
/// before the native part of [startWithEmulators] saved it over the real sign-in.)
Future<void> dropEmulatorSession() async {
  if (!kDebugMode) return;
  if (!isEmulatorEmail(FirebaseAuth.instance.currentUser?.email)) return;
  debugPrint('Signed out a leftover emulator account.');
  await FirebaseAuth.instance.signOut();
}

bool isEmulatorEmail(String? email) =>
    email != null && email.toLowerCase().endsWith(emulatorEmailDomain);
