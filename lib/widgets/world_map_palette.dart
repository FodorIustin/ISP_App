import 'package:flutter/painting.dart';

/// Every colour and stroke the world map uses, in one place: [night] and [day] for the
/// map, and at the end the colours of its sheets, which are the same for both.
class WorldMapPalette {
  const WorldMapPalette({
    required this.name,
    required this.ocean,
    required this.land,
    required this.activity,
    required this.glow,
    required this.disputed,
    required this.border,
    required this.regionBorder,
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
    this.selectedWidth = 2.2,
    this.glowWidths = const [9, 4],
  });

  final String name;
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

  // ── Map palettes ────────────────────────────────────────────────────────────
  static const night = WorldMapPalette(
    name: 'night',
    ocean: Color(0xFF031428),
    land: [
      royalBlue,
      Color(0xFF00365F),
      Color(0xFF002E52),
      Color(0xFF053A63),
      Color(0xFF022947),
      Color(0xFF003259),
      Color(0xFF04253F),
    ],
    activity: [Color(0xFF226F85), Color(0xFF2F91A8), teal],
    glow: Color(0x663EB1C8),
    disputed: Color(0xFF5C6672),
    border: Color(0xFF3F729C),
    regionBorder: Color(0xCCD3F0F8),
    pressed: Color(0x40FFFFFF),
    selectedOutline: gold,
    pin: Color(0xFFFFFFFF),
    pinText: royalBlue,
    pinOutline: Color(0xFF02182C),
    onlineDot: gold,
    cityPin: orange,
    label: Color(0xFFDCEBF5),
    regionLabel: Color(0xFFF2F8FC),
    labelHalo: Color(0xE6021526),
    bar: Color(0xFF04213A),
    barText: Color(0xFFFFFFFF),
    chip: Color(0xE60A2A46),
    chipText: Color(0xFFDCEBF5),
    footerText: Color(0xFF8FB0C9),
  );

  static const day = WorldMapPalette(
    name: 'day',
    ocean: Color(0xFF2A6A9C),
    land: [
      Color(0xFF8DB3D1),
      Color(0xFF7FA8C9),
      Color(0xFF9ABDD8),
      Color(0xFF86AECD),
      Color(0xFFA5C5DE),
      Color(0xFF779FC2),
      Color(0xFF94B8D5),
    ],
    activity: [Color(0xFFA4E9F2), Color(0xFF6FD0E0), teal],
    glow: Color(0x80E6FBFF),
    disputed: Color(0xFFB9BEC5),
    border: Color(0xFFD3E6F3),
    regionBorder: Color(0xB3FFFFFF),
    pressed: Color(0x4DFFFFFF),
    selectedOutline: gold,
    pin: royalBlue,
    pinText: Color(0xFFFFFFFF),
    pinOutline: Color(0xFFFFFFFF),
    onlineDot: gold,
    cityPin: orange,
    label: Color(0xFF062B49),
    regionLabel: Color(0xFF042036),
    labelHalo: Color(0xCCEAF5FB),
    bar: Color(0xFFFFFFFF),
    barText: royalBlue,
    chip: Color(0xE6FFFFFF),
    chipText: Color(0xFF33414D),
    footerText: Color(0xFFE3F0F8),
  );

  // ── Sheets (white in both) ──────────────────────────────────────────────────
  static const sheet = Color(0xFFFFFFFF);
  static const sheetText = Color(0xFF0F1923);
  static const sheetMuted = Color(0xFF6B7682);
  static const sheetSurface = Color(0xFFF5F7FA);
  static const sheetHandle = Color(0xFFE0DDD6);
  static const sheetSelected = Color(0xFFFFF4E8);
  static const sheetShadow = Color(0x42000000);
  static const swatchOutline = Color(0x22000000);
}
