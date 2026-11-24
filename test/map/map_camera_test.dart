import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/services/map_camera.dart';

import 'map_test_helpers.dart';

void main() {
  const viewport = Size(390, 700);
  const sheet = 280.0; // 40% of the map area
  const pad = 24.0;
  final g = loadTestGeometry();
  final minScale = MapCamera.minScale(viewport, g.size);

  Rect onScreen(Matrix4 m, Rect r) =>
      Rect.fromPoints(MapCamera.toScreen(m, r.topLeft), MapCamera.toScreen(m, r.bottomRight));

  test('fly-to fits Romania above the sheet, centred, as large as possible', () {
    final ro = g.countries['RO']!.focus;
    final m = MapCamera.fit(ro, viewport,
        padding: const EdgeInsets.fromLTRB(pad, pad, pad, sheet + pad), minScale: minScale);
    final r = onScreen(m, ro);
    const area = Rect.fromLTRB(pad, pad, 390 - pad, 700 - sheet - pad);
    // inside the free area (small rounding allowed)…
    expect(r.left, greaterThanOrEqualTo(area.left - 0.01));
    expect(r.right, lessThanOrEqualTo(area.right + 0.01));
    expect(r.top, greaterThanOrEqualTo(area.top - 0.01));
    expect(r.bottom, lessThanOrEqualTo(area.bottom + 0.01));
    // …touching it on one axis (largest fit) and centred in it
    expect(
      (r.width - area.width).abs() < 0.01 || (r.height - area.height).abs() < 0.01,
      isTrue,
    );
    expect(r.center.dx, closeTo(area.center.dx, 0.01));
    expect(r.center.dy, closeTo(area.center.dy, 0.01));
  });

  test('zoom is clamped: a tiny country stops at max zoom', () {
    final va = g.countries['VA']!.focus;
    final m = MapCamera.fit(va, viewport, minScale: minScale);
    expect(MapCamera.scaleOf(m), MapCamera.maxScale);
  });

  test('min zoom shows the whole world', () {
    final m = MapCamera.fit(Offset.zero & g.size, viewport, minScale: minScale);
    expect(MapCamera.scaleOf(m), closeTo(minScale, 1e-9));
    final r = onScreen(m, Offset.zero & g.size);
    expect(r.width, lessThanOrEqualTo(viewport.width + 0.01));
    expect(r.height, lessThanOrEqualTo(viewport.height + 0.01));
  });

  test('panning is limited: the map cannot be dragged off screen', () {
    final far = Matrix4.diagonal3Values(2, 2, 1)..setTranslationRaw(5000, -99999, 0);
    final c = MapCamera.clampPan(far, viewport, g.size);
    final t = c.getTranslation();
    expect(t.x, viewport.width / 2); // left edge of the map at most at the centre
    expect(t.y, viewport.height / 2 - g.size.height * 2); // bottom edge at least at the centre
    final ok = Matrix4.diagonal3Values(2, 2, 1)..setTranslationRaw(-100, -100, 0);
    expect(identical(MapCamera.clampPan(ok, viewport, g.size), ok), isTrue);
  });

  test('centreOn puts the point in the middle of the area', () {
    final p = g.cities['RO']!.first.position;
    const area = Rect.fromLTRB(0, 0, 390, 420);
    final m = MapCamera.centreOn(p, 5, area);
    final s = MapCamera.toScreen(m, p);
    expect(s.dx, closeTo(195, 1e-9));
    expect(s.dy, closeTo(210, 1e-9));
  });
}
