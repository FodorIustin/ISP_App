import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/map_geometry.dart';
import 'package:my_app/services/map_asset_loader.dart';

MapGeometry? _cached;

/// The real map assets, decoded once per test file.
MapGeometry loadTestGeometry() => _cached ??= decodeMapGeometry(
      File('assets/map/world.json').readAsStringSync(),
      File('assets/map/detail.json').readAsStringSync(),
      File('assets/map/cities.json').readAsStringSync(),
      File('assets/map/water.json').readAsStringSync(),
      File('assets/map/region_lines.json').readAsStringSync(),
    );

/// As with the phone's "reduce motion" on: the online rings would pulse for ever, and
/// pumpAndSettle waits for animations to end.
void noMotion(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}
