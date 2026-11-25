import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/map_geometry.dart';
import '../models/map_regions.dart';
import '../models/map_stats.dart';
import '../providers/world_map_providers.dart';
import '../widgets/country_search_sheet.dart';
import '../widgets/country_stats_sheet.dart';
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
    const palette = WorldMapPalette.day;
    final focus = ref.watch(mapFocusProvider);
    final loadedRegions = ref.watch(_shownRegions((selection.country, focus)));

    final g = geometry.value;
    final live = stats.value;
    final s = live?.countries;
    final ready = g != null && s != null;
    final error = geometry.error ?? stats.error;

    return Scaffold(
      backgroundColor: palette.ocean,
      appBar: AppBar(
        title: const Text('World map'),
        backgroundColor: palette.bar,
        foregroundColor: palette.barText,
        surfaceTintColor: palette.bar,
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
                            onFocus: ref.read(mapFocusProvider.notifier).set,
                            topInset: 52,
                            legendInset: 64 + MediaQuery.paddingOf(context).bottom,
                            onTapCity: select.selectCity,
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
                                if (s.isNotEmpty) _Chip(_summary(s.values), palette, strong: true),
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
    );
  }

  static String _summary(Iterable<CountryStats> stats) {
    final t = mapSummary(stats);
    final countries = t.countries == 1 ? '1 country' : '${t.countries} countries';
    return 'ISP teachers in $countries · ${t.online} online now';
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

/// The regions to draw: of the selected country and of the one filling the screen, once
/// loaded. A provider so the map stays the same object while nothing changes.
final _shownRegions = Provider.autoDispose
    .family<Map<String, MapRegions>, (String?, String?)>((ref, codes) => {
          for (final code in {?codes.$1, ?codes.$2})
            code: ?ref.watch(mapRegionsProvider(code)).value,
        });

/// A line above the map: the world totals, or a quiet note.
class _Chip extends StatelessWidget {
  const _Chip(this.text, this.palette, {this.strong = false});
  final String text;
  final WorldMapPalette palette;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: palette.chip, borderRadius: BorderRadius.circular(16)),
        child: Text(text,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: strong ? 13 : 12,
                fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                color: strong ? palette.barText : palette.chipText)),
      ),
    );
  }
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
  TextStyle get _text =>
      TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: _p.chipText);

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
            DecoratedBox(
              decoration: BoxDecoration(color: _p.chip, borderRadius: BorderRadius.circular(14)),
              child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Teachers', style: _text),
                      for (var b = 0; b <= teacherBucketLowerBounds.length; b++)
                        _item(
                          BoxDecoration(
                            color: _p.fillFor(b),
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(color: WorldMapPalette.swatchOutline, width: 0.5),
                          ),
                          activityBucketLabel(b),
                        ),
                      _item(
                        BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: _p.online, width: 3),
                        ),
                        'online',
                      ),
                      SizedBox.square(
                        dimension: 44,
                        child: IconButton(
                          tooltip: 'About this map',
                          padding: EdgeInsets.zero,
                          icon: Icon(Icons.info_outline, size: 18, color: _p.chipText),
                          onPressed: () => setState(() => _info = !_info),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(Decoration swatch, String label) => Padding(
        padding: const EdgeInsets.only(left: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 13, height: 13, decoration: swatch),
            const SizedBox(width: 4),
            Text(label, style: _text),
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
          Icon(Icons.public, size: 72, color: palette.footerText.withValues(alpha: 0.5)),
          const SizedBox(height: 12),
          SizedBox(
            width: 120,
            child: LinearProgressIndicator(
              color: WorldMapPalette.teal,
              backgroundColor: palette.chip,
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
              textAlign: TextAlign.center, style: TextStyle(color: palette.footerText)),
        ),
      );
}
