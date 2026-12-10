import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/admin_providers.dart';
import '../../services/country_codes.dart';
import '../../widgets/auth_widgets.dart';
import '../../widgets/country_picker.dart' show CountrySearchSheet;
import 'admin_widgets.dart';

/// Countries where showing cities could put teachers at risk (config/mapPrivacy):
/// the map shows only the country's total there. Changes are saved together with Save.
class SensitiveCountriesScreen extends ConsumerStatefulWidget {
  const SensitiveCountriesScreen({super.key});

  @override
  ConsumerState<SensitiveCountriesScreen> createState() => _SensitiveCountriesScreenState();
}

class _SensitiveCountriesScreenState extends ConsumerState<SensitiveCountriesScreen> {
  /// The list being edited; null = not changed (shows the saved list).
  List<String>? _draft;
  bool _saving = false;

  Future<void> _add(List<String> current) async {
    final picked = await showModalBottomSheet<Country>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => const CountrySearchSheet(),
    );
    if (picked == null || current.contains(picked.code)) return;
    setState(() => _draft = [...current, picked.code]..sort());
  }

  Future<void> _save(List<String> list) async {
    setState(() => _saving = true);
    final service = ref.read(adminServiceProvider);
    final ok = await runAdminAction(context, () => service.setSensitiveCountries(list),
        done: 'Saved. The map updates within a minute.');
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) _draft = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(sensitiveCountriesProvider);
    return AdminPage(
      title: 'Sensitive countries',
      body: saved.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const AdminEmpty('The list could not be loaded.'),
        data: (savedList) {
          final list = _draft ?? savedList;
          final changed = _draft != null;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'In these countries the map shows only how many teachers there are, '
                'never which cities. Use it where being seen as part of ISP could put '
                'teachers at risk.',
                style: TextStyle(fontSize: 13, color: Color(0xff444444), height: 1.4),
              ),
              const SizedBox(height: 16),
              AdminCard(
                child: list.isEmpty
                    ? const Text('No sensitive countries.',
                        style: TextStyle(fontSize: 13, color: AuthColors.grey))
                    : Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final code in list)
                            InputChip(
                              label: Text(countryByCode(code)?.name ?? code),
                              onDeleted: _saving
                                  ? null
                                  : () => setState(() => _draft = [...list]..remove(code)),
                              deleteButtonTooltipMessage: 'Remove',
                            ),
                        ],
                      ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _saving ? null : () => _add(list),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add a country'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AuthColors.royalBlue,
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              if (changed) ...[
                const SizedBox(height: 20),
                PrimaryButton(label: 'Save', loading: _saving, onPressed: () => _save(list)),
                const SizedBox(height: 6),
                Center(
                  child: TextButton(
                    onPressed: _saving ? null : () => setState(() => _draft = null),
                    child: const Text('Cancel changes'),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
