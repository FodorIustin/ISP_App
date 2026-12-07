import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/app_user.dart';
import 'package:my_app/providers/city_providers.dart';
import 'package:my_app/screens/profile_screen.dart';
import 'package:my_app/services/city_catalog.dart';
import 'package:my_app/services/country_codes.dart';
import 'package:my_app/services/map_hit_test.dart';
import 'package:my_app/services/user_service.dart';
import 'package:my_app/widgets/city_picker.dart';
import 'package:my_app/widgets/country_picker.dart';

import 'map_test_helpers.dart';

void main() {
  final world = jsonDecode(File('assets/map/world.json').readAsStringSync()) as Map<String, dynamic>;
  final mapCountries = world['countries'] as Map<String, dynamic>;
  final cities = (jsonDecode(File('assets/map/cities.json').readAsStringSync()) as Map)['cities'] as Map;
  final g = loadTestGeometry();

  group('the country list', () {
    test('every map country is in it once (Western Sahara, a disputed area, is not)', () {
      final codes = [for (final c in allCountries) c.code];
      final names = [for (final c in allCountries) c.name];
      expect(codes.toSet(), hasLength(codes.length), reason: 'no duplicate code');
      expect(names.toSet(), hasLength(names.length), reason: 'no duplicate name');
      expect(codes.toSet(), mapCountries.keys.toSet().difference({'EH'}));
      expect(allCountries, hasLength(235));
      // every listed country has a map shape (tappable, with an outline at both levels)
      for (final c in allCountries) {
        expect(g.countries[c.code], isNotNull, reason: c.code);
      }
    });

    test('Western Sahara is drawn only as a disputed area (so not offered)', () {
      final eh = g.countries['EH']!;
      final sahara = g.disputed.firstWhere((d) => d.name == 'W. Sahara');
      expect(sahara.detail.contains(eh.label), isTrue);
      expect(hitTestCountry(g, eh.label), isNull, reason: 'a tap there selects nothing');
    });

    test('Kosovo and Taiwan are countries; no disputed area is', () {
      expect(countryByCode('XK')?.name, 'Kosovo');
      expect(countryByCode('TW')?.name, 'Taiwan');
      final names = {for (final c in allCountries) c.name};
      for (final d in g.disputed) {
        expect(names, isNot(contains(d.name)), reason: d.name);
      }
      expect(names, isNot(contains('Crimea')));
      expect(names, isNot(contains('Somaliland')));
      expect(names, isNot(contains('N. Cyprus')));
    });

    test('short English names, no abbreviations, sorted by name', () {
      expect(countryByCode('CZ')!.name, 'Czechia');
      expect(countryByCode('MK')!.name, 'North Macedonia');
      expect(countryByCode('CD')!.name, 'DR Congo');
      expect(countryByCode('US')!.name, 'United States');
      expect(countryByCode('BA')!.name, 'Bosnia and Herzegovina');
      expect(countryByCode('DO')!.name, 'Dominican Republic');
      expect(countryByCode('ST')!.name, 'São Tomé and Príncipe');
      for (final c in allCountries) {
        expect(c.name, isNot(contains('.')), reason: c.name);
      }
      final folded = [for (final c in allCountries) foldForSearch(c.name)];
      expect(folded, [...folded]..sort());
    });

    test('the ISP countries: 25, all listed, each with cities to choose', () {
      expect(ispCountries, hasLength(25));
      expect([for (final c in ispCountries) c.name], [
        'Albania', 'Armenia', 'Austria', 'Belgium', 'Bulgaria', 'Cambodia', 'Czechia',
        'France', 'Germany', 'Greece', 'Hungary', 'Kyrgyzstan', 'Mongolia', 'Nepal',
        'Netherlands', 'North Macedonia', 'Poland', 'Portugal', 'Romania', 'Russia',
        'Spain', 'Sri Lanka', 'Taiwan', 'Ukraine', 'Vietnam',
      ]);
      for (final c in ispCountries) {
        // Natural Earth has few places in some (North Macedonia 3, Armenia 8, Austria 9);
        // "Other / prefer not to say" covers the rest
        expect((cities[c.code] as List?)?.length ?? 0, greaterThanOrEqualTo(3), reason: c.name);
      }
    });

    test('flags from the code', () {
      expect(countryByCode('RO')!.flag, '🇷🇴');
      expect(countryByCode('CZ')!.flag, '🇨🇿');
      expect(flagForCode('XK'), '🇽🇰');
      expect(flagForCode(null), '🌍');
      expect(countryFlag('Czech Republic'), '🇨🇿');
      expect(countryFlag('Atlantis'), '🌍');
    });
  });

  group('aliases (names stored by older versions)', () {
    test('"Czech Republic" → CZ, shown as Czechia', () {
      expect(countryCodeForName('Czech Republic'), 'CZ');
      expect(countryCodeForName('  czech republic '), 'CZ');
      expect(countryCodeForName('Czechia'), 'CZ');
      expect(displayCountryName('Czech Republic'), 'Czechia');
      expect(countryForName('Czech Republic')!.name, 'Czechia');
    });

    test('other spellings and accents', () {
      expect(countryCodeForName('Macedonia'), 'MK');
      expect(countryCodeForName('USA'), 'US');
      expect(countryCodeForName('United States of America'), 'US');
      expect(countryCodeForName('Democratic Republic of the Congo'), 'CD');
      expect(countryCodeForName("Cote d'Ivoire"), 'CI');
      expect(countryCodeForName('Ivory Coast'), 'CI');
      expect(countryCodeForName('Viet Nam'), 'VN');
      expect(countryCodeForName('Sao Tome and Principe'), 'ST');
    });

    test('every name of the first registration list (Poland event) still resolves', () {
      firstRegistrationNames.forEach((code, name) {
        expect(countryCodeForName(name), code, reason: name);
      });
    });

    test('every list name resolves to its own code', () {
      for (final c in allCountries) {
        expect(countryCodeForName(c.name), c.code, reason: c.name);
      }
    });

    test('unknown or empty names: no code, shown as stored', () {
      expect(countryCodeForName('Atlantis'), isNull);
      expect(countryCodeForName(''), isNull);
      expect(countryCodeForName(null), isNull);
      expect(displayCountryName('Atlantis'), 'Atlantis');
    });

    test('the same aliases as the server and the backfill script (places.json)', () {
      final places = jsonDecode(File('functions/map/places.json').readAsStringSync()) as Map;
      final names = (places['names'] as Map).cast<String, String>();
      names.forEach((name, code) => expect(countryCodeForName(name), code, reason: name));
      expect(names['czech republic'], 'CZ');
    });

    test('AppUser: shown under today\'s name, the stored name kept', () {
      const u = AppUser(
        uid: 'u', name: 'A', country: 'Czechia', storedCountry: 'Czech Republic',
        photoUrl: '', points: 0, isOnline: false, lastSeen: null,
      );
      expect(u.country, 'Czechia');
      expect(u.storedCountry, 'Czech Republic');
    });
  });

  group('chats and leaderboard keep working for existing countries', () {
    String oldChatId(String name) => 'country_${name.toLowerCase().replaceAll(' ', '_')}';

    test('country chat ids: unchanged for the first list; one room after a rename', () {
      firstRegistrationNames.forEach((code, name) {
        expect(countryChatId(name), oldChatId(name), reason: name);
        expect(countryChatId(countryByCode(code)!.name), oldChatId(name),
            reason: '${countryByCode(code)!.name} uses the existing room');
      });
      expect(countryChatId('Czechia'), 'country_czech_republic');
      expect(countryChatId('Nepal'), 'country_nepal');
      expect(countryChatId('Sri Lanka'), 'country_sri_lanka');
      expect(countryChatId('Atlantis'), 'country_atlantis');
    });

    test('leaderboard: old and new names are one row', () {
      final rows = UserService.countryLeaderboard([
        {'country': 'Czech Republic', 'points': 10},
        {'country': 'Czechia', 'points': 5},
        {'country': 'Romania', 'points': 12},
        {'country': 'Atlantis', 'points': 1},
      ]);
      expect(rows, [
        {'country': 'Czechia', 'points': 15, 'members': 2},
        {'country': 'Romania', 'points': 12, 'members': 1},
        {'country': 'Atlantis', 'points': 1, 'members': 1},
      ]);
    });
  });

  group('profile edit: pre-selection and saving', () {
    test('pre-selects from the stored code, else from the stored name', () {
      expect(storedCountry(storedName: 'Czech Republic', storedCode: null)!.code, 'CZ');
      expect(storedCountry(storedName: 'Czech Republic', storedCode: 'CZ')!.name, 'Czechia');
      expect(storedCountry(storedName: 'Romania', storedCode: 'ZZ')!.code, 'RO');
      expect(storedCountry(storedName: 'Atlantis', storedCode: null), isNull);
      expect(storedCountry(storedName: '', storedCode: null), isNull);
    });

    test('keeping the country keeps the stored name; a new country is saved by its list name', () {
      final cz = countryByCode('CZ')!;
      expect(profileCountryToSave(chosen: cz, storedName: 'Czech Republic', storedCode: null),
          (country: 'Czech Republic', countryCode: 'CZ'));
      expect(profileCountryToSave(chosen: cz, storedName: 'Czech Republic', storedCode: 'CZ'),
          (country: 'Czech Republic', countryCode: 'CZ'));
      expect(profileCountryToSave(chosen: null, storedName: 'Atlantis', storedCode: null),
          (country: 'Atlantis', countryCode: null));
      expect(profileCountryToSave(chosen: countryByCode('NP'), storedName: 'Czech Republic', storedCode: 'CZ'),
          (country: 'Nepal', countryCode: 'NP'));
      expect(profileCountryToSave(chosen: cz, storedName: 'Atlantis', storedCode: null),
          (country: 'Czechia', countryCode: 'CZ'));
    });

    final catalog = decodeCityCatalog(File('assets/map/cities.json').readAsStringSync());
    Future<void> pumpSheet(WidgetTester tester, AppUser user) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [cityCatalogProvider.overrideWith((ref) async => catalog)],
        child: MaterialApp(home: Scaffold(body: EditProfileSheet(user: user))),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('a user stored as "Czech Republic" sees Czechia selected and its cities',
        (tester) async {
      final prague = catalog.citiesOf('CZ').firstWhere((c) => c.name == 'Prague');
      await pumpSheet(
        tester,
        AppUser(
          uid: 'u', name: 'Ana', country: displayCountryName('Czech Republic'),
          storedCountry: 'Czech Republic', countryCode: null, cityId: prague.id,
          photoUrl: '', points: 0, isOnline: false, lastSeen: null,
        ),
      );
      final picker = tester.widget<CountryPicker>(find.byType(CountryPicker));
      expect(picker.value?.code, 'CZ');
      expect(find.descendant(of: find.byType(CountryPicker), matching: find.text('Czechia')),
          findsOneWidget);
      expect(find.descendant(of: find.byType(CountryPicker), matching: find.text('🇨🇿')),
          findsOneWidget);
      expect(tester.widget<CityPicker>(find.byType(CityPicker)).countryCode, 'CZ');
      expect(find.text('Prague'), findsOneWidget, reason: 'the saved city stays');
    });

    testWidgets('an unknown stored country is shown as stored, nothing else pre-selected',
        (tester) async {
      await pumpSheet(
        tester,
        const AppUser(
          uid: 'u', name: 'Ana', country: 'Atlantis', photoUrl: '', points: 0,
          isOnline: false, lastSeen: null,
        ),
      );
      final picker = tester.widget<CountryPicker>(find.byType(CountryPicker));
      expect(picker.value, isNull);
      expect(find.text('Atlantis'), findsOneWidget);
      expect(find.text('Albania'), findsNothing);
    });
  });

  group('the picker', () {
    testWidgets('ISP countries first, then all; search with aliases; pick', (tester) async {
      Country? picked;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => CountryPicker(
              value: picked,
              onChanged: (c) => setState(() => picked = c),
            ),
          ),
        ),
      ));
      await tester.tap(find.byType(CountryPicker));
      await tester.pumpAndSettle();
      expect(find.text('Search your country'), findsOneWidget);
      expect(find.text('ISP countries'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Albania').first).dy,
          lessThan(tester.getTopLeft(find.text('Armenia').first).dy));

      await tester.enterText(find.byType(TextField), 'czech republic');
      await tester.pumpAndSettle();
      expect(find.text('Czechia'), findsNWidgets(2), reason: 'under ISP countries and All countries');
      expect(find.text('All countries'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'kosovo');
      await tester.pumpAndSettle();
      expect(find.text('ISP countries'), findsNothing);
      expect(find.text('🇽🇰'), findsOneWidget);
      await tester.tap(find.text('Kosovo'));
      await tester.pumpAndSettle();
      expect(picked?.code, 'XK');
      expect(find.text('Kosovo'), findsOneWidget, reason: 'shown in the field');
    });

    test('sections: empty query = 25 ISP + all 235; search ignores accents', () {
      final all = countrySections('');
      expect(all.isp, hasLength(25));
      expect(all.all, hasLength(235));
      expect([for (final c in countrySections('cote').all) c.code], contains('CI'));
      expect(countrySections('zzzz').all, isEmpty);
    });
  });
}
