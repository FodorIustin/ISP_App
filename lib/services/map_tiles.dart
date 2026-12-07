import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Rect;
import 'package:flutter/services.dart' show AssetBundle;

/// The raster layers under the map's shapes (built by scripts/map/build_raster_tiles.mjs
/// from Natural Earth 1:50m; docs/world-map.md, "Map styles").
enum MapLayer {
  /// Shaded relief, grey: 128 = flat.
  relief,

  /// Ocean depth, grey: 0 = shallow, 255 = deepest.
  ocean,

  /// Natural land colours (with relief).
  physical,
}

/// One loaded tile: its image and the part of the map (map units) it covers.
class MapTile {
  MapTile(this.layer, this.z, this.rect, this.image);
  final MapLayer layer;
  final int z;
  final Rect rect;
  final ui.Image image;

  static final Rect source = Rect.fromLTWH(0, 0, MapTiles.tileSize.toDouble(), MapTiles.tileSize.toDouble());
}

/// Loads the raster tiles the map needs for what is on screen, from the bundled assets
/// (assets/map/tiles/), and keeps a few around. Notifies when a tile arrives, so the
/// map can repaint.
///
/// Level 0 (half a device pixel per map unit: the whole world) of every layer in use is
/// always kept; finer levels are loaded only for the visible part of the map, and the
/// least recently seen are dropped beyond [maxTiles].
class MapTiles extends ChangeNotifier {
  MapTiles(this._bundle);

  final AssetBundle _bundle;

  static const tileSize = 512;
  static const _root = 'assets/map/tiles';

  /// Finer tiles kept in memory (each 512 × 512, about 1 MB decoded).
  static const maxTiles = 48;

  _Manifest? _manifest;
  bool _manifestAsked = false;
  bool _disposed = false;

  /// Loaded tiles, least recently seen first (level-0 tiles live in [_base]).
  final _loaded = <String, MapTile>{}; // (insertion-ordered)
  final _base = <String, MapTile>{};
  final _loading = <String>{};
  final _level = <MapLayer, int>{};
  bool _notifyScheduled = false;

  /// The level drawn for [layer] at the last [show] (tiles of coarser levels are drawn
  /// under it while its own load).
  int levelOf(MapLayer layer) => _level[layer] ?? 0;

  /// The loaded tiles of [layer] to draw, coarse first: level 0 everywhere, then finer
  /// ones up to the current level.
  List<MapTile> tilesOf(MapLayer layer) {
    final max = levelOf(layer);
    return [
      for (final t in _base.values)
        if (t.layer == layer) t,
      for (final t in _loaded.values)
        if (t.layer == layer && t.z <= max) t,
    ]..sort((a, b) => a.z.compareTo(b.z));
  }

  /// Whether any tile of [layer] is loaded.
  bool has(MapLayer layer) => _base.values.any((t) => t.layer == layer);

  /// The map shows [visible] (map units) at [pixelsPerUnit] device pixels per map unit,
  /// with these [layers]: loads what is missing.
  void show(Set<MapLayer> layers, Rect visible, double pixelsPerUnit) {
    final manifest = _manifest;
    if (manifest == null) {
      _loadManifest(() => show(layers, visible, pixelsPerUnit));
      return;
    }
    for (final layer in layers) {
      final levels = manifest.layers[layer];
      if (levels == null || levels.isEmpty) continue;
      // the coarsest level that is still sharp enough (a little upscaling is fine)
      var z = levels.keys.reduce(math.max);
      for (final level in levels.keys.toList()..sort()) {
        if (manifest.scales[level]! >= pixelsPerUnit * 0.7) {
          z = level;
          break;
        }
      }
      _level[layer] = z;
      _want(layer, 0, null); // all of level 0
      if (z > 0) _want(layer, z, visible.inflate(visible.longestSide * 0.15));
    }
  }

  void _want(MapLayer layer, int z, Rect? area) {
    final manifest = _manifest!;
    final level = manifest.layers[layer]![z];
    if (level == null) return;
    final unit = tileSize / manifest.scales[z]!;
    var x0 = 0, x1 = level.cols - 1, y0 = 0, y1 = level.rows - 1;
    if (area != null) {
      x0 = math.max(x0, (area.left / unit).floor());
      x1 = math.min(x1, (area.right / unit).floor());
      y0 = math.max(y0, (area.top / unit).floor());
      y1 = math.min(y1, (area.bottom / unit).floor());
    }
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        if (!level.tiles.contains(y * level.cols + x)) continue; // nothing there
        final key = '${layer.name}/${z}_${x}_$y';
        if (z == 0 ? _base.containsKey(key) : _touch(key)) continue;
        if (!_loading.add(key)) continue;
        unawaited(_load(key, layer, z, Rect.fromLTWH(x * unit, y * unit, unit, unit)));
      }
    }
  }

  /// Marks a finer tile as just seen; false if it isn't loaded.
  bool _touch(String key) {
    final t = _loaded.remove(key);
    if (t == null) return false;
    _loaded[key] = t;
    return true;
  }

  Future<void> _load(String key, MapLayer layer, int z, Rect rect) async {
    try {
      final data = await _bundle.load('$_root/$key.webp');
      final buffer = await ui.ImmutableBuffer.fromUint8List(data.buffer.asUint8List());
      final codec = await ui.instantiateImageCodecFromBuffer(buffer);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (_disposed) {
        frame.image.dispose();
        return;
      }
      final tile = MapTile(layer, z, rect, frame.image);
      if (z == 0) {
        _base[key] = tile;
      } else {
        _loaded[key] = tile;
        while (_loaded.length > maxTiles) {
          final oldest = _loaded.keys.first;
          // (a picture still drawing it keeps its own reference)
          _loaded.remove(oldest)!.image.dispose();
        }
      }
      _scheduleNotify();
    } catch (e) {
      debugPrint('map tile $key: $e');
    } finally {
      _loading.remove(key);
    }
  }

  /// One repaint for tiles arriving together.
  void _scheduleNotify() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    Timer(const Duration(milliseconds: 16), () {
      _notifyScheduled = false;
      if (!_disposed) notifyListeners();
    });
  }

  void _loadManifest(VoidCallback then) {
    if (_manifestAsked) return;
    _manifestAsked = true;
    unawaited(() async {
      try {
        final json = jsonDecode(await _bundle.loadString('$_root/manifest.json'));
        _manifest = _Manifest.parse(json as Map<String, dynamic>);
        if (!_disposed) then();
      } catch (e) {
        debugPrint('map tiles: no manifest ($e)');
      }
    }());
  }

  @override
  void dispose() {
    _disposed = true;
    for (final t in [..._base.values, ..._loaded.values]) {
      t.image.dispose();
    }
    _base.clear();
    _loaded.clear();
    super.dispose();
  }
}

class _Level {
  _Level(this.cols, this.rows, this.tiles);
  final int cols;
  final int rows;
  final Set<int> tiles;
}

class _Manifest {
  _Manifest(this.scales, this.layers);

  /// Pixels per map unit, by level.
  final Map<int, double> scales;
  final Map<MapLayer, Map<int, _Level>> layers;

  static _Manifest parse(Map<String, dynamic> json) {
    if (json['tile'] != MapTiles.tileSize) throw const FormatException('tile size');
    final scales = {
      for (final l in json['levels'] as List) (l['z'] as num).toInt(): (l['scale'] as num).toDouble(),
    };
    final layers = <MapLayer, Map<int, _Level>>{};
    for (final layer in MapLayer.values) {
      final levels = (json['layers'] as Map<String, dynamic>)[layer.name] as Map<String, dynamic>?;
      if (levels == null) continue;
      layers[layer] = {
        for (final e in levels.entries)
          int.parse(e.key): _Level(
            (e.value['cols'] as num).toInt(),
            (e.value['rows'] as num).toInt(),
            {for (final t in e.value['tiles'] as List) (t as num).toInt()},
          ),
      };
    }
    return _Manifest(scales, layers);
  }
}
