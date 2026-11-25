import 'package:flutter/material.dart';

import '../models/map_geometry.dart';
import '../models/map_stats.dart';
import 'world_map_palette.dart';

const _ink = WorldMapPalette.sheetText;
const _muted = WorldMapPalette.sheetMuted;
const _surface = WorldMapPalette.sheetSurface;

/// The draggable sheet that slides up when a country is selected. It sits in a
/// Stack above the map, so the visible part of the map stays interactive.
/// Dragging it all the way down closes it (same as the close button).
///
/// It shows only what the server published (see CountryStats); it never hides
/// or computes anything for privacy itself.
class CountryStatsSheet extends StatelessWidget {
  const CountryStatsSheet({
    super.key,
    required this.countryName,
    required this.stats,
    required this.noStatsText,
    required this.cities,
    required this.selectedCityId,
    required this.onCityTap,
    required this.onClose,
    required this.initialSize,
  });

  final String countryName;

  /// Null when there is nothing to show; [noStatsText] then says why (no teachers, or
  /// the numbers are not loaded: not the same thing).
  final CountryStats? stats;
  final String noStatsText;

  /// This country's cities (from the map asset), to look up names.
  final List<MapCity> cities;
  final String? selectedCityId;
  final ValueChanged<String> onCityTap;
  final VoidCallback onClose;

  /// Starting height, as a fraction of the space under the app bar.
  final double initialSize;

  @override
  Widget build(BuildContext context) {
    return NotificationListener<DraggableScrollableNotification>(
      onNotification: (n) {
        if (n.extent <= 0.02) onClose();
        return false;
      },
      child: DraggableScrollableSheet(
        initialChildSize: initialSize,
        minChildSize: 0,
        maxChildSize: 0.9,
        snap: true,
        snapSizes: [initialSize],
        builder: (context, scroll) => Material(
          color: WorldMapPalette.sheet,
          elevation: 12,
          shadowColor: WorldMapPalette.sheetShadow,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          clipBehavior: Clip.antiAlias,
          child: ListView(
            controller: scroll,
            padding: EdgeInsets.fromLTRB(
                20, 8, 12, 16 + MediaQuery.paddingOf(context).bottom),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: WorldMapPalette.sheetHandle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(countryName,
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w600, color: _ink)),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close, color: _muted),
                    onPressed: onClose,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _content(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content() {
    final s = stats;
    if (s == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(noStatsText,
            style: const TextStyle(fontSize: 14, color: _muted)),
      );
    }

    final rows = <(MapCity, int)>[];
    var other = s.otherCities;
    s.cities?.forEach((id, n) {
      final city = cities.where((c) => c.id == id).firstOrNull;
      if (city == null) {
        other += n; // unknown id (asset older than the data): count it as other
      } else {
        rows.add((city, n));
      }
    });
    rows.sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$1.name.compareTo(b.$1.name));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _StatTile(
                label: 'Teachers',
                value: s.fewerThan3 ? 'Fewer than 3' : '${s.teachers}',
              ),
            ),
            if (s.online != null) ...[
              const SizedBox(width: 10),
              Expanded(
                child: _StatTile(
                  label: 'Online now',
                  value: '${s.online}',
                  dot: s.online! > 0 ? WorldMapPalette.gold : null,
                ),
              ),
            ],
          ],
        ),
        if (s.isRestricted)
          const Padding(
            padding: EdgeInsets.only(top: 14),
            child: Text(
              'To protect teachers, only the total is shown for this country.',
              style: TextStyle(fontSize: 13, color: _muted),
            ),
          )
        else ...[
          const SizedBox(height: 18),
          const Text('Cities',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _ink)),
          const SizedBox(height: 6),
          for (final (city, n) in rows)
            _CityRow(
              name: city.displayName,
              count: n,
              selected: city.id == selectedCityId,
              onTap: () => onCityTap(city.id),
            ),
          if (other > 0) _CityRow(name: 'Other cities', count: other),
          if (rows.isEmpty && other == 0)
            const Text('No cities to show yet.', style: TextStyle(fontSize: 13, color: _muted)),
        ],
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value, this.dot});

  final String label;
  final String value;
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (dot != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(value,
                    style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: WorldMapPalette.royalBlue)),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
        ],
      ),
    );
  }
}

class _CityRow extends StatelessWidget {
  const _CityRow({required this.name, required this.count, this.selected = false, this.onTap});

  final String name;
  final int count;
  final bool selected;

  /// Null for "Other cities" (no pin to show).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      selected: selected,
      selectedTileColor: WorldMapPalette.sheetSelected,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      leading: Icon(
        onTap == null ? Icons.more_horiz : Icons.place,
        color: onTap == null ? _muted : WorldMapPalette.orange,
        size: 20,
      ),
      minLeadingWidth: 20,
      title: Text(name, style: const TextStyle(fontSize: 14, color: _ink)),
      trailing: Text('$count',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _ink)),
      onTap: onTap,
    );
  }
}
