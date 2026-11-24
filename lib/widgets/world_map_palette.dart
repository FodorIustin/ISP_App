import 'package:flutter/painting.dart';

/// Every colour and stroke the world map uses, in one place. Only [light] exists
/// for now; a dark theme later is one more `const WorldMapPalette(...)` here.
class WorldMapPalette {
  const WorldMapPalette({
    required this.ocean,
    required this.noTeachers,
    required this.activity,
    required this.disputed,
    required this.border,
    required this.selectedOutline,
    required this.onlineDot,
    required this.cityPin,
    required this.pinOutline,
    required this.footerText,
    this.borderWidth = 0.8,
    this.selectedWidth = 2.0,
  });

  final Color ocean;

  /// Countries with no teachers.
  final Color noTeachers;

  /// Colour steps for 1–4, 5–14, 15+ teachers (see teacherBucketLowerBounds).
  final List<Color> activity;
  final Color disputed;
  final Color border;
  final Color selectedOutline;
  final Color onlineDot;
  final Color cityPin;
  final Color pinOutline;
  final Color footerText;

  /// On-screen widths in logical pixels, whatever the zoom.
  final double borderWidth;
  final double selectedWidth;

  /// Fill for a country in colour step [bucket] (0 = no teachers).
  Color fillFor(int bucket) => bucket <= 0 ? noTeachers : activity[bucket - 1];

  static const royalBlue = Color(0xFF003E6D);
  static const gold = Color(0xFFF9B625);
  static const teal = Color(0xFF3EB1C8);
  static const orange = Color(0xFFDD7D1B);

  static const light = WorldMapPalette(
    ocean: Color(0xFFD3E8F1),
    noTeachers: Color(0xFFF1F2F4),
    activity: [
      Color(0xFFA6DBE6), // light teal (Teal mixed with white)
      teal,
      royalBlue,
    ],
    disputed: Color(0xFFC7CBD1),
    border: Color(0xFFFFFFFF),
    // Gold, so the selected country stands out even next to a same-coloured
    // neighbour (Romania and Bulgaria are both Royal Blue)
    selectedOutline: gold,
    onlineDot: gold,
    cityPin: orange,
    pinOutline: Color(0xFFFFFFFF),
    footerText: Color(0xFF5B6B78),
  );
}
