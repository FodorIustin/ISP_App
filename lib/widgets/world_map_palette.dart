import 'package:flutter/material.dart';

/// The world map's theme, "Clear sky": every colour, stroke and font the map screen,
/// its sheets, legend and summary use, in one place. On purpose it does not use the ISP
/// brand colours (no Gold, Orange or Teal anywhere on this screen).
class WorldMapPalette {
  const WorldMapPalette._();

  static const clearSky = WorldMapPalette._();

  // ── The map ─────────────────────────────────────────────────────────────────

  /// The sea, and lakes.
  Color get ocean => const Color(0xFFD6E6F5);

  /// Countries without ISP teachers, by the shade index the map build gave each one
  /// (scripts/map/shades.mjs), so neighbours never share one. Three shades; the fourth
  /// only where three can't keep neighbours apart (about 17 of 236 countries).
  List<Color> get shades => const [
        Color(0xFF9DB8DA),
        Color(0xFFA6BFDE),
        Color(0xFF94B1D6),
        Color(0xFF8DAAD2),
      ];

  /// Every country with ISP teachers, whatever their number (the bubble has the number).
  Color get active => const Color(0xFF2F5596);

  /// Grey (disputed) areas: no names, not tappable.
  Color get disputed => const Color(0xFFB5BFCC);

  /// Country borders: white 80%, always.
  Color get border => const Color(0xCCFFFFFF);

  /// Region (Admin 1) borders, by how far the map is zoomed in: [t] 0 at the world view
  /// (white 30%, 0.4 px) to 1 when zoomed into a country (white 55%, 0.6 px).
  (Color, double) regionLine(double t) {
    final k = t.clamp(0.0, 1.0);
    return (
      const Color(0xFFFFFFFF).withValues(alpha: 0.30 + 0.25 * k),
      0.4 + 0.2 * k,
    );
  }

  /// The sea colour at 80%.
  Color get river => const Color(0xCCD6E6F5);

  /// Laid over a country while a finger is on it.
  Color get pressed => const Color(0x40FFFFFF);

  /// The selected country: a white outline over a darker halo.
  Color get selectedOutline => const Color(0xFFFFFFFF);
  Color get selectedHalo => const Color(0x730F1932);

  /// While a country is selected every other country shows at this opacity.
  double get othersOpacity => 0.6;

  /// Fill of a country.
  Color fillFor({required bool hasTeachers, int shade = 0}) =>
      hasTeachers ? active : shades[shade.clamp(0, shades.length - 1)];

  // ── Country bubbles (and clusters) ──────────────────────────────────────────

  Color get bubble => const Color(0xFFFFFFFF);
  Color get bubbleText => ink;
  Color get bubbleOutline => const Color(0x331B2433);
  Color get bubbleShadow => const Color(0x401B2433);

  /// The ring around a bubble: someone there is online now.
  Color get online => const Color(0xFF22C55E);

  // ── City push pin (a classic thumbtack; see push_pin.dart) ──────────────────

  Color get tackHead => const Color(0xFFE0393E);
  Color get tackShade => const Color(0xFFB4262C);
  Color get tackHighlight => const Color(0xFFF7A1A3);
  Color get tackCap => const Color(0xFFE43F44);
  Color get needle => const Color(0xFF5B6472);
  Color get needleEdge => const Color(0xFFA7AFBB);
  Color get tackShadow => const Color(0x470A1428);

  // ── Names on the map ────────────────────────────────────────────────────────

  /// On the light blue land and the sea: dark, with a thin white halo.
  Color get labelDark => const Color(0xFF1B2A44);
  Color get labelDarkHalo => const Color(0xE6FFFFFF);

  /// On a country with teachers (#2F5596): white, with a thin dark halo.
  Color get labelLight => const Color(0xFFFFFFFF);
  Color get labelLightHalo => const Color(0x8C0F1932);

  // ── Chrome: app bar, summary, legend, sheets ────────────────────────────────

  Color get surface => const Color(0xFFFFFFFF);
  Color get text => ink;
  Color get textMuted => const Color(0xFF5A6478);
  Color get number => active;

  /// "Online now" as text on white (the ring green is too light for text: 4.5:1).
  Color get onlineText => const Color(0xFF15803D);

  Color get surfaceTint => const Color(0xFFF1F5FA);
  Color get selectedRow => const Color(0xFFE3ECF7);
  Color get handle => const Color(0xFFD3DBE6);
  Color get shadow => const Color(0x331B2433);
  Color get swatchOutline => const Color(0x261B2433);

  static const ink = Color(0xFF1B2433);

  // ── Strokes, in on-screen logical pixels at any zoom ────────────────────────

  double get borderWidth => 0.8;
  double get riverWidth => 0.7;
  double get selectedWidth => 2.2;
  double get selectedHaloWidth => 5;
  double get onlineWidth => 2.5;

  // ── Type ────────────────────────────────────────────────────────────────────

  /// Bundled in assets/fonts/inter (SIL Open Font License): everything but country names.
  static const font = 'Inter';

  /// Bundled in assets/fonts/montserrat (SIL Open Font License): country names.
  static const labelFont = 'Montserrat';

  /// A country name on the map: dark with a white halo, or white with a dark halo on a
  /// country with teachers.
  TextStyle mapName(double size, FontWeight weight,
          {required bool onActive, double letterSpacing = 0.2}) =>
      TextStyle(
        fontFamily: labelFont,
        color: onActive ? labelLight : labelDark,
        fontSize: size,
        fontWeight: weight,
        letterSpacing: letterSpacing,
        height: 1.15,
        shadows: [
          Shadow(color: onActive ? labelLightHalo : labelDarkHalo, blurRadius: 2.5),
          Shadow(color: onActive ? labelLightHalo : labelDarkHalo, blurRadius: 1),
        ],
      );

  /// Plain text in the chrome, a bubble or a pin's name pill.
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
