import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/map_geometry.dart';
import '../models/map_stats.dart';
import '../models/map_style.dart';
import '../providers/world_map_providers.dart';
import '../widgets/country_search_sheet.dart';
import '../widgets/country_stats_sheet.dart';
import '../widgets/push_pin.dart';
import '../widgets/world_map_palette.dart';
import '../widgets/world_map_view.dart';

/// The illustrated world map of where ISP teachers are active (/world-map).
/// Drawn by the app from bundled shapes and raster tiles (Natural Earth); no map provider,
/// nothing from the network but the numbers.
class WorldMapScreen extends ConsumerWidget {
  const WorldMapScreen({super.key});

  /// Starting height of the country sheet, as a share of the map area.
  static const _sheetSize = 0.4;

  /// Height of the Explore card at the bottom (above the safe area).
  static const _tourCardHeight = 132.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final geometry = ref.watch(mapGeometryProvider);
    final stats = ref.watch(mapStatsProvider);
    final selection = ref.watch(mapSelectionProvider);
    final select = ref.read(mapSelectionProvider.notifier);
    final style = ref.watch(mapStyleProvider);
    final tour = ref.watch(mapTourProvider);
    final facts = ref.watch(mapFactsProvider).value;
    final tours = ref.read(mapTourProvider.notifier);
    const palette = WorldMapPalette.clearSky;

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
            // compare the map styles (debug builds only; the app uses MapStyle.standard)
            if (kDebugMode)
              PopupMenuButton<MapStyle>(
                tooltip: 'Map style (debug): ${style.label}',
                icon: const Icon(Icons.layers_outlined),
                initialValue: style,
                onSelected: ref.read(mapStyleProvider.notifier).set,
                itemBuilder: (context) => [
                  for (final s in MapStyle.values)
                    CheckedPopupMenuItem(value: s, checked: s == style, child: Text(s.label)),
                ],
              ),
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
                      final safeBottom = MediaQuery.paddingOf(context).bottom;
                      final tourHeight = _tourCardHeight + safeBottom + 16;
                      return Stack(
                        children: [
                          Positioned.fill(
                            child: WorldMapView(
                              geometry: g,
                              stats: s,
                              selection: selection,
                              bottomInset: tour != null
                                  ? tourHeight
                                  : (code == null ? 0 : sheetHeight),
                              palette: palette,
                              style: style,
                              tiles: ref.watch(mapTilesProvider),
                              // touching the map ends the tour (the country stays selected)
                              onTouch: tour == null ? null : tours.stop,
                              topInset: 52,
                              legendInset: 96 + MediaQuery.paddingOf(context).bottom,
                              onTapCity: (country, city) =>
                                  select.selectCity(city, country: country),
                              onTapCountry: (c) =>
                                  c == null ? select.clear() : select.selectCountry(c),
                            ),
                          ),
                          Positioned(
                              left: 12, right: 12, bottom: 0, child: _Legend(palette, style)),
                          if (code == null && tour == null && s.isNotEmpty)
                            Positioned(
                              right: 12,
                              bottom: 64 + safeBottom,
                              child: _ExploreButton(palette, onPressed: () {
                                HapticFeedback.lightImpact();
                                tours.start(_tourStops(g, s));
                              }),
                            ),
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
                              child: tour != null
                                  ? Align(
                                      key: const ValueKey('tour-card'),
                                      alignment: Alignment.bottomCenter,
                                      child: _TourCard(
                                        tour: tour,
                                        name: g.names.countryName(tour.code, Localizations.localeOf(context)),
                                        stats: s[tour.code],
                                        palette: palette,
                                        onPrevious: tours.previous,
                                        onNext: tours.next,
                                        onClose: () => tours.stop(clear: true),
                                      ),
                                    )
                                  : code == null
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
                                      didYouKnow: facts?[code]?.sentence(),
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

  /// The Explore tour's stops: every country with teachers on the map, west to east.
  static List<String> _tourStops(MapGeometry g, Map<String, CountryStats> stats) => [
        for (final code in stats.keys)
          if (g.countries.containsKey(code)) code,
      ]..sort((a, b) => g.countries[a]!.label.dx.compareTo(g.countries[b]!.label.dx));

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
  const _Legend(this.palette, this.style);
  final WorldMapPalette palette;
  final MapStyle style;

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
                        _item(
                            _swatch(widget.style.isPhysical ? _p.physicalLand : _p.shades.first),
                            'No ISP teachers'),
                        _item(
                            widget.style.isPhysical
                                ? _swatch(Color.alphaBlend(_p.physicalActiveTint, _p.physicalLand),
                                    outline: _p.physicalActiveOutline)
                                : _swatch(_p.active),
                            'ISP teachers'),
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

  Widget _swatch(Color color, {Color? outline}) => Container(
    width: 13,
    height: 13,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3),
      border: Border.all(color: outline ?? _p.swatchOutline, width: outline == null ? 0.5 : 1.2),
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

/// "Explore": starts the tour through the countries with teachers.
class _ExploreButton extends StatelessWidget {
  const _ExploreButton(this.palette, {required this.onPressed});
  final WorldMapPalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
    color: palette.surface,
    elevation: 3,
    shadowColor: palette.shadow,
    shape: const StadiumBorder(),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onPressed,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.explore_outlined, size: 20, color: palette.active),
              const SizedBox(width: 8),
              Text('Explore', style: palette.ui(14, FontWeight.w600)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The Explore tour: the country the map flew to, its teachers (as published: the same
/// privacy rules as the sheet), previous / next. It moves on by itself every few seconds
/// until the last country; touching the map ends it.
class _TourCard extends StatefulWidget {
  const _TourCard({
    required this.tour,
    required this.name,
    required this.stats,
    required this.palette,
    required this.onPrevious,
    required this.onNext,
    required this.onClose,
  });

  final MapTour tour;
  final String name;
  final CountryStats? stats;
  final WorldMapPalette palette;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onClose;

  /// How long the tour stays on one country before moving on.
  static const stay = Duration(seconds: 5);

  @override
  State<_TourCard> createState() => _TourCardState();
}

class _TourCardState extends State<_TourCard> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(_TourCard old) {
    super.didUpdateWidget(old);
    if (old.tour.index != widget.tour.index) _arm();
  }

  void _arm() {
    _timer?.cancel();
    if (widget.tour.isLast) return;
    _timer = Timer(_TourCard.stay, () {
      if (mounted) widget.onNext();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _step(VoidCallback go) {
    HapticFeedback.selectionClick();
    go();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final s = widget.stats;
    final teachers = s == null
        ? ''
        : s.fewerThan3
            ? 'Fewer than 3 ISP teachers'
            : '${s.teachers} ISP ${s.teachers == 1 ? 'teacher' : 'teachers'}';
    final online = s?.online ?? 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + MediaQuery.paddingOf(context).bottom),
      child: Material(
        color: p.surface,
        elevation: 12,
        shadowColor: p.shadow,
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: WorldMapScreen._tourCardHeight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 6, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.explore_outlined, size: 16, color: p.textMuted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Exploring · ${widget.tour.index + 1} of ${widget.tour.stops.length}',
                        style: p.ui(12, FontWeight.w500, color: p.textMuted),
                      ),
                    ),
                    SizedBox.square(
                      dimension: 40,
                      child: IconButton(
                        tooltip: 'End the tour',
                        padding: EdgeInsets.zero,
                        icon: Icon(Icons.close, size: 20, color: p.textMuted),
                        onPressed: widget.onClose,
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 250),
                              child: Text(
                                widget.name,
                                key: ValueKey(widget.tour.code),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: p.ui(22, FontWeight.w600),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text.rich(
                              TextSpan(children: [
                                TextSpan(text: teachers, style: p.ui(14, FontWeight.w600, color: p.number)),
                                if (online > 0)
                                  TextSpan(
                                    text: '  ·  $online online now',
                                    style: p.ui(14, FontWeight.w500, color: p.onlineText),
                                  ),
                              ]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Previous country',
                        icon: Icon(Icons.chevron_left, color: p.text),
                        onPressed: () => _step(widget.onPrevious),
                      ),
                      IconButton.filled(
                        tooltip: 'Next country',
                        style: IconButton.styleFrom(backgroundColor: p.active),
                        icon: const Icon(Icons.chevron_right, color: Colors.white),
                        onPressed: () => _step(widget.onNext),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
