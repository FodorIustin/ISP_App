import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/country_facts.dart';

void main() {
  final facts = CountryFacts.decode(File('assets/map/facts.json').readAsStringSync());

  test('facts.json: a capital and a population for the countries, from Natural Earth', () {
    expect(facts.length, greaterThan(200));
    expect(facts['RO']!.capitals, ['Bucharest']);
    expect(facts['RO']!.population, greaterThan(15000000));
    expect(facts['RO']!.year, 2019);
    // several capitals, largest first; English names; one space
    expect(facts['ZA']!.capitals, ['Cape Town', 'Pretoria', 'Bloemfontein']);
    expect(facts['DK']!.capitals, ['Copenhagen']);
    expect(facts['US']!.capitals, ['Washington, D.C.']);
    // official capitals where Natural Earth flags the seat of government
    expect(facts['TZ']!.capitals, ['Dodoma']);
    // contested: no capital, only the population
    for (final code in ['IL', 'PS']) {
      expect(facts[code]!.capitals, isEmpty, reason: code);
      expect(facts[code]!.population, isNotNull, reason: code);
    }
  });

  test('the "Did you know?" sentence', () {
    expect(facts['RO']!.sentence(),
        'Its capital is Bucharest, and about 19.4 million people live there (2019 estimate).');
    expect(facts['BO']!.sentence(), startsWith('It has 2 capitals: La Paz and Sucre, and about '));
    expect(const CountryFacts(population: 56225, year: 2019).sentence(),
        'About 56,200 people live there (2019 estimate).');
    expect(const CountryFacts(capitals: ['Nuuk']).sentence(), 'Its capital is Nuuk.');
    expect(const CountryFacts().sentence(), isNull);
    expect(const CountryFacts(population: 1412000000).sentence(), startsWith('About 1.4 billion'));
    expect(const CountryFacts(population: 2000000).sentence(), startsWith('About 2 million'));
    expect(const CountryFacts(population: 812).sentence(), startsWith('About 812 people'));
  });
}
