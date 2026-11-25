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
    required this.onlineDot,
    required this.cityPin,
    required this.label,
    required this.regionLabel,
    required this.labelHalo,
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

  /// Countries with no teachers: one blue per MapCountryShape.shade (1–7).
  final List<Color> land;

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
  final Color onlineDot;
  final Color cityPin;

  /// Names on the map.
  final Color label;
  final Color regionLabel;
  final Color labelHalo;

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

  Color landFor(int shade) => land[(shade - 1) % land.length];

  /// Fill for a country with teachers, in colour step [bucket] (1–3).
  Color fillFor(int bucket) => bucket <= 0 ? land.first : activity[bucket - 1];

  // ── Brand ───────────────────────────────────────────────────────────────────
  static const royalBlue = Color(0xFF003E6D);
  static const gold = Color(0xFFF9B625);
  static const teal = Color(0xFF3EB1C8);
  static const orange = Color(0xFFDD7D1B);

  // ── The map: light sea, dark blue land ──────────────────────────────────────
  static const day = WorldMapPalette(
    ocean: Color(0xFFC3DFF0),
    land: [
      royalBlue,
      Color(0xFF0C4A7B),
      Color(0xFF003560),
      Color(0xFF145486),
      Color(0xFF06447A),
      Color(0xFF1D5C8E),
      Color(0xFF0A3F6B),
    ],
    activity: [Color(0xFF217A93), Color(0xFF2E97AF), teal],
    glow: Color(0x803EB1C8),
    disputed: Color(0xFF8C97A3),
    border: Color(0xFF6098C4),
    regionBorder: Color(0xCCD3F0F8),
    river: Color(0xD9C3DFF0),
    pressed: Color(0x40FFFFFF),
    selectedOutline: gold,
    pin: Color(0xFFFFFFFF),
    pinText: royalBlue,
    pinOutline: Color(0xFF02284A),
    onlineDot: gold,
    cityPin: orange,
    label: Color(0xFFFFFFFF),
    regionLabel: Color(0xFFFFFFFF),
    labelHalo: Color(0xF2022E52),
    bar: Color(0xFFFFFFFF),
    barText: royalBlue,
    chip: Color(0xE6FFFFFF),
    chipText: Color(0xFF33414D),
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
