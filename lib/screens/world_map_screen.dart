import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/map_geometry.dart';
import '../models/map_regions.dart';
import '../models/map_stats.dart';
import '../providers/world_map_providers.dart';
import '../widgets/country_search_sheet.dart';
import '../widgets/country_stats_sheet.dart';
import '../widgets/push_pin.dart';
import '../widgets/world_map_palette.dart';
import '../widgets/world_map_view.dart';

/// The illustrated world map of where ISP teachers are active (/world-map).
/// Drawn by the app from bundled shapes; no map provider, no tiles.
class WorldMapScreen extends ConsumerWidget {
  const WorldMapScreen({super.key});

  /// Starting height of the country sheet, as a share of the map area.
  static const _sheetSize = 0.4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final geometry = ref.watch(mapGeometryProvider);
    final stats = ref.watch(mapStatsProvider);
    final selection = ref.watch(mapSelectionProvider);
    final select = ref.read(mapSelectionProvider.notifier);
    const palette = WorldMapPalette.clearSky;
    final inView = ref.watch(mapInViewProvider);
    final loadedRegions = ref.watch(_shownRegions(
        ([...{?selection.country, ...inView}]..sort()).join(',')));

    final g = geometry.value;
    final live = stats.value;
    final s = live?.countries;
    final ready = g != null && s != null;
    final error = geometry.error ?? stats.error;

    // Inter and this screen's own colours (docs/world-map.md, "Look")
    return Theme(
      data: palette.themeOf(context),
      child: Scaffold(
        backgroundColor: palette.ocean,
        appBar: AppBar(
          title: Text('World map', style: palette.ui(18, FontWeight.w600)),
          backgroundColor: palette.surface,
          foregroundColor: palette.text,
          surfaceTintColor: palette.surface,
          elevation: 0,
          actions: [
            IconButton(
              tooltip: 'Find a country',
              icon: const Icon(Icons.search),
              onPressed: ready && s.isNotEmpty ? () => _openSearch(context, g, s, select) : null,
            ),
          ],
        ),
        body: error != null && !ready
            ? _Message('The map could not be loaded.\n$error', palette)
            : !ready
                ? _Loading(palette)
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final sheetHeight = constraints.maxHeight * _sheetSize;
                      final code = selection.country;
                      return Stack(
                        children: [
                          Positioned.fill(
                            child: WorldMapView(
                              geometry: g,
                              stats: s,
                              selection: selection,
                              bottomInset: code == null ? 0 : sheetHeight,
                              palette: palette,
                              regions: loadedRegions,
                              onCountriesInView: ref.read(mapInViewProvider.notifier).set,
                              topInset: 52,
                              legendInset: 96 + MediaQuery.paddingOf(context).bottom,
                              onTapCity: (country, city) =>
                                  select.selectCity(city, country: country),
                              onTapCountry: (c) =>
                                  c == null ? select.clear() : select.selectCountry(c),
                            ),
                          ),
                          Positioned(
                              left: 12, right: 12, bottom: 0, child: _Legend(palette)),
                          Positioned(
                            left: 12,
                            right: 12,
                            top: 10,
                            child: IgnorePointer(
                              child: Column(
                                children: [
                                  if (s.isNotEmpty) _Summary(mapSummary(s.values), palette),
                                  if (_noteFor(live!) case final note?) ...[
                                    const SizedBox(height: 6),
                                    _Chip(note, palette),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          Positioned.fill(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 250),
                              transitionBuilder: (child, anim) => SlideTransition(
                                position: Tween(begin: const Offset(0, 1), end: Offset.zero)
                                    .animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
                                child: child,
                              ),
                              child: code == null
                                  ? const SizedBox.shrink()
                                  : CountryStatsSheet(
                                      // same sheet while switching countries; content updates
                                      key: const ValueKey('country-sheet'),
                                      countryName: g.names.countryName(code, Localizations.localeOf(context)),
                                      stats: s[code],
                                      noStatsText: _noStatsText(live),
                                      cities: g.cities[code] ?? const [],
                                      selectedCityId: selection.cityId,
                                      onCityTap: select.selectCity,
                                      onClose: select.clear,
                                      initialSize: _sheetSize,
                                    ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
      ),
    );
  }

  static String? _noteFor(MapStats live) => switch (live.status) {
        MapStatsStatus.offline => live.loaded
            ? "You're offline. Showing the last numbers."
            : "You're offline. The numbers will appear when you're connected.",
        MapStatsStatus.unavailable => "Map numbers aren't available right now.",
        MapStatsStatus.connecting => null,
        MapStatsStatus.live => live.countries.isEmpty ? 'No teachers on the map yet.' : null,
      };

  /// For a country without numbers: "none" only if the numbers really were loaded.
  static String _noStatsText(MapStats live) {
    if (live.loaded) return 'No ISP teachers here yet.';
    return live.status == MapStatsStatus.connecting
        ? 'Loading the numbers…'
        : "The numbers couldn't be loaded.";
  }

  Future<void> _openSearch(
    BuildContext context,
    MapGeometry g,
    Map<String, CountryStats> stats,
    MapSelectionNotifier select,
  ) async {
    final locale = Localizations.localeOf(context);
    final entries = <CountrySearchEntry>[
      for (final st in stats.values)
        if (g.countries.containsKey(st.code))
          (code: st.code, name: g.names.countryName(st.code, locale), stats: st),
    ]..sort((a, b) => a.name.compareTo(b.name));
    final code = await showCountrySearch(context, entries);
    if (code != null) select.selectCountry(code);
  }
}

/// The regions to draw: of the selected country and of every country in view (zoomed
/// in), as each one finishes loading. Keyed by the codes, sorted and joined with ",", so
/// the map stays the same object while nothing changes; each file is loaded once per
/// session (mapRegionsProvider keeps it).
final _shownRegions =
    Provider.autoDispose.family<Map<String, MapRegions>, String>((ref, codes) => {
          for (final code in codes.split(','))
            if (code.isNotEmpty) code: ?ref.watch(mapRegionsProvider(code)).value,
        });

/// A quiet note above the map (offline, nothing yet, about the borders).
class _Chip extends StatelessWidget {
  const _Chip(this.text, this.palette);
  final String text;
  final WorldMapPalette palette;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: _Surface(
        palette: palette,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: palette.ui(12, FontWeight.w400, color: palette.textMuted),
        ),
      ),
    );
  }
}

/// White, rounded, with a soft shadow: the summary, notes and the legend.
class _Surface extends StatelessWidget {
  const _Surface({required this.palette, required this.child, required this.padding});
  final WorldMapPalette palette;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: palette.surface,
      borderRadius: BorderRadius.circular(16),
      boxShadow: [BoxShadow(color: palette.shadow, blurRadius: 8, offset: const Offset(0, 2))],
    ),
    child: child,
  );
}

/// The world totals: "ISP teachers in 12 countries · 5 online now".
class _Summary extends StatelessWidget {
  const _Summary(this.totals, this.palette);
  final ({int countries, int online}) totals;
  final WorldMapPalette palette;

  @override
  Widget build(BuildContext context) {
    final text = palette.ui(13, FontWeight.w500);
    final number = palette.ui(13, FontWeight.w600, color: palette.number);
    final c = totals.countries;
    return Semantics(
      liveRegion: true,
      child: _Surface(
        palette: palette,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text.rich(
          TextSpan(
            style: text,
            children: [
              const TextSpan(text: 'ISP teachers in '),
              TextSpan(text: '$c', style: number),
              TextSpan(text: c == 1 ? ' country  ·  ' : ' countries  ·  '),
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: _OnlineRing(palette, size: 11),
                ),
              ),
              TextSpan(text: '${totals.online}', style: number),
              const TextSpan(text: ' online now'),
            ],
          ),
          semanticsLabel:
              'ISP teachers in $c ${c == 1 ? 'country' : 'countries'} · ${totals.online} online now',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

/// The green ring, as in the map's "online now".
class _OnlineRing extends StatelessWidget {
  const _OnlineRing(this.palette, {this.size = 13});
  final WorldMapPalette palette;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: palette.online, width: palette.onlineWidth),
    ),
  );
}

/// One compact line; the ⓘ shows the remark about borders.
class _Legend extends StatefulWidget {
  const _Legend(this.palette);
  final WorldMapPalette palette;

  @override
  State<_Legend> createState() => _LegendState();
}

class _LegendState extends State<_Legend> {
  bool _info = false;

  WorldMapPalette get _p => widget.palette;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_info) ...[
              _Chip('Illustrative map — borders are not authoritative.', _p),
              const SizedBox(height: 6),
            ],
            _Surface(
              palette: _p,
              padding: const EdgeInsets.only(left: 12, top: 4, bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      children: [
                        _item(_swatch(_p.ocean), 'Ocean'),
                        _item(_swatch(_p.shades.first), 'No ISP teachers'),
                        _item(_swatch(_p.active), 'ISP teachers'),
                        _item(_OnlineRing(_p), 'Online now'),
                        _item(const PushPinIcon(size: 18), 'City with ISP teachers'),
                      ],
                    ),
                  ),
                  SizedBox.square(
                    dimension: 44,
                    child: IconButton(
                      tooltip: 'About this map',
                      padding: EdgeInsets.zero,
                      icon: Icon(Icons.info_outline, size: 18, color: _p.textMuted),
                      onPressed: () => setState(() => _info = !_info),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _swatch(Color color) => Container(
    width: 13,
    height: 13,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3),
      border: Border.all(color: _p.swatchOutline, width: 0.5),
    ),
  );

  Widget _item(Widget swatch, String label) => SizedBox(
    height: 20,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        swatch,
        const SizedBox(width: 5),
        Text(label, style: _p.ui(12, FontWeight.w500)),
      ],
    ),
  );
}

class _Loading extends StatelessWidget {
  const _Loading(this.palette);
  final WorldMapPalette palette;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.public, size: 72, color: palette.surface.withValues(alpha: 0.7)),
          const SizedBox(height: 12),
          SizedBox(
            width: 120,
            child: LinearProgressIndicator(
              color: palette.active,
              backgroundColor: palette.surface,
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, this.palette);
  final String text;
  final WorldMapPalette palette;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(text,
              textAlign: TextAlign.center, style: palette.ui(14, FontWeight.w400)),
        ),
      );
}
