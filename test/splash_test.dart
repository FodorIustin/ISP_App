import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:my_app/screens/splash_screen.dart';

void main() {
  Future<void> pump(WidgetTester tester, Future<String> Function() findRoute,
      {Future<void> Function()? signOut}) async {
    final router = GoRouter(initialLocation: '/splash', routes: [
      GoRoute(
        path: '/splash',
        builder: (_, _) => SplashScreen(findRoute: findRoute, signOut: signOut ?? () async {}),
      ),
      for (final p in ['/home', '/language'])
        GoRoute(path: p, builder: (_, _) => Text('at $p', textDirection: TextDirection.ltr)),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    for (var t = 0; t < 70; t++) {
      await tester.pump(const Duration(milliseconds: 100)); // the intro
    }
  }

  Future<void> frames(WidgetTester tester) async {
    for (var t = 0; t < 10; t++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('an error shows a message; Try again goes on', (tester) async {
    var calls = 0;
    await pump(tester, () async => ++calls == 1 ? throw Exception('denied') : '/home');
    expect(find.textContaining("couldn't load"), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await frames(tester);
    expect(find.text('at /home'), findsOneWidget);
  });

  testWidgets('no answer: the message after 15 seconds', (tester) async {
    await pump(tester, () => Completer<String>().future);
    expect(find.text('Try again'), findsNothing);
    await tester.pump(const Duration(seconds: 15));
    await frames(tester);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('Sign in again works even if signing out fails', (tester) async {
    await pump(tester, () async => throw Exception('denied'),
        signOut: () async => throw Exception('no network'));
    await tester.tap(find.text('Sign in again'));
    await frames(tester);
    expect(find.text('at /language'), findsOneWidget);
  });
}
