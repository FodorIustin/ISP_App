import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/services/map_refresh_service.dart';

void main() {
  test('a pin moves only when the country or the city changed', () {
    bool changed(String? c1, String? y1, String? c2, String? y2) => mapPlaceChanged(
        oldCountryCode: c1, oldCityId: y1, newCountryCode: c2, newCityId: y2);
    expect(changed('RO', 'buc', 'RO', 'buc'), isFalse, reason: 'only the name changed');
    expect(changed('RO', 'buc', 'RO', 'cluj'), isTrue);
    expect(changed('RO', 'buc', 'RO', null), isTrue, reason: 'city removed');
    expect(changed('RO', null, 'MD', null), isTrue);
    expect(changed(null, null, 'RO', null), isTrue, reason: 'first country');
  });

  test('sends the country left, only when there is one', () async {
    final calls = <Map<String, dynamic>>[];
    final s = MapRefreshService(call: (d) async => calls.add(d));
    await s.refresh(previousCountryCode: 'RO');
    await s.refresh();
    expect(calls, [
      {'previousCountryCode': 'RO'},
      <String, dynamic>{},
    ]);
  });

  test('never throws (too soon, offline): the hourly recount catches up', () async {
    final s = MapRefreshService(call: (_) async => throw Exception('resource-exhausted'));
    await expectLater(s.refresh(), completes);
  });
}
