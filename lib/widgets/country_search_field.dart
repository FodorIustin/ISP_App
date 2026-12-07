import 'package:flutter/material.dart';

import '../models/map_stats.dart';
import 'world_map_palette.dart';

/// One country the search can find: every country on the map, with its published
/// numbers when it has ISP teachers.
typedef CountrySearchEntry = ({String code, String name, CountryStats? stats});

/// The small rounded search field at the top of the map ("Search a country"). Typing
/// lists the matching countries (countries with ISP teachers first, with their teacher
/// count as published); picking one calls [onPick] and closes the keyboard.
class CountrySearchField extends StatefulWidget {
  const CountrySearchField({
    super.key,
    required this.entries,
    required this.onPick,
    required this.palette,
  });

  final List<CountrySearchEntry> entries;
  final ValueChanged<String> onPick;
  final WorldMapPalette palette;

  /// At most this many matches are listed.
  static const maxResults = 6;

  /// The matches for [query]: names containing it (case and accents ignored), countries
  /// with teachers first, then names starting with it, then A–Z.
  static List<CountrySearchEntry> matches(List<CountrySearchEntry> entries, String query) {
    final q = fold(query.trim());
    if (q.isEmpty) return const [];
    final found = [
      for (final e in entries)
        if (fold(e.name).contains(q)) e,
    ];
    int rank(CountrySearchEntry e) => (e.stats == null ? 2 : 0) + (fold(e.name).startsWith(q) ? 0 : 1);
    found.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : a.name.compareTo(b.name);
    });
    return found.take(maxResults).toList();
  }

  /// Lower case, without the common accents (so "cote" finds "Côte d'Ivoire").
  static String fold(String s) {
    const from = 'àáâãäåçèéêëìíîïñòóôõöøùúûüýÿăâîșşțţ';
    const to = 'aaaaaaceeeeiiiinoooooouuuuyyaaisstt';
    final lower = s.toLowerCase();
    final b = StringBuffer();
    for (final ch in lower.split('')) {
      final i = from.indexOf(ch);
      b.write(i < 0 ? ch : to[i]);
    }
    return b.toString();
  }

  /// "42 teachers", "1 teacher", "Fewer than 3".
  static String teachersText(CountryStats s) => s.fewerThan3
      ? 'Fewer than 3'
      : '${s.teachers} ${s.teachers == 1 ? 'teacher' : 'teachers'}';

  @override
  State<CountrySearchField> createState() => _CountrySearchFieldState();
}

class _CountrySearchFieldState extends State<CountrySearchField> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _pick(String code) {
    _text.clear();
    _focus.unfocus(); // the keyboard closes
    widget.onPick(code);
  }

  BoxDecoration _card(double radius) => BoxDecoration(
        color: widget.palette.surface,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [BoxShadow(color: widget.palette.shadow, blurRadius: 8, offset: const Offset(0, 2))],
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final results = _focus.hasFocus ? CountrySearchField.matches(widget.entries, _text.text) : const [];
    final typing = _focus.hasFocus && _text.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: 44,
          decoration: _card(22),
          padding: const EdgeInsets.only(left: 14),
          child: Row(
            children: [
              Icon(Icons.search, size: 20, color: p.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _text,
                  focusNode: _focus,
                  textInputAction: TextInputAction.search,
                  style: p.ui(15, FontWeight.w400),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: 'Search a country',
                    hintStyle: p.ui(15, FontWeight.w400, color: p.textMuted),
                  ),
                  // the keyboard's search key picks the first match
                  onSubmitted: (_) {
                    if (results.isNotEmpty) _pick(results.first.code);
                  },
                ),
              ),
              if (_text.text.isNotEmpty)
                SizedBox.square(
                  dimension: 44,
                  child: IconButton(
                    tooltip: 'Clear',
                    padding: EdgeInsets.zero,
                    icon: Icon(Icons.close, size: 18, color: p.textMuted),
                    onPressed: _text.clear,
                  ),
                )
              else
                const SizedBox(width: 14),
            ],
          ),
        ),
        if (typing) ...[
          const SizedBox(height: 6),
          Container(
            decoration: _card(16),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: results.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text('No country found',
                          style: p.ui(14, FontWeight.w400, color: p.textMuted)),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final e in results)
                          ListTile(
                            dense: true,
                            minTileHeight: 44,
                            title: Text(e.name, style: p.ui(15, FontWeight.w500)),
                            trailing: e.stats == null
                                ? null
                                : Text(CountrySearchField.teachersText(e.stats!),
                                    style: p.ui(13, FontWeight.w600, color: p.number)),
                            onTap: () => _pick(e.code),
                          ),
                      ],
                    ),
            ),
          ),
        ],
      ],
    );
  }
}
