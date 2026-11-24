import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/providers/city_providers.dart';
import 'package:my_app/services/city_catalog.dart';
import 'package:my_app/widgets/city_picker.dart';

/// A tiny form: a country switch and the picker, like registration.
class _Host extends StatefulWidget {
  const _Host();
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  String? country = 'RO';
  String? cityId;
  final log = <String?>[];

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(children: [
          TextButton(
            onPressed: () => setState(() {
              country = 'BG';
              cityId = null; // what the screens do when the country changes
            }),
            child: const Text('switch to BG'),
          ),
          TextButton(
            onPressed: () => setState(() {
              country = null;
              cityId = null;
            }),
            child: const Text('no country'),
          ),
          CityPicker(
            countryCode: country,
            value: cityId,
            onChanged: (id) => setState(() {
              cityId = id;
              log.add(id);
            }),
          ),
        ]),
      );
}

void main() {
  final catalog = decodeCityCatalog(File('assets/map/cities.json').readAsStringSync());

  Future<_HostState> pump(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [cityCatalogProvider.overrideWith((ref) async => catalog)],
      child: const MaterialApp(home: _Host()),
    ));
    await tester.pumpAndSettle();
    return tester.state<_HostState>(find.byType(_Host));
  }

  testWidgets('search without accents and pick a city', (tester) async {
    final host = await pump(tester);
    expect(find.text('City (optional)'), findsOneWidget);
    await tester.tap(find.byType(CityPicker));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'iasi');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Iași'));
    await tester.pumpAndSettle();
    expect(host.cityId, '1159149403');
    expect(find.text('Iași'), findsOneWidget); // shown in the field
  });

  testWidgets('"Other / prefer not to say" stores null and is shown', (tester) async {
    final host = await pump(tester);
    await tester.tap(find.byType(CityPicker));
    await tester.pumpAndSettle();
    await tester.tap(find.text(CityPicker.otherLabel));
    await tester.pumpAndSettle();
    expect(host.log, [null]);
    expect(host.cityId, isNull);
    expect(find.text(CityPicker.otherLabel), findsOneWidget);
  });

  testWidgets('changing country resets; no country disables', (tester) async {
    final host = await pump(tester);
    await tester.tap(find.byType(CityPicker));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'buch');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bucharest'));
    await tester.pumpAndSettle();
    expect(host.cityId, '1159151263');

    await tester.tap(find.text('switch to BG'));
    await tester.pumpAndSettle();
    expect(host.cityId, isNull);
    expect(find.text('Bucharest'), findsNothing);
    await tester.tap(find.byType(CityPicker));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'sof');
    await tester.pumpAndSettle();
    expect(find.text('Sofia'), findsOneWidget); // Bulgaria's list now
    await tester.tapAt(const Offset(10, 10)); // dismiss: no change
    await tester.pumpAndSettle();
    expect(host.log, ['1159151263']);

    await tester.tap(find.text('no country'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your country first'), findsOneWidget);
    await tester.tap(find.byType(CityPicker));
    await tester.pumpAndSettle();
    expect(find.text('Search your city'), findsNothing); // did not open
  });
}
