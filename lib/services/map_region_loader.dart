import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/services.dart' show AssetBundle;

import '../models/map_regions.dart';

String regionAsset(String countryCode) => 'assets/map/regions/$countryCode.json';

/// Loads one country's regions (file format: scripts/map/regions.mjs). Decoded in a
/// background isolate, like the map itself.
Future<MapRegions> loadMapRegions(AssetBundle bundle, String countryCode) async {
  final source = await bundle.loadString(regionAsset(countryCode), cache: false);
  return _build(await Isolate.run(() => _decode(source)));
}

/// Same without the isolate (tests).
MapRegions decodeMapRegions(String source) => _build(_decode(source));

typedef _Raw = ({List<Float32List> arcs, List<_RawRegion> regions});
typedef _RawRegion = ({String name, double x, double y, List<List<int>> rings});

_Raw _decode(String source) {
  final json = jsonDecode(source) as Map<String, dynamic>;
  final q = (json['q'] as num).toDouble();
  return (
    arcs: [for (final a in json['arcs'] as List) _arc(a as List, q)],
    regions: [
      for (final r in (json['regions'] as List).cast<Map<String, dynamic>>())
        (
          name: r['n'] as String? ?? '',
          x: ((r['l'] as List)[0] as num).toDouble(),
          y: ((r['l'] as List)[1] as num).toDouble(),
          rings: [for (final ring in r['a'] as List) (ring as List).cast<int>()],
        ),
    ],
  );
}

/// First point, then differences → points in map units.
Float32List _arc(List<dynamic> raw, double q) {
  final out = Float32List(raw.length);
  var x = 0, y = 0;
  for (var i = 0; i + 1 < raw.length; i += 2) {
    x += raw[i] as int;
    y += raw[i + 1] as int;
    out[i] = x / q;
    out[i + 1] = y / q;
  }
  return out;
}

MapRegions _build(_Raw raw) {
  final usedBy = <int, Set<int>>{}; // arc → regions
  final regions = <MapRegion>[];
  for (var i = 0; i < raw.regions.length; i++) {
    final r = raw.regions[i];
    final path = Path()..fillType = PathFillType.evenOdd;
    for (final ring in r.rings) {
      var first = true;
      for (final n in ring) {
        // ~n = arc n, walked backwards
        final id = n < 0 ? ~n : n;
        (usedBy[id] ??= {}).add(i);
        final arc = raw.arcs[id];
        final points = arc.length ~/ 2;
        // an arc starts where the previous one ended
        for (var k = first ? 0 : 1; k < points; k++) {
          final p = (n < 0 ? points - 1 - k : k) * 2;
          if (first) {
            path.moveTo(arc[p], arc[p + 1]);
            first = false;
          } else {
            path.lineTo(arc[p], arc[p + 1]);
          }
        }
      }
      path.close();
    }
    regions.add(MapRegion(
        name: r.name, label: Offset(r.x, r.y), path: path, bounds: path.getBounds()));
  }

  final borders = Path();
  usedBy.forEach((id, by) {
    if (by.length < 2) return;
    final arc = raw.arcs[id];
    borders.moveTo(arc[0], arc[1]);
    for (var k = 2; k < arc.length; k += 2) {
      borders.lineTo(arc[k], arc[k + 1]);
    }
  });
  return MapRegions(regions: regions, borders: borders);
}
