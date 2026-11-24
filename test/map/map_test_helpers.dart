import 'dart:io';

import 'package:my_app/models/map_geometry.dart';
import 'package:my_app/services/map_asset_loader.dart';

MapGeometry? _cached;

/// The real map assets, decoded once per test file.
MapGeometry loadTestGeometry() => _cached ??= decodeMapGeometry(
      File('assets/map/world.json').readAsStringSync(),
      File('assets/map/detail.json').readAsStringSync(),
      File('assets/map/cities.json').readAsStringSync(),
    );
