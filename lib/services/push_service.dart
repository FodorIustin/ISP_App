import 'dart:async';
import 'dart:io' show Platform;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'emulators.dart' show useEmulators;
import 'session.dart';

/// Push notifications (functions/accounts/push.js sends them):
///   "New request"     to admins, when someone confirms their email
///   "You're approved" to the person, when an admin approves them
///
/// Once the person has an account that is waiting or approved, the app asks for
/// permission (iOS shows its question once), gets this phone's token and gives it to
/// the server (registerPushToken). Signing out takes it back first (AuthService.signOut).
/// The phone's token is never stored in Firestore by the app.
///
/// Off with the local emulators (there is no FCM there); the server side is tested in
/// the emulators with a stand-in (functions/test-emulator/push.emulator.test.js), the real
/// delivery on an iPhone after deployment (docs/accounts.md).
class PushService {
  PushService._();
  static final instance = PushService._();

  bool _started = false;
  String? _registeredFor; // uid the current token was given to
  String? _token;
  StreamSubscription<String>? _refreshSub;

  /// Where tapping a notification leads; main.dart sets it to the router.
  void Function(String route)? openRoute;

  FirebaseMessaging get _fcm => FirebaseMessaging.instance;
  FirebaseFunctions get _functions => FirebaseFunctions.instanceFor(region: 'us-central1');

  /// Follows the session. Called once from main().
  void start() {
    if (_started || useEmulators) return;
    _started = true;
    appSession.addListener(_onSession);
    // a notification shown while the app is open, too
    unawaited(_fcm
        .setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true)
        .catchError((Object e) => debugPrint('push: $e')));
    FirebaseMessaging.onMessageOpenedApp.listen(_opened);
    unawaited(_openInitial());
    _onSession();
  }

  /// Screens for each notification (the router still checks who may open them).
  @visibleForTesting
  static String? routeFor(Map<String, dynamic> data) => switch (data['type']) {
        'new_request' => '/admin/requests',
        'approved' => '/home',
        _ => null,
      };

  /// The app was opened by tapping a notification.
  Future<void> _openInitial() async {
    try {
      final m = await _fcm.getInitialMessage();
      if (m != null) _opened(m);
    } catch (e) {
      debugPrint('push: $e');
    }
  }

  void _opened(RemoteMessage m) {
    final route = routeFor(m.data);
    if (route == null) return;
    // after the start screen has done its work
    Future.delayed(const Duration(seconds: 2), () => openRoute?.call(route));
  }

  void _onSession() {
    final uid = appSession.user?.uid;
    final wants = uid != null &&
        (appSession.stage == SessionStage.pending || appSession.stage == SessionStage.approved);
    if (wants && _registeredFor != uid) unawaited(_register(uid));
  }

  Future<void> _register(String uid) async {
    _registeredFor = uid;
    try {
      final settings = await _fcm.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      if (!kIsWeb && Platform.isIOS) {
        // iOS: the Apple token comes first (needs the Push capability, docs/accounts.md)
        final apns = await _fcm.getAPNSToken();
        if (apns == null) {
          debugPrint('push: no APNs token (Push capability not set up yet?)');
          _registeredFor = null;
          return;
        }
      }
      final token = await _fcm.getToken();
      if (token == null) return;
      await _send(token);
      _refreshSub ??= _fcm.onTokenRefresh.listen((t) => unawaited(_send(t)));
    } catch (e) {
      debugPrint('push: $e');
      _registeredFor = null; // try again at the next change
    }
  }

  Future<void> _send(String token) async {
    _token = token;
    await _functions.httpsCallable('registerPushToken').call<dynamic>({
      'token': token,
      'platform': Platform.isIOS ? 'ios' : 'android',
    });
  }

  /// Before signing out: this phone stops receiving this person's notifications.
  /// Best effort, never blocks the sign-out for long.
  Future<void> forgetThisDevice() async {
    final token = _token;
    _registeredFor = null;
    _token = null;
    if (token == null || useEmulators) return;
    try {
      await _functions
          .httpsCallable('unregisterPushToken')
          .call<dynamic>({'token': token}).timeout(const Duration(seconds: 4));
    } catch (e) {
      debugPrint('push: $e');
    }
  }
}
