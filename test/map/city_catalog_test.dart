import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/services/city_catalog.dart';

void main() {
  final catalog = decodeCityCatalog(File('assets/map/cities.json').readAsStringSync());

  test('cities are listed alphabetically, accents ignored', () {
    final names = catalog.citiesOf('RO').map((c) => foldForSearch(c.name)).toList();
    expect(names, [...names]..sort());
    expect(catalog.citiesOf('RO').length, 25);
  });

  test('find by id, only within the right country', () {
    expect(catalog.find('RO', '1159151263')?.name, 'Bucharest');
    expect(catalog.find('BG', '1159151263'), isNull);
    expect(catalog.find('RO', null), isNull);
    expect(catalog.citiesOf(null), isEmpty);
    expect(catalog.citiesOf('ZZ'), isEmpty);
  });

  test('search folding', () {
    expect(foldForSearch('Iași'), 'iasi');
    expect(foldForSearch('Kraków'), 'krakow');
    expect(foldForSearch('Timișoara'), 'timisoara');
    expect(foldForSearch('Shkodër'), 'shkoder');
  });

  test('removed (disputed-area) cities are not offered', () {
    final ua = catalog.citiesOf('UA').map((c) => c.name);
    expect(ua, isNot(contains('Donetsk')));
    final ru = catalog.citiesOf('RU').map((c) => c.name);
    expect(ru, isNot(contains('Sevastopol')));
    expect(catalog.citiesOf('CY').map((c) => c.name), contains('Nicosia'));
  });
}
