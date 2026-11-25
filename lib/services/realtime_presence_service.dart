import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import 'emulators.dart';

/// The project's Realtime Database (us-central1), or the emulator's in debug.
const realtimeDatabaseUrl =
    useEmulators ? emulatorDatabaseUrl : 'https://ispapp-9f09d-default-rtdb.firebaseio.com';

FirebaseDatabase realtimeDatabase() =>
    FirebaseDatabase.instanceFor(app: Firebase.app(), databaseURL: realtimeDatabaseUrl);

/// Whether this device is connected to the server. Notices a lost connection within
/// seconds, which Firestore does not.
Stream<bool> serverConnection() =>
    realtimeDatabase().ref('.info/connected').onValue.map((e) => e.snapshot.value == true);

/// "Online now" for the world map, following Firebase's "Build presence in Cloud
/// Firestore" pattern: the Realtime Database knows when a device's connection
/// drops (even if the app is killed), and a Cloud Function (onPresenceChanged)
/// turns that into aggregate counts.
///
/// Each device adds its own node /status/{uid}/connections/{pushId}, so a second
/// phone going offline does not mark the user offline. The user can only write
/// their own /status/{uid} (database.rules.json); nobody can read anyone else's.
///
/// Runs next to the old 60-second Firestore polling (PresenceService), which is
/// left as it is until the old map is removed.
class RealtimePresenceService {
  RealtimePresenceService({FirebaseAuth? auth, FirebaseDatabase? database})
      : _auth = auth ?? FirebaseAuth.instance,
        _db = database ?? realtimeDatabase();

  final FirebaseAuth _auth;
  final FirebaseDatabase _db;
  StreamSubscription<User?>? _authSub;
  StreamSubscription<DatabaseEvent>? _connectedSub;
  StreamSubscription<DatabaseEvent>? _keepOpenSub;
  String? _uid;

  /// Starts following sign-in / sign-out. Safe to call more than once.
  void start() {
    _authSub ??= _auth.authStateChanges().listen(_onUser);
  }

  Future<void> _onUser(User? user) async {
    if (user?.uid == _uid) return;
    await _leave();
    _uid = user?.uid;
    if (user == null) return;

    final status = _db.ref('status/${user.uid}');
    // Android closes a connection with nothing to listen to after a minute, which
    // would make the user look offline ('.info' does not count as listening)
    _keepOpenSub = status.onValue.listen((_) {}, onError: (Object e) => debugPrint('presence: $e'));
    // true each time this device (re)connects to the database
    _connectedSub = _db.ref('.info/connected').onValue.listen((event) async {
      if (event.snapshot.value != true) return;
      final key = status.child('connections').push().key!;
      try {
        // First tell the server what to do when this connection disappears
        // (app killed, network lost, phone asleep)...
        await status.onDisconnect().update({
          'connections/$key': null,
          'lastChanged': ServerValue.timestamp,
        });
        // ...then say this device is here. One write each way, so the Cloud
        // Function runs once per change.
        await status.update({
          'connections/$key': true,
          'lastChanged': ServerValue.timestamp,
        });
      } catch (e) {
        debugPrint('presence: $e');
      }
    });
  }

  /// Signed out (or another user signed in): stop, and let the server remove this
  /// device's connection. The old user's credentials are gone, so the app cannot
  /// delete it itself; dropping the connection makes the server run the
  /// onDisconnect registered while the user was signed in.
  Future<void> _leave() async {
    await _connectedSub?.cancel();
    _connectedSub = null;
    await _keepOpenSub?.cancel();
    _keepOpenSub = null;
    if (_uid != null) {
      await _db.goOffline();
      await _db.goOnline();
    }
  }

  Future<void> dispose() async {
    await _authSub?.cancel();
    _authSub = null;
    await _leave();
    _uid = null;
  }
}
