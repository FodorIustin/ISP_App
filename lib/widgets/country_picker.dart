import 'package:flutter/material.dart';

import '../services/country_codes.dart';

/// A form field to choose a country from the app's one country list
/// (lib/services/country_codes.dart): tapping it opens a sheet with a search field at
/// the top, "ISP countries" first, then "All countries", each with flag and name,
/// sorted by name. Used by registration and the profile edit sheet.
class CountryPicker extends StatelessWidget {
  const CountryPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.unlistedName,
    this.decoration = const InputDecoration(),
  });

  /// The chosen country, or null.
  final Country? value;

  /// Shown when [value] is null but the user has a stored country that is not in the
  /// list (kept as it is until they choose another).
  final String? unlistedName;

  final ValueChanged<Country> onChanged;

  /// Border and padding, to match the form around it. The label is set here.
  final InputDecoration decoration;

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<Country>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => CountrySearchSheet(selected: value),
    );
    if (picked != null) onChanged(picked); // dismissed: no change
  }

  @override
  Widget build(BuildContext context) {
    final c = value;
    final text = c?.name ?? unlistedName;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _open(context),
      child: InputDecorator(
        isEmpty: text == null,
        decoration: decoration.copyWith(
          labelText: 'Country',
          suffixIcon: const Icon(Icons.arrow_drop_down),
        ),
        child: text == null
            ? null
            : Row(
                children: [
                  Text(c?.flag ?? '🌍', style: const TextStyle(fontSize: 20)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text, overflow: TextOverflow.ellipsis)),
                ],
              ),
      ),
    );
  }
}

/// The sheet behind [CountryPicker]; pops the chosen [Country].
class CountrySearchSheet extends StatefulWidget {
  const CountrySearchSheet({super.key, this.selected});
  final Country? selected;

  @override
  State<CountrySearchSheet> createState() => _CountrySearchSheetState();
}

class _CountrySearchSheetState extends State<CountrySearchSheet> {
  String _query = '';

  Widget _header(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFF6B7682),
            letterSpacing: 0.3,
          ),
        ),
      );

  Widget _row(Country c) {
    final selected = c.code == widget.selected?.code;
    return ListTile(
      leading: Text(c.flag, style: const TextStyle(fontSize: 22)),
      title: Text(c.name),
      selected: selected,
      trailing: selected ? const Icon(Icons.check) : null,
      onTap: () => Navigator.of(context).pop(c),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sections = countrySections(_query);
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
                  hintText: 'Search your country',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: const Color(0xFFF5F7FA),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  if (sections.isp.isNotEmpty) ...[
                    SliverToBoxAdapter(child: _header('ISP countries')),
                    SliverList.builder(
                      itemCount: sections.isp.length,
                      itemBuilder: (_, i) => _row(sections.isp[i]),
                    ),
                  ],
                  if (sections.all.isNotEmpty) ...[
                    SliverToBoxAdapter(child: _header('All countries')),
                    SliverList.builder(
                      itemCount: sections.all.length,
                      itemBuilder: (_, i) => _row(sections.all[i]),
                    ),
                  ],
                  if (sections.all.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No country matches “$_query”.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFF6B7682)),
                        ),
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
}
