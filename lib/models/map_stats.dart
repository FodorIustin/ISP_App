/// What the map is allowed to show about one country: the *public* aggregate,
/// already filtered by the server (Phase 5: Cloud Function → mapStats/{code}).
/// The app never filters or hides anything itself; it shows what it receives.
///
/// Restricted ("sensitive") countries are recognisable only by what is missing:
/// no [online], no [cities]. The public data never says a country is sensitive,
/// because that list itself may be sensitive.
class CountryStats {
  const CountryStats({
    required this.code,
    this.teachers,
    this.fewerThan3 = false,
    this.online,
    this.cities,
    this.otherCities = 0,
  }) : assert(teachers != null || fewerThan3);

  final String code;

  /// Total teachers; null when the server only says "fewer than 3".
  final int? teachers;
  final bool fewerThan3;

  /// Teachers online now; null for restricted countries.
  final int? online;

  /// cityId → teachers, only cities at or above the threshold; null for
  /// restricted countries.
  final Map<String, int>? cities;

  /// Teachers in smaller cities (or no city given), folded into one row.
  final int otherCities;

  bool get isRestricted => cities == null;

  /// Colour step on the map (see [activityBucket]).
  int get bucket => fewerThan3 ? 1 : activityBucket(teachers ?? 0);
}

/// Lower bounds of the map's colour steps, in teachers per country:
/// 1–4, 5–14, 15+. Change the steps here only.
const List<int> teacherBucketLowerBounds = [1, 5, 15];

/// 0 = no teachers, then 1, 2, 3 for the steps in [teacherBucketLowerBounds].
int activityBucket(int teachers) {
  var bucket = 0;
  for (var i = 0; i < teacherBucketLowerBounds.length; i++) {
    if (teachers >= teacherBucketLowerBounds[i]) bucket = i + 1;
  }
  return bucket;
}

/// Legend text for a bucket: "0", "1–4", "5–14", "15+".
String activityBucketLabel(int bucket) {
  if (bucket == 0) return '0';
  final low = teacherBucketLowerBounds[bucket - 1];
  if (bucket == teacherBucketLowerBounds.length) return '$low+';
  return '$low–${teacherBucketLowerBounds[bucket] - 1}';
}
