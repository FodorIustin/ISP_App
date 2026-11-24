import 'dart:convert';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show AssetBundle;

import '../models/map_geometry.dart';

/// The cities a teacher can choose, per country (assets/map/cities.json, made by
/// scripts/map/build_map_data.js). Only `cityId` is stored on the user; names and
/// positions always come from here.
///
/// Separate from the map geometry on purpose: registration and profile edit
/// need only this small file (~185 KB), not the country shapes.
class CityCatalog {
  CityCatalog(Map<String, List<MapCity>> byCountry)
      : _byCountry = {
          for (final e in byCountry.entries)
            e.key: List.unmodifiable(
                [...e.value]..sort((a, b) => foldForSearch(a.name).compareTo(foldForSearch(b.name)))),
        };

  final Map<String, List<MapCity>> _byCountry;

  /// Cities of [countryCode], alphabetical. Empty for unknown codes.
  List<MapCity> citiesOf(String? countryCode) =>
      countryCode == null ? const [] : _byCountry[countryCode] ?? const [];

  MapCity? find(String? countryCode, String? cityId) {
    if (cityId == null) return null;
    for (final c in citiesOf(countryCode)) {
      if (c.id == cityId) return c;
    }
    return null;
  }
}

Future<CityCatalog> loadCityCatalog(AssetBundle bundle) async {
  final src = await bundle.loadString('assets/map/cities.json', cache: false);
  return CityCatalog(await compute(_parse, src));
}

/// Same without the background isolate (tests).
CityCatalog decodeCityCatalog(String src) => CityCatalog(_parse(src));

Map<String, List<MapCity>> _parse(String src) {
  final json = jsonDecode(src) as Map<String, dynamic>;
  return {
    for (final e in (json['cities'] as Map<String, dynamic>).entries)
      e.key: [
        for (final c in (e.value as List).cast<Map<String, dynamic>>())
          MapCity(
            id: c['id'] as String,
            name: c['name'] as String,
            region: c['region'] as String?,
            position: Offset((c['x'] as num).toDouble(), (c['y'] as num).toDouble()),
          ),
      ],
  };
}

const _folds = {
  'ă': 'a', 'â': 'a', 'á': 'a', 'à': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ą': 'a',
  'ç': 'c', 'č': 'c', 'ć': 'c', 'ď': 'd', 'đ': 'd',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'ę': 'e', 'ě': 'e',
  'ğ': 'g', 'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ı': 'i',
  'ł': 'l', 'ľ': 'l', 'ń': 'n', 'ñ': 'n', 'ň': 'n',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ő': 'o', 'ø': 'o',
  'ř': 'r', 'ș': 's', 'ş': 's', 'ś': 's', 'š': 's', 'ß': 'ss',
  'ț': 't', 'ţ': 't', 'ť': 't',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ů': 'u', 'ű': 'u',
  'ý': 'y', 'ÿ': 'y', 'ž': 'z', 'ź': 'z', 'ż': 'z',
};

/// Lower case without accents, so "iasi" finds "Iași" and "krakow" finds "Kraków".
String foldForSearch(String s) {
  final lower = s.toLowerCase();
  final out = StringBuffer();
  for (final ch in lower.split('')) {
    out.write(_folds[ch] ?? ch);
  }
  return out.toString();
}
