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

  test('palette: grey for none, then the three activity colours', () {
    const p = WorldMapPalette.light;
    expect(p.fillFor(0), p.noTeachers);
    expect(p.fillFor(2), WorldMapPalette.teal);
    expect(p.fillFor(3), WorldMapPalette.royalBlue);
  });
}
