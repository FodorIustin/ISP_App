import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/services/country_codes.dart';

void main() {
  final world = jsonDecode(File('assets/map/world.json').readAsStringSync()) as Map<String, dynamic>;
  final countries = world['countries'] as Map<String, dynamic>;

  test('every code is a map country with the same English name', () {
    registrationCountryCodes.forEach((name, code) {
      expect(countries.containsKey(code), isTrue, reason: code);
      expect((countries[code] as Map)['name'], name, reason: code);
    });
  });

  test('every country in the registration list has a code', () {
    final dart = File('lib/screens/register_profile_screen.dart').readAsStringSync();
    final block = RegExp(r'_countries = \[([\s\S]*?)\];').firstMatch(dart)!.group(1)!;
    final names = RegExp(r"\(\s*'[^']*',\s*'([^']+)'\s*\)").allMatches(block).map((m) => m.group(1)!);
    expect(names, hasLength(17));
    for (final n in names) {
      expect(countryCodeForName(n), isNotNull, reason: n);
    }
  });

  test('unknown or null names have no code', () {
    expect(countryCodeForName('Atlantis'), isNull);
    expect(countryCodeForName(null), isNull);
  });

  group('profile edit sheet (stored country outside the list)', () {
    const list = ['Albania', 'Romania'];

    test('the stored country is offered first, not replaced by Albania', () {
      expect(countryOptionsFor('Cambodia', list), ['Cambodia', 'Albania', 'Romania']);
      expect(countryOptionsFor('Romania', list), list);
      expect(countryOptionsFor('', list), list);
    });

    test('keeping the stored country keeps the stored code', () {
      expect(profileCountryCode(chosenCountry: 'Cambodia', storedCountry: 'Cambodia', storedCode: 'KH'), 'KH');
      expect(profileCountryCode(chosenCountry: 'Cambodia', storedCountry: 'Cambodia', storedCode: null), isNull);
      expect(profileCountryCode(chosenCountry: 'Romania', storedCountry: 'Romania', storedCode: null), 'RO');
    });

    test('choosing a new country takes its code from the table', () {
      expect(profileCountryCode(chosenCountry: 'Romania', storedCountry: 'Cambodia', storedCode: 'KH'), 'RO');
    });
  });
}
