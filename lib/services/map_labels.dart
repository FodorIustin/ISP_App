import 'dart:ui';

/// Text that may be shown on the map, most important first.
class LabelCandidate<T> {
  const LabelCandidate(this.item, this.boxes);

  final T item;

  /// Places where it may go (screen pixels), best first.
  final List<Rect> boxes;
}

/// Places labels one by one, skipping every one that would overlap a label already
/// placed or anything in [occupied] (pins), or stick out of [visible].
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
      if (!_within(visible, box)) continue;
      final grown = box.inflate(gap);
      if (taken.any(grown.overlaps)) continue;
      taken.add(box);
      placed.add((c.item, box));
      break;
    }
  }
  return placed;
}

bool _within(Rect outer, Rect inner) =>
    inner.left >= outer.left &&
    inner.top >= outer.top &&
    inner.right <= outer.right &&
    inner.bottom <= outer.bottom;

/// Groups points that are too close at this [scale] (pixels per map unit): closer than
/// [size] in both directions, so that afterwards every group has a [size]×[size] touch
/// area of its own. Depends only on the zoom, never on panning.
///
/// Returns lists of indices into [anchors]; a group sits at its [groupCentre].
List<List<int>> clusterPins(List<Offset> anchors, List<double> weights, double scale,
    {double size = 44}) {
  final groups = [for (var i = 0; i < anchors.length; i++) [i]];
  final centres = [...anchors];
  while (true) {
    // the closest pair first, so the result doesn't depend on the order
    var best = double.infinity;
    var a = -1, b = -1;
    for (var i = 0; i < groups.length; i++) {
      for (var j = i + 1; j < groups.length; j++) {
        final d = (centres[i] - centres[j]) * scale;
        if (d.dx.abs() >= size || d.dy.abs() >= size) continue;
        if (d.distance < best) {
          best = d.distance;
          a = i;
          b = j;
        }
      }
    }
    if (a < 0) return groups;
    groups[a].addAll(groups.removeAt(b));
    centres
      ..removeAt(b)
      ..[a] = groupCentre(groups[a], anchors, weights);
  }
}

/// Where a group is: nearer to its bigger members.
Offset groupCentre(List<int> group, List<Offset> anchors, List<double> weights) {
  var sum = Offset.zero;
  var total = 0.0;
  for (final i in group) {
    sum += anchors[i] * weights[i];
    total += weights[i];
  }
  return sum / total;
}
