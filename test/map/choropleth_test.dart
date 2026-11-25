import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/map_stats.dart';
import 'package:my_app/widgets/world_map_palette.dart';

void main() {
  test('buckets: 0 | 1–4 | 5–14 | 15+', () {
    expect(activityBucket(0), 0);
    expect(activityBucket(1), 1);
    expect(activityBucket(4), 1);
    expect(activityBucket(5), 2);
    expect(activityBucket(14), 2);
    expect(activityBucket(15), 3);
    expect(activityBucket(1000), 3);
  });

  test('labels follow the one constant', () {
    expect([for (var b = 0; b <= 3; b++) activityBucketLabel(b)], ['0', '1–4', '5–14', '15+']);
  });

  test('"fewer than 3" countries are coloured in the first step', () {
    const s = CountryStats(code: 'MN', fewerThan3: true);
    expect(s.bucket, 1);
    expect(s.isRestricted, isTrue);
  });

  for (final p in [WorldMapPalette.night, WorldMapPalette.day]) {
    test('${p.name}: blue land, Teal where there are teachers, Gold selection', () {
      expect(p.land.length, 7);
      for (final c in [...p.land, p.ocean]) {
        expect(c.b, greaterThan(c.r), reason: 'blue');
      }
      for (final l in p.land) {
        expect(l.computeLuminance(), greaterThan(p.ocean.computeLuminance()), reason: 'deeper ocean');
      }
      expect(p.activity, contains(WorldMapPalette.teal));
      expect(p.selectedOutline, WorldMapPalette.gold);
      expect(p.landFor(1), p.land.first);
      expect(p.landFor(7), p.land.last);
    });
  }
}
