import 'package:flutter/material.dart';

import '../models/map_geometry.dart';
import '../models/map_stats.dart';
import 'world_map_palette.dart';

const _p = WorldMapPalette.clearSky;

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
    this.didYouKnow,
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

  /// A line about the country itself (capital, population: Natural Earth, not teacher
  /// data), under its name.
  final String? didYouKnow;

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
          color: _p.surface,
          elevation: 12,
          shadowColor: _p.shadow,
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
                    color: _p.handle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(countryName, style: _p.ui(24, FontWeight.w600)),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: Icon(Icons.close, color: _p.textMuted),
                    onPressed: onClose,
                  ),
                ],
              ),
              if (didYouKnow case final fact?)
                Padding(
                  padding: const EdgeInsets.only(right: 8, bottom: 4),
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                          text: 'Did you know? ',
                          style: _p.ui(13, FontWeight.w600, color: _p.textMuted)),
                      TextSpan(text: fact),
                    ]),
                    style: _p.ui(13, FontWeight.w400, color: _p.textMuted),
                  ),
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
        child: Text(noStatsText, style: _p.ui(15, FontWeight.w400, color: _p.textMuted)),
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
                  online: s.online! > 0,
                ),
              ),
            ],
          ],
        ),
        if (s.isRestricted)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              'To protect teachers, only the total is shown for this country.',
              style: _p.ui(14, FontWeight.w400, color: _p.textMuted),
            ),
          )
        else ...[
          const SizedBox(height: 20),
          Text('Cities', style: _p.ui(15, FontWeight.w600)),
          const SizedBox(height: 4),
          for (final (city, n) in rows)
            _CityRow(
              name: city.displayName,
              count: n,
              selected: city.id == selectedCityId,
              onTap: () => onCityTap(city.id),
            ),
          if (other > 0) _CityRow(name: 'Other cities', count: other),
          if (rows.isEmpty && other == 0)
            Text('No cities to show yet.',
                style: _p.ui(14, FontWeight.w400, color: _p.textMuted)),
        ],
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value, this.online = false});

  final String label;
  final String value;

  /// Shows the green ring next to the label.
  final bool online;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: _p.surfaceTint, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: _p.ui(30, FontWeight.w600, color: _p.number)),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              if (online) ...[
                Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: _p.online, width: _p.onlineWidth),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  style: _p.ui(13, FontWeight.w500, color: online ? _p.onlineText : _p.textMuted),
                ),
              ),
            ],
          ),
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
      minTileHeight: 52,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      selected: selected,
      selectedTileColor: _p.selectedRow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      leading: Icon(
        onTap == null ? Icons.more_horiz : Icons.place,
        color: onTap == null ? _p.textMuted : _p.active,
        size: 22,
      ),
      minLeadingWidth: 22,
      title: Text(name, style: _p.ui(16, FontWeight.w500)),
      trailing: Text('$count', style: _p.ui(16, FontWeight.w600, color: _p.number)),
      onTap: onTap,
    );
  }
}
