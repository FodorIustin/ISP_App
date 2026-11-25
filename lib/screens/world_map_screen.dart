import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/map_geometry.dart';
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

  static const _palette = WorldMapPalette.light;

  /// Starting height of the country sheet, as a share of the map area.
  static const _sheetSize = 0.4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final geometry = ref.watch(mapGeometryProvider);
    final stats = ref.watch(mapStatsProvider);
    final selection = ref.watch(mapSelectionProvider);
    final select = ref.read(mapSelectionProvider.notifier);

    final g = geometry.value;
    final live = stats.value;
    final s = live?.countries;
    final ready = g != null && s != null;
    final error = geometry.error ?? stats.error;

    return Scaffold(
      backgroundColor: _palette.ocean,
      appBar: AppBar(
        title: const Text('World map'),
        backgroundColor: Colors.white,
        foregroundColor: WorldMapPalette.royalBlue,
        surfaceTintColor: Colors.white,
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
          ? _Message('The map could not be loaded.\n$error')
          : !ready
              ? const _Loading()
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
                            palette: _palette,
                            onTapCountry: (c) =>
                                c == null ? select.clear() : select.selectCountry(c),
                          ),
                        ),
                        const Positioned(left: 12, right: 12, bottom: 0, child: _Legend()),
                        Positioned(
                          left: 12,
                          right: 12,
                          top: 12,
                          child: IgnorePointer(child: Center(child: _Note(_noteFor(live!)))),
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

  static String? _noteFor(MapStats live) {
    if (live.stale) {
      return live.countries.isEmpty
          ? "You're offline. The numbers will appear when you're connected."
          : "You're offline. Showing the last numbers.";
    }
    return live.countries.isEmpty ? 'No teachers on the map yet.' : null;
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

/// A quiet line above the map. A new note waits a moment, so the instant between
/// cached and live numbers when the map opens doesn't flash one.
class _Note extends StatefulWidget {
  const _Note(this.text);
  final String? text;

  @override
  State<_Note> createState() => _NoteState();
}

class _NoteState extends State<_Note> {
  static const _delay = Duration(seconds: 2);
  Timer? _timer;
  String? _shown;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_Note old) {
    super.didUpdateWidget(old);
    if (widget.text != old.text) _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (widget.text == null) {
      _shown = null; // called before build: no setState needed
    } else {
      _timer = Timer(_delay, () => setState(() => _shown = widget.text));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _shown;
    if (text == null) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Color(0xFF33414D))),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  static const _palette = WorldMapPalette.light;
  static const _text = TextStyle(fontSize: 11, color: Color(0xFF33414D));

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
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Teachers', style: _text),
                  for (var b = 0; b <= teacherBucketLowerBounds.length; b++)
                    _swatch(_palette.fillFor(b), activityBucketLabel(b)),
                  _swatch(_palette.onlineDot, 'online now', round: true),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Illustrative map — borders are not authoritative.',
              style: TextStyle(fontSize: 10, color: _palette.footerText),
            ),
          ],
        ),
      ),
    );
  }

  Widget _swatch(Color color, String label, {bool round = false}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              shape: round ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: round ? null : BorderRadius.circular(3),
              border: Border.all(color: const Color(0x22000000), width: 0.5),
            ),
          ),
          const SizedBox(width: 4),
          Text(label, style: _text),
        ],
      );
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.public, size: 72, color: Color(0x33003E6D)),
          SizedBox(height: 12),
          SizedBox(
            width: 120,
            child: LinearProgressIndicator(
              color: WorldMapPalette.teal,
              backgroundColor: Color(0x22003E6D),
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(text, textAlign: TextAlign.center),
        ),
      );
}
