import 'package:flutter/material.dart';

/// The world map's theme, "Evening Mediterranean": every colour, stroke and font the
/// map screen, its sheets, legend and summary use, in one place. On purpose it does not
/// use the ISP brand colours (no Gold, Orange or Teal anywhere on this screen).
class WorldMapPalette {
  const WorldMapPalette._();

  static const evening = WorldMapPalette._();

  // ── The map ─────────────────────────────────────────────────────────────────

  /// The sea, and lakes.
  Color get ocean => const Color(0xFFA9BCE0);

  /// Countries without ISP teachers.
  Color get land => const Color(0xFF6E86C2);

  /// Every country with ISP teachers, whatever their number (the pin has the number).
  Color get active => const Color(0xFF3651A8);

  /// Grey (disputed) areas: no names, not tappable.
  Color get disputed => const Color(0xFF949DB3);

  /// White, 55% / 28%.
  Color get border => const Color(0x8CFFFFFF);
  Color get regionBorder => const Color(0x47FFFFFF);

  /// The sea colour at 70%.
  Color get river => const Color(0xB3A9BCE0);

  /// Laid over a country or region while a finger is on it.
  Color get pressed => const Color(0x40FFFFFF);

  /// The selected country: a white outline over a darker halo.
  Color get selectedOutline => const Color(0xFFFFFFFF);
  Color get selectedHalo => const Color(0x8C101A3D);

  /// While a country is selected every other country shows at this opacity.
  double get othersOpacity => 0.55;

  /// Fill of a country.
  Color fillFor({required bool hasTeachers}) => hasTeachers ? active : land;

  // ── Pins (countries, clusters, cities) ──────────────────────────────────────

  Color get pin => const Color(0xFFFFFFFF);
  Color get pinText => navy;
  Color get pinOutline => const Color(0x33101A3D);
  Color get pinShadow => const Color(0x40101A3D);

  /// The dot in the middle of a city pin.
  Color get cityDot => active;

  /// The ring around a pin: someone there is online now.
  Color get online => const Color(0xFF3DD68C);

  // ── Names on the map ────────────────────────────────────────────────────────

  Color get label => const Color(0xFFFFFFFF);
  Color get labelHalo => const Color(0x8C101A3D);

  /// Region names: white, 75%.
  Color get regionLabel => const Color(0xBFFFFFFF);

  // ── Chrome: app bar, summary, legend, sheets ────────────────────────────────

  Color get surface => const Color(0xFFFFFFFF);
  Color get text => navy;
  Color get textMuted => const Color(0xFF5B6488);
  Color get number => active;

  /// "Online now" as text on white (the ring green is too light for text: 4.5:1).
  Color get onlineText => const Color(0xFF1A7F50);

  Color get surfaceTint => const Color(0xFFF1F4FB);
  Color get selectedRow => const Color(0xFFE6EBF7);
  Color get handle => const Color(0xFFD3D9EA);
  Color get shadow => const Color(0x33101A3D);
  Color get swatchOutline => const Color(0x26101A3D);

  static const navy = Color(0xFF1B2550);

  // ── Strokes, in on-screen logical pixels at any zoom ────────────────────────

  double get borderWidth => 0.8;
  double get regionBorderWidth => 0.5;
  double get riverWidth => 0.8;
  double get selectedWidth => 2.2;
  double get selectedHaloWidth => 5;
  double get onlineWidth => 2.5;

  // ── Type ────────────────────────────────────────────────────────────────────

  /// Bundled in assets/fonts/inter (SIL Open Font License).
  static const font = 'Inter';

  /// A name on the map: white with a thin dark halo, so it reads on both blues.
  TextStyle mapName(double size, FontWeight weight, {Color? color}) => TextStyle(
    fontFamily: font,
    color: color ?? label,
    fontSize: size,
    fontWeight: weight,
    letterSpacing: 0.2,
    height: 1.15,
    shadows: [
      Shadow(color: labelHalo, blurRadius: 2.5),
      Shadow(color: labelHalo, blurRadius: 1),
    ],
  );

  /// Plain text in the chrome or on a pin.
  TextStyle ui(double size, FontWeight weight, {Color? color}) => TextStyle(
    fontFamily: font,
    color: color ?? text,
    fontSize: size,
    fontWeight: weight,
    height: 1.2,
  );

  /// The app's theme with Inter and this screen's colours, for the map screen and the
  /// sheets it opens.
  ThemeData themeOf(BuildContext context) {
    final base = Theme.of(context);
    return base.copyWith(
      textTheme: base.textTheme.apply(fontFamily: font, bodyColor: text, displayColor: text),
      primaryTextTheme: base.primaryTextTheme.apply(fontFamily: font),
      colorScheme: base.colorScheme.copyWith(primary: active, onSurface: text),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: active),
    );
  }
}
