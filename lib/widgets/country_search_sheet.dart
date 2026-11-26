import 'package:flutter/material.dart';

import '../models/map_stats.dart';
import 'world_map_palette.dart';

const _p = WorldMapPalette.clearSky;

/// One country in the search list.
typedef CountrySearchEntry = ({String code, String name, CountryStats stats});

/// "Find a country": a searchable list of the countries that have teachers.
/// Tiny countries are hard to tap at world zoom; this is the way in.
/// Opened with [showCountrySearch]; returns the chosen ISO code, or null.
Future<String?> showCountrySearch(BuildContext context, List<CountrySearchEntry> entries) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: _p.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    // Inter and the map's colours, like the screen that opens it
    builder: (context) => Theme(data: _p.themeOf(context), child: _CountrySearchSheet(entries: entries)),
  );
}

class _CountrySearchSheet extends StatefulWidget {
  const _CountrySearchSheet({required this.entries});
  final List<CountrySearchEntry> entries;

  @override
  State<_CountrySearchSheet> createState() => _CountrySearchSheetState();
}

class _CountrySearchSheetState extends State<_CountrySearchSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = widget.entries
        .where((e) => q.isEmpty || e.name.toLowerCase().contains(q) || e.code.toLowerCase() == q)
        .toList();

    return FractionallySizedBox(
      heightFactor: 0.85,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Find a country',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: _p.surfaceTint,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        widget.entries.isEmpty
                            ? 'No country has teachers yet.'
                            : 'No country with teachers matches “$_query”.',
                        style: TextStyle(color: _p.textMuted),
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final e = shown[i];
                        return ListTile(
                          leading: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: _p.active,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          title: Text(e.name),
                          trailing: Text(
                            e.stats.fewerThan3 ? 'Fewer than 3' : '${e.stats.teachers}',
                            style: TextStyle(color: _p.textMuted),
                          ),
                          onTap: () => Navigator.of(context).pop(e.code),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
