import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/realtime_presence_service.dart';

/// Real-time presence for the world map; started once when the signed-in shell
/// appears, then follows sign-in and sign-out by itself for the whole session.
final realtimePresenceProvider = Provider<RealtimePresenceService>((ref) {
  final service = RealtimePresenceService()..start();
  ref.onDispose(service.dispose);
  return service;
});
