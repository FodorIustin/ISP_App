import 'dart:math' as math;
import 'dart:ui';

/// Text that may be shown on the map, most important first.
class LabelCandidate<T> {
  const LabelCandidate(this.item, this.boxes);

  final T item;

  /// Places where it may go (screen pixels), best first.
  final List<Rect> boxes;
}

/// Places labels one by one, skipping every one that would overlap a label already
/// placed or anything in [occupied] (pins). [visible] limits it to the screen.
List<(T, Rect)> placeLabels<T>(
  Iterable<LabelCandidate<T>> candidates, {
  required Rect visible,
  Iterable<Rect> occupied = const [],
  double gap = 2,
}) {
  final taken = [...occupied];
  final placed = <(T, Rect)>[];
  for (final c in candidates) {
    for (final box in c.boxes) {
      if (!visible.overlaps(box)) continue;
      final grown = box.inflate(gap);
      if (taken.any(grown.overlaps)) continue;
      taken.add(box);
      placed.add((c.item, box));
      break;
    }
  }
  return placed;
}

/// Pushes pins that overlap apart, so each stays readable and tappable (Europe at
/// world zoom). Returns how far each is moved, in pixels. The result depends only on
/// the zoom, not on panning.
///
/// It starts from the map spread out until pins have room and shrinks it step by step,
/// pushing as it goes: so pins keep their places relative to each other (Bulgaria's
/// stays south of Romania's).
List<Offset> spreadPins(List<Offset> anchors, List<double> radii, double scale,
    {double maxMove = 44}) {
  final at = [for (final a in anchors) a * scale];
  final move = List.filled(at.length, Offset.zero);

  bool push(double f) {
    var moved = false;
    for (var i = 0; i < at.length; i++) {
      for (var j = i + 1; j < at.length; j++) {
        final d = (at[j] - at[i]) * f + move[j] - move[i];
        final want = radii[i] + radii[j] + 1;
        if (d.dx.abs() >= want || d.dy.abs() >= want) continue;
        final dist = d.distance;
        if (dist >= want - 0.1) continue;
        // same spot: any fixed direction, different per pin
        final dir = dist < 0.01 ? Offset.fromDirection(j * 2.4) : d / dist;
        final by = dir * ((want - dist) / 2);
        move[i] -= by;
        move[j] += by;
        moved = true;
      }
    }
    return moved;
  }

  const spread = 4.0, steps = 12;
  for (var s = 0; s <= steps; s++) {
    final f = math.pow(spread, 1 - s / steps).toDouble();
    final rounds = s == steps ? 12 : 2;
    for (var k = 0; k < rounds && push(f); k++) {}
  }
  return [for (final m in move) m * math.min(1.0, maxMove / math.max(m.distance, 1e-6))];
}
