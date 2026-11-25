import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/main.dart';
import 'package:my_app/screens/splash_screen.dart';

void main() {
  testWidgets('the app starts on the splash screen', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MyApp()));
    await tester.pump();
    expect(find.byType(SplashScreen), findsOneWidget);

    // the intro plays through to the whole tagline (done after ~5.7 s); it asks
    // Firebase who is signed in only at 6.3 s, which a widget test can't do
    for (var t = 0; t < 60; t++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('EQUIPPING EDUCATORS TO CHANGE THE WORLD'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // closed before that: its timer must end quietly
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });
}
