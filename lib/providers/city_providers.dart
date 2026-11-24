import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/city_catalog.dart';

/// The cities per country (assets/map/cities.json), loaded once per session.
final cityCatalogProvider = FutureProvider<CityCatalog>(
  (ref) => loadCityCatalog(rootBundle),
);
