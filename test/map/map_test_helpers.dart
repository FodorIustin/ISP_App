import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/map_geometry.dart';
import 'package:my_app/models/map_regions.dart';
import 'package:my_app/providers/world_map_providers.dart';
import 'package:my_app/services/map_asset_loader.dart';
import 'package:my_app/services/map_region_loader.dart';

MapGeometry? _cached;

/// The real map assets, decoded once per test file.
MapGeometry loadTestGeometry() => _cached ??= decodeMapGeometry(
      File('assets/map/world.json').readAsStringSync(),
      File('assets/map/detail.json').readAsStringSync(),
      File('assets/map/cities.json').readAsStringSync(),
      File('assets/map/water.json').readAsStringSync(),
    );

final _regions = <String, MapRegions>{};

/// One country's real regions file.
MapRegions loadTestRegions(String code) => _regions[code] ??=
    decodeMapRegions(File('assets/map/regions/$code.json').readAsStringSync());

/// The real regions, without the isolate (which widget tests can't wait for).
final testRegionsOverride = mapRegionsProvider.overrideWith((ref, code) async =>
    loadTestGeometry().countries[code]!.regionCount == 0 ? null : loadTestRegions(code));

/// As with the phone's "reduce motion" on: the online rings would pulse for ever, and
/// pumpAndSettle waits for animations to end.
void noMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}
