import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/map_geometry.dart';
import '../providers/city_providers.dart';
import '../services/city_catalog.dart';

/// A form field to choose the city of a country, from the map's city list.
///
/// Self-contained so it drops into any form (today's registration and profile
/// edit, and the rebuilt sign-up later): give it the country's ISO code and the
/// current `cityId`, get the new `cityId` back. "Other / prefer not to say"
/// returns null, which is also what is stored for it.
///
/// The parent resets [value] to null when the country changes.
class CityPicker extends ConsumerStatefulWidget {
  const CityPicker({
    super.key,
    required this.countryCode,
    required this.value,
    required this.onChanged,
    this.decoration = const InputDecoration(),
  });

  /// ISO alpha-2 code of the chosen country; null disables the field.
  final String? countryCode;

  /// The chosen city's id, or null (none chosen / other / prefer not to say).
  final String? value;
  final ValueChanged<String?> onChanged;

  /// Border and padding, to match the form around it. The label is set here.
  final InputDecoration decoration;

  static const otherLabel = 'Other / prefer not to say';

  @override
  ConsumerState<CityPicker> createState() => _CityPickerState();
}

class _CityPickerState extends ConsumerState<CityPicker> {
  /// The user explicitly chose "Other / prefer not to say" (value stays null).
  bool _choseOther = false;

  @override
  void didUpdateWidget(CityPicker old) {
    super.didUpdateWidget(old);
    if (old.countryCode != widget.countryCode) _choseOther = false;
  }

  Future<void> _open(List<MapCity> cities) async {
    final picked = await showModalBottomSheet<_Pick>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _CitySearchSheet(cities: cities, selectedId: widget.value),
    );
    if (picked == null || !mounted) return; // dismissed: no change
    setState(() => _choseOther = picked.cityId == null);
    widget.onChanged(picked.cityId);
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(cityCatalogProvider);
    final code = widget.countryCode;
    final cities = catalog.value?.citiesOf(code) ?? const <MapCity>[];
    final city = catalog.value?.find(code, widget.value);
    final enabled = code != null && catalog.hasValue;

    final String? text;
    if (city != null) {
      text = city.displayName;
    } else if (widget.value != null || _choseOther) {
      // an id no longer in the list counts as "other"
      text = CityPicker.otherLabel;
    } else {
      text = null;
    }

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: enabled ? () => _open(cities) : null,
      child: InputDecorator(
        isEmpty: text == null,
        decoration: widget.decoration.copyWith(
          labelText: 'City (optional)',
          enabled: enabled,
          helperText: code == null ? 'Choose your country first' : null,
          suffixIcon: catalog.isLoading
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox.square(
                      dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                )
              : const Icon(Icons.arrow_drop_down),
        ),
        child: text == null ? null : Text(text, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}

class _Pick {
  const _Pick(this.cityId);
  final String? cityId;
}

class _CitySearchSheet extends StatefulWidget {
  const _CitySearchSheet({required this.cities, required this.selectedId});
  final List<MapCity> cities;
  final String? selectedId;

  @override
  State<_CitySearchSheet> createState() => _CitySearchSheetState();
}

class _CitySearchSheetState extends State<_CitySearchSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = foldForSearch(_query.trim());
    final shown = q.isEmpty
        ? widget.cities
        : widget.cities.where((c) => foldForSearch(c.displayName).contains(q)).toList();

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
                  hintText: 'Search your city',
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
              child: ListView(
                children: [
                  ListTile(
                    leading: const Icon(Icons.more_horiz),
                    title: const Text(CityPicker.otherLabel),
                    subtitle: const Text('Your city is not listed, or you prefer not to say'),
                    onTap: () => Navigator.of(context).pop(const _Pick(null)),
                  ),
                  const Divider(height: 1),
                  for (final c in shown)
                    ListTile(
                      title: Text(c.displayName),
                      selected: c.id == widget.selectedId,
                      trailing: c.id == widget.selectedId ? const Icon(Icons.check) : null,
                      onTap: () => Navigator.of(context).pop(_Pick(c.id)),
                    ),
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No city matches “$_query”. Choose “${CityPicker.otherLabel}” above.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF6B7682)),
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
