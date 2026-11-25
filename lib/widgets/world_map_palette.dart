import 'package:flutter/painting.dart';

/// Every colour and stroke the world map uses, in one place: [day] for the map, and at
/// the end the colours of its sheets.
class WorldMapPalette {
  const WorldMapPalette({
    required this.ocean,
    required this.land,
    required this.activity,
    required this.glow,
    required this.disputed,
    required this.border,
    required this.regionBorder,
    required this.river,
    required this.pressed,
    required this.selectedOutline,
    required this.pin,
    required this.pinText,
    required this.pinOutline,
    required this.cluster,
    required this.clusterText,
    required this.clusterOutline,
    required this.online,
    required this.cityPin,
    required this.label,
    required this.labelHalo,
    required this.labelOnTeal,
    required this.labelOnTealHalo,
    required this.labelChip,
    required this.bar,
    required this.barText,
    required this.chip,
    required this.chipText,
    required this.footerText,
    this.borderWidth = 0.6,
    this.regionBorderWidth = 0.5,
    this.riverWidth = 1.1,
    this.selectedWidth = 2.2,
    this.glowWidths = const [9, 4],
  });

  final Color ocean;

  /// Countries with no teachers.
  final Color land;

  /// Teal steps for 1–4, 5–14, 15+ teachers (see teacherBucketLowerBounds).
  final List<Color> activity;

  /// Around countries with teachers (translucent; drawn once per [glowWidths]).
  final Color glow;
  final Color disputed;
  final Color border;
  final Color regionBorder;
  final Color river;

  /// Laid over a country or region while a finger is on it.
  final Color pressed;
  final Color selectedOutline;

  /// Country pins (number of teachers).
  final Color pin;
  final Color pinText;
  final Color pinOutline;
  /// Several countries' pins in one.
  final Color cluster;
  final Color clusterText;
  final Color clusterOutline;

  /// The ring around a pin: someone there is online.
  final Color online;
  final Color cityPin;

  /// Names on dark land and (cities, regions) on Teal.
  final Color label;
  final Color labelHalo;
  final Color labelOnTeal;
  final Color labelOnTealHalo;

  /// Behind the name of a country with a pin: it may lie over land or sea.
  final Color labelChip;

  /// App bar, and the legend and notes above the map.
  final Color bar;
  final Color barText;
  final Color chip;
  final Color chipText;
  final Color footerText;

  /// On-screen widths in logical pixels, whatever the zoom.
  final double borderWidth;
  final double regionBorderWidth;
  final double riverWidth;
  final double selectedWidth;
  final List<double> glowWidths;

  /// Fill for a country in colour step [bucket] (0 = no teachers).
  Color fillFor(int bucket) => bucket <= 0 ? land : activity[bucket - 1];

  // ── Brand ───────────────────────────────────────────────────────────────────
  static const royalBlue = Color(0xFF003E6D);
  static const gold = Color(0xFFF9B625);
  static const teal = Color(0xFF3EB1C8);
  static const orange = Color(0xFFDD7D1B);

  // ── The map: light sea, dark blue land ──────────────────────────────────────
  static const day = WorldMapPalette(
    ocean: Color(0xFFDCE9F3),
    land: Color(0xFF17446B),
    activity: [Color(0xFF9EE6F1), Color(0xFF66CCDE), teal],
    glow: Color(0x8C3EB1C8),
    disputed: Color(0xFF8C97A3),
    border: Color(0xFF5C88AE),
    regionBorder: Color(0xB30B3A5E),
    river: Color(0xD9DCE9F3),
    pressed: Color(0x40FFFFFF),
    selectedOutline: gold,
    pin: Color(0xFFFFFFFF),
    pinText: royalBlue,
    pinOutline: Color(0xFF02284A),
    cluster: royalBlue,
    clusterText: Color(0xFFFFFFFF),
    clusterOutline: Color(0xFFFFFFFF),
    online: gold,
    cityPin: orange,
    label: Color(0xFFFFFFFF),
    labelHalo: Color(0xF2123857),
    labelOnTeal: Color(0xFF04283F),
    labelOnTealHalo: Color(0xE6D8F6FA),
    labelChip: Color(0xD9042C4D),
    bar: Color(0xFFFFFFFF),
    barText: royalBlue,
    chip: Color(0xF2FFFFFF),
    chipText: Color(0xFF1E2E3B),
    footerText: Color(0xFF33566F),
  );

  // ── Sheets ──────────────────────────────────────────────────────────────────
  static const sheet = Color(0xFFFFFFFF);
  static const sheetText = Color(0xFF0F1923);
  static const sheetMuted = Color(0xFF6B7682);
  static const sheetSurface = Color(0xFFF5F7FA);
  static const sheetHandle = Color(0xFFE0DDD6);
  static const sheetSelected = Color(0xFFFFF4E8);
  static const sheetShadow = Color(0x42000000);
  static const swatchOutline = Color(0x22000000);
}
