// Instant pins: after a teacher saves where they are, ask the server to recount
// their country (functions/map/refresh.js, callable refreshMapCountry), so the map
// shows the change within seconds instead of at the next hourly recount.
//
// Best effort: the server allows one call a minute per user and the hourly recount
// catches anything missed, so a failure is never shown to the user.

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

/// Whether a profile save moved the teacher on the map (country or city).
bool mapPlaceChanged({
  required String? oldCountryCode,
  required String? oldCityId,
  required String? newCountryCode,
  required String? newCityId,
}) =>
    oldCountryCode != newCountryCode || oldCityId != newCityId;

class MapRefreshService {
  MapRefreshService({Future<void> Function(Map<String, dynamic> data)? call})
      : _call = call ?? _callFunction;

  final Future<void> Function(Map<String, dynamic> data) _call;

  static Future<void> _callFunction(Map<String, dynamic> data) async {
    // same region as the function (functions/index.js, MAP.region)
    await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('refreshMapCountry')
        .call<dynamic>(data);
  }

  /// Recount the signed-in user's country now. [previousCountryCode]: the country
  /// they just left, if any (the server uses it only until it remembers itself).
  /// Never throws.
  Future<void> refresh({String? previousCountryCode}) async {
    try {
      await _call({
        'previousCountryCode': ?previousCountryCode,
      });
    } catch (e) {
      // too soon (resource-exhausted), offline, ...: the hourly recount will do it
      debugPrint('map refresh skipped: $e');
    }
  }
}
