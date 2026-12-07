/// How the world map's land and sea are drawn (docs/world-map.md, "Map styles"). The
/// bubbles, pins, names, borders and region lines are the same in every style.
enum MapStyle {
  /// Flat "Clear sky" colours only (the original look).
  flat('Clear sky (flat)'),

  /// Clear sky colours with the shaded relief showing through.
  relief('Relief'),

  /// Relief, and the ocean darker where it is deep.
  reliefOcean('Relief + ocean'),

  /// Natural land colours with relief, countries only as thin white borders; countries
  /// with ISP teachers tinted blue and outlined.
  physical('Physical');

  const MapStyle(this.label);

  final String label;

  /// The style the map uses (the switch on the map screen exists only in debug builds).
  static const standard = MapStyle.reliefOcean;

  bool get showsRelief => this == relief || this == reliefOcean;
  bool get showsOceanDepth => this == reliefOcean || this == physical;
  bool get isPhysical => this == physical;
}
