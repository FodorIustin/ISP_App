import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/services/push_service.dart';

void main() {
  test('tapping a notification opens the right screen', () {
    expect(PushService.routeFor({'type': 'new_request', 'uid': 'u1'}), '/admin/requests');
    expect(PushService.routeFor({'type': 'approved'}), '/home');
    expect(PushService.routeFor({'type': 'something-new'}), isNull, reason: 'unknown: stay');
    expect(PushService.routeFor({}), isNull);
  });

  test('signing out with no registered phone touches nothing', () async {
    await PushService.instance.forgetThisDevice(); // no Firebase in this test: must not throw
  });
}
