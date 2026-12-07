import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/services/map_projection.dart';
import 'package:my_app/services/map_tiles.dart';

/// The real tiles, read from disk, counting what is asked for.
class _DiskBundle extends CachingAssetBundle {
  final asked = <String>[];

  @override
  Future<ByteData> load(String key) async {
    asked.add(key);
    return ByteData.sublistView(Uint8List.fromList(File(key).readAsBytesSync()));
  }
}

void main() {
  final manifest = jsonDecode(File('assets/map/tiles/manifest.json').readAsStringSync())
      as Map<String, dynamic>;

  test('manifest: 512 px tiles at 0.5, 1 and 2 px per map unit; every listed tile exists', () {
    expect(manifest['tile'], MapTiles.tileSize);
    expect([for (final l in manifest['levels'] as List) l['scale']], [0.5, 1, 2]);
    var bytes = 0;
    final layers = manifest['layers'] as Map<String, dynamic>;
    expect(layers.keys, unorderedEquals(['relief', 'ocean', 'physical']));
    layers.forEach((layer, levels) {
      (levels as Map<String, dynamic>).forEach((z, level) {
        final cols = level['cols'] as int;
        for (final t in level['tiles'] as List) {
          final f = File('assets/map/tiles/$layer/${z}_${(t as int) % cols}_${t ~/ cols}.webp');
          expect(f.existsSync(), isTrue, reason: f.path);
          bytes += f.lengthSync();
        }
      });
    });
    // the whole pyramid stays small (docs/world-map.md, "Map styles")
    expect(bytes, lessThan(4 * 1024 * 1024));
    // ocean depth is smooth: not shipped at the finest level
    expect((layers['ocean'] as Map).containsKey('2'), isFalse);
  });

  testWidgets('loads level 0 everywhere and finer tiles only where the map is looked at',
      (tester) async {
    final bundle = _DiskBundle();
    final tiles = MapTiles(bundle);
    addTearDown(tiles.dispose);
    var notified = 0;
    tiles.addListener(() => notified++);

    await tester.runAsync(() async {
      // the world on a phone: level 0 is sharp enough
      final world = Rect.fromLTWH(0, 0, MapProjection.width, MapProjection.height);
      tiles.show({MapLayer.relief}, world, 0.3);
      for (var i = 0; i < 50 && !tiles.has(MapLayer.relief); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(tiles.levelOf(MapLayer.relief), 0);
      expect(tiles.tilesOf(MapLayer.relief).every((t) => t.z == 0), isTrue);
      expect(notified, greaterThan(0));
      expect(bundle.asked.where((k) => k.contains('/ocean/')), isEmpty, reason: 'not asked for');

      // zoomed into Romania at 3 device px per unit: level 2, only tiles around it
      final ro = MapProjection.project(25, 45.8);
      final around = Rect.fromCenter(center: ro, width: 400, height: 300);
      bundle.asked.clear();
      tiles.show({MapLayer.relief}, around, 3);
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(tiles.levelOf(MapLayer.relief), 2);
      final fine = [for (final t in tiles.tilesOf(MapLayer.relief)) if (t.z == 2) t];
      expect(fine, isNotEmpty);
      for (final t in fine) {
        expect(t.rect.overlaps(around.inflate(around.longestSide * 0.15)), isTrue);
      }
      expect(bundle.asked.length, lessThan(10), reason: 'only what is on screen: ${bundle.asked}');
      // coarse first, so the fine ones are drawn over them
      final zs = [for (final t in tiles.tilesOf(MapLayer.relief)) t.z];
      expect(zs, orderedEquals([...zs]..sort()));

      // a tile already loaded is not asked for again
      bundle.asked.clear();
      tiles.show({MapLayer.relief}, around, 3);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(bundle.asked, isEmpty);
    });
  });

  testWidgets('no tiles bundled: nothing breaks, nothing is drawn', (tester) async {
    final tiles = MapTiles(_MissingBundle());
    addTearDown(tiles.dispose);
    await tester.runAsync(() async {
      tiles.show(MapLayer.values.toSet(), const Rect.fromLTWH(0, 0, 100, 100), 1);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(tiles.tilesOf(MapLayer.relief), isEmpty);
  });
}

class _MissingBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => Future.error(StateError('no $key'));
}
