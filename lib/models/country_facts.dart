import 'dart:convert';

/// A country's capital and population, from Natural Earth (assets/map/facts.json, built
/// by scripts/map/build_country_facts.mjs): the "Did you know?" line in the country
/// sheet. Not teacher data.
class CountryFacts {
  const CountryFacts({this.capitals = const [], this.population, this.year});

  /// Usually one; a few countries have several (South Africa, Bolivia). Empty where none
  /// is shown (territories, and where the capital is contested).
  final List<String> capitals;
  final int? population;
  final int? year;

  static Map<String, CountryFacts> decode(String json) {
    final countries = (jsonDecode(json) as Map<String, dynamic>)['countries'] as Map<String, dynamic>;
    return {
      for (final e in countries.entries)
        e.key: CountryFacts(
          capitals: [
            for (final c in ((e.value['capital'] as String?) ?? '').split(', '))
              if (c.isNotEmpty) c,
          ],
          population: (e.value['population'] as num?)?.toInt(),
          year: (e.value['year'] as num?)?.toInt(),
        ),
    };
  }

  /// "Its capital is Bucharest, and about 19.4 million people live there (2019
  /// estimate)." Null when there is nothing to say.
  String? sentence() {
    final people = population == null ? null : 'about ${_people(population!)} people live there';
    final when = year == null ? '' : ' ($year estimate)';
    final capital = switch (capitals.length) {
      0 => null,
      1 => 'Its capital is ${capitals.single}',
      _ => 'It has ${capitals.length} capitals: '
          '${capitals.sublist(0, capitals.length - 1).join(', ')} and ${capitals.last}',
    };
    if (capital == null && people == null) return null;
    if (capital == null) return '${people![0].toUpperCase()}${people.substring(1)}$when.';
    if (people == null) return '$capital.';
    return '$capital, and $people$when.';
  }

  /// 19356544 → "19.4 million"; 56225 → "56,200"; 812 → "800".
  static String _people(int n) {
    if (n >= 1e9) return '${_one(n / 1e9)} billion';
    if (n >= 1e6) return '${_one(n / 1e6)} million';
    // three significant figures, with thousands separators
    final digits = n.toString().length;
    final unit = digits > 3 ? _pow10(digits - 3) : (n >= 100 ? 100 : 10);
    final rounded = ((n / unit).round() * unit).toString();
    return rounded.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  }

  static String _one(double v) => v >= 100 ? v.round().toString() : v.toStringAsFixed(1).replaceAll('.0', '');
  static int _pow10(int k) => k <= 0 ? 1 : 10 * _pow10(k - 1);
}
