import 'package:flutter/painting.dart';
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

  test('navy land on a light sea; three distinct steps up to Teal; Gold for selected, online', () {
    const p = WorldMapPalette.day;
    double contrast(Color a, Color b) {
      final l = [a.computeLuminance(), b.computeLuminance()]..sort();
      return (l[1] + 0.05) / (l[0] + 0.05);
    }

    expect(p.land.b, greaterThan(p.land.r));
    expect(contrast(p.land, p.ocean), greaterThan(4.5));
    expect(p.fillFor(0), p.land, reason: 'the legend swatch is the land');
    expect(p.fillFor(3), WorldMapPalette.teal);
    final steps = [for (var b = 1; b <= 3; b++) p.fillFor(b)];
    for (final s in steps) {
      expect(contrast(s, p.land), greaterThan(3), reason: 'clear against land without teachers');
    }
    expect(contrast(steps[0], steps[1]), greaterThan(1.25));
    expect(contrast(steps[1], steps[2]), greaterThan(1.25));
    expect(contrast(p.chipText, p.chip), greaterThan(7), reason: 'legend');
    expect([p.selectedOutline, p.online], [WorldMapPalette.gold, WorldMapPalette.gold]);
  });
}
