import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/services.dart' show AssetBundle;

import '../models/map_geometry.dart';
import 'country_names.dart';

/// Loads the map assets made by scripts/map/build_map_data.js.
///
/// The slow part (decoding ~1.4 MB of JSON and scaling every coordinate) runs in a
/// background isolate so the UI never stutters. Flutter [Path]s can only be built
/// on the UI isolate, so the isolate hands back plain number arrays and the paths
/// are built here, once; the provider then keeps them for the whole session.
Future<MapGeometry> loadMapGeometry(AssetBundle bundle) async {
  final sources = await Future.wait([
    bundle.loadString('assets/map/world.json', cache: false),
    bundle.loadString('assets/map/detail.json', cache: false),
    bundle.loadString('assets/map/cities.json', cache: false),
    bundle.loadString('assets/map/water.json', cache: false),
    bundle.loadString('assets/map/region_lines.json', cache: false),
  ]);
  final raw = await Isolate.run(
      () => _decode(sources[0], sources[1], sources[2], sources[3], sources[4]));
  return _build(raw);
}

/// Same as [loadMapGeometry] without the isolate (tests, small tools).
MapGeometry decodeMapGeometry(
        String world, String detail, String cities, String water, String regionLines) =>
    _build(_decode(world, detail, cities, water, regionLines));

// ── Isolate side: JSON → plain arrays ────────────────────────────────────────

class _RawShape {
  _RawShape(this.world, this.detail);
  final List<Float32List> world;
  final List<Float32List> detail;
}

class _RawCountry {
  _RawCountry(this.code, this.name, this.names, this.bbox, this.focus, this.label,
      this.regions, this.shade, this.shortName, this.labelTier, this.shape);
  final String code;
  final String name;
  final Map<String, String> names;
  final List<double> bbox;
  final List<double> focus;
  final List<double> label;
  final int regions;
  final int shade;
  final String shortName;
  final int labelTier;
  final _RawShape shape;
}

class _RawDisputed {
  _RawDisputed(this.name, this.shade, this.shape);
  final String name;
  final int shade;
  final _RawShape shape;
}

class _RawCity {
  _RawCity(this.id, this.name, this.region, this.x, this.y);
  final String id;
  final String name;
  final String? region;
  final double x;
  final double y;
}

class _Raw {
  _Raw(this.width, this.height, this.countries, this.disputed, this.cities, this.lakes,
      this.rivers, this.regionLinesWorld, this.regionLinesDetail, this.regionLineCountries);
  final double width;
  final double height;
  final List<_RawCountry> countries;
  final List<_RawDisputed> disputed;
  final Map<String, List<_RawCity>> cities;
  final List<Float32List> lakes;
  final List<Float32List> rivers;
  final Map<String, Map<int, List<Float32List>>> regionLinesWorld;
  final Map<String, Map<int, List<Float32List>>> regionLinesDetail;
  final Set<String> regionLineCountries;
}

List<Float32List> _rings(List<dynamic> rings, double q) => [
      for (final ring in rings)
        Float32List.fromList([for (final v in ring as List) (v as num) / q]),
    ];

/// First point, then differences → points in map units.
Float32List decodeDeltas(List<dynamic> raw, double q) {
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

List<double> _doubles(dynamic list) => [for (final v in list as List) (v as num).toDouble()];

_Raw _decode(
    String worldSrc, String detailSrc, String citiesSrc, String waterSrc, String regionLinesSrc) {
  final regionLines = jsonDecode(regionLinesSrc) as Map<String, dynamic>;
  final rq = (regionLines['q'] as num).toDouble();
  Map<String, Map<int, List<Float32List>>> regionLevel(String level) => {
        for (final e in (regionLines[level] as Map<String, dynamic>).entries)
          e.key: {
            for (final b in (e.value as Map<String, dynamic>).entries)
              int.parse(b.key): [for (final l in b.value as List) decodeDeltas(l as List, rq)],
          },
      };
  final water = jsonDecode(waterSrc) as Map<String, dynamic>;
  List<Float32List> lines(String key) => [
        for (final l in water[key] as List) decodeDeltas(l as List, (water['q'] as num).toDouble()),
      ];
  final world = jsonDecode(worldSrc) as Map<String, dynamic>;
  final detail = jsonDecode(detailSrc) as Map<String, dynamic>;
  final cities = jsonDecode(citiesSrc) as Map<String, dynamic>;
  final wq = (world['q'] as num).toDouble();
  final dq = (detail['q'] as num).toDouble();
  final proj = world['projection'] as Map<String, dynamic>;

  final wc = world['countries'] as Map<String, dynamic>;
  final dc = detail['countries'] as Map<String, dynamic>;
  final countries = <_RawCountry>[];
  for (final entry in wc.entries) {
    final w = entry.value as Map<String, dynamic>;
    final d = dc[entry.key] as Map<String, dynamic>?;
    if (d == null) throw StateError('detail.json has no ${entry.key}');
    countries.add(_RawCountry(
      entry.key,
      w['name'] as String,
      (w['names'] as Map<String, dynamic>? ?? const {}).cast<String, String>(),
      _doubles(w['bbox']),
      _doubles(w['focus']),
      _doubles(w['label']),
      w['regions'] as int? ?? 0,
      w['shade'] as int? ?? 0,
      w['short'] as String? ?? w['name'] as String,
      w['labelTier'] as int? ?? 3,
      _RawShape(_rings(w['p'] as List, wq), _rings(d['p'] as List, dq)),
    ));
  }

  final wd = world['disputed'] as List;
  final dd = detail['disputed'] as List;
  final detailByName = {for (final d in dd) (d as Map)['name']: d};
  final disputed = <_RawDisputed>[
    for (final w in wd.cast<Map<String, dynamic>>())
      _RawDisputed(
        w['name'] as String,
        w['shade'] as int? ?? 0,
        _RawShape(
          _rings(w['p'] as List, wq),
          _rings((detailByName[w['name']] ?? w)['p'] as List,
              detailByName.containsKey(w['name']) ? dq : wq),
        ),
      ),
  ];

  final cityMap = <String, List<_RawCity>>{};
  (cities['cities'] as Map<String, dynamic>).forEach((code, list) {
    cityMap[code] = [
      for (final c in (list as List).cast<Map<String, dynamic>>())
        _RawCity(c['id'] as String, c['name'] as String, c['region'] as String?,
            (c['x'] as num).toDouble(), (c['y'] as num).toDouble()),
    ];
  });

  return _Raw((proj['width'] as num).toDouble(), (proj['height'] as num).toDouble(),
      countries, disputed, cityMap, lines('lakes'), lines('rivers'), regionLevel('world'),
      regionLevel('detail'), (regionLines['detail'] as Map<String, dynamic>).keys.toSet());
}

// ── UI side: arrays → Paths ──────────────────────────────────────────────────

Path _path(List<Float32List> rings, {bool close = true}) {
  // even-odd: a ring inside another (Lesotho in South Africa, San Marino in
  // Italy) is a hole, so neighbours never paint over each other
  final path = Path()..fillType = PathFillType.evenOdd;
  for (final r in rings) {
    path.moveTo(r[0], r[1]);
    for (var i = 2; i < r.length; i += 2) {
      path.lineTo(r[i], r[i + 1]);
    }
    if (close) path.close();
  }
  return path;
}

Rect _rect(List<double> b) => Rect.fromLTRB(b[0], b[1], b[2], b[3]);

MapGeometry _build(_Raw raw) {
  final countries = <String, MapCountryShape>{};
  for (final c in raw.countries) {
    countries[c.code] = MapCountryShape(
      code: c.code,
      bbox: _rect(c.bbox),
      focus: _rect(c.focus),
      label: Offset(c.label[0], c.label[1]),
      world: _path(c.shape.world),
      detail: _path(c.shape.detail),
      regionCount: c.regions,
      shade: c.shade,
      shortName: c.shortName,
      labelTier: c.labelTier,
    );
  }
  final disputed = [
    for (final d in raw.disputed)
      () {
        final detail = _path(d.shape.detail);
        return MapDisputedShape(
          name: d.name,
          shade: d.shade,
          bbox: detail.getBounds(),
          world: _path(d.shape.world),
          detail: detail,
        );
      }(),
  ];
  final cities = {
    for (final e in raw.cities.entries)
      e.key: [
        for (final c in e.value)
          MapCity(id: c.id, name: c.name, region: c.region, position: Offset(c.x, c.y)),
      ],
  };
  return MapGeometry(
    size: Size(raw.width, raw.height),
    countries: countries,
    disputed: disputed,
    cities: cities,
    lakes: _path(raw.lakes),
    rivers: _path(raw.rivers, close: false),
    // one path per country, size bucket and level: the GPU then skips the countries off
    // screen, and the painter skips the buckets still too small to draw
    regionLines: {
      for (final code in raw.regionLineCountries)
        code: {
          for (final b in {
            ...?raw.regionLinesWorld[code]?.keys,
            ...?raw.regionLinesDetail[code]?.keys,
          })
            b: (
              world: _path(raw.regionLinesWorld[code]?[b] ?? const [], close: false),
              detail: _path(raw.regionLinesDetail[code]?[b] ?? const [], close: false),
            ),
        },
    },
    names: CountryNames(
      english: {for (final c in raw.countries) c.code: c.name},
      translated: {for (final c in raw.countries) c.code: c.names},
    ),
  );
}
