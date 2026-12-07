import 'package:flutter/material.dart';

/// The world map's theme, "Paper and navy – warm grey": every colour, stroke and font
/// the map screen, its sheets, legend and summary use, in one place
/// (docs/world-map.md, "Map design spec (final)"). On purpose it does not use the ISP
/// brand colours (no Gold, Orange or Teal anywhere on this screen).
class WorldMapPalette {
  const WorldMapPalette._();

  static const paperNavy = WorldMapPalette._();

  // ── The map ─────────────────────────────────────────────────────────────────

  /// The sea: a soft radial gradient fixed to the screen (it does not move with the map),
  /// lighter in the middle.
  Color get oceanCentre => const Color(0xFFBBD3EC);
  Color get oceanEdge => const Color(0xFF8FB3DA);
  Gradient get oceanGradient => RadialGradient(
        radius: 0.9,
        colors: [oceanCentre, oceanEdge],
      );

  /// Lakes, the legend's sea swatch, and what the land fades towards when a country is
  /// selected: between the gradient's two colours, nearer the middle.
  Color get ocean => const Color(0xFFADC9E6);

  /// Every country without ISP teachers (and disputed areas): one warm grey.
  Color get land => const Color(0xFFDEDAD2);

  /// Every country with ISP teachers, whatever their number (the bubble has the number).
  Color get active => const Color(0xFF22446F);

  /// Country borders between countries without teachers, ~0.6 px at any zoom.
  Color get border => const Color(0xFFA69E90);
  double get borderWidth => 0.6;

  /// A country with teachers: a thin white border (70%) and a soft glow of its own colour
  /// around it (blur ~3 px, 40%).
  Color get activeBorder => const Color(0xB3FFFFFF);
  double get activeBorderWidth => 0.8;
  Color get activeGlow => const Color(0x6622446F);
  double get activeGlowBlur => 3;

  /// The land is lifted a little off the sea: a soft shadow under all land (~1 px down,
  /// blur ~1.6 px, #2E4A68 at 30%). Cached as an image, so panning never blurs again.
  Color get landShadow => const Color(0x4D2E4A68);
  Offset get landShadowOffset => const Offset(0, 1);
  double get landShadowBlur => 1.6;

  /// Rivers: the lake colour at 80%.
  Color get river => const Color(0xCCADC9E6);

  /// Laid over a country while a finger is on it.
  Color get pressed => const Color(0x2622446F);

  /// The selected country: a white outline (~2 px) over a darker halo.
  Color get selectedOutline => const Color(0xFFFFFFFF);
  Color get selectedHalo => const Color(0x730F1932);

  /// While a country is selected all other land shows at this opacity.
  double get othersOpacity => 0.6;

  /// Fill of a country.
  Color fillFor({required bool hasTeachers}) => hasTeachers ? active : land;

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

  /// On the warm grey land and the sea: dark grey, with a light halo.
  Color get labelDark => const Color(0xFF3E4652);
  Color get labelDarkHalo => const Color(0xE6F7F5F0);

  /// On a country with teachers (#22446F): white, with a thin dark halo.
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

  double get riverWidth => 0.7;
  double get selectedWidth => 2.0;
  double get selectedHaloWidth => 5;
  double get onlineWidth => 2.5;

  // ── Type ────────────────────────────────────────────────────────────────────

  /// Bundled in assets/fonts/inter (SIL Open Font License): everything but country names.
  static const font = 'Inter';

  /// Bundled in assets/fonts/montserrat (SIL Open Font License): country names.
  static const labelFont = 'Montserrat';

  /// A country name on the map: dark grey with a light halo, or white with a dark halo on a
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
