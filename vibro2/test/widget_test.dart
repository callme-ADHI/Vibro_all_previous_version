import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vibro2/main.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    // Build the app and trigger a frame.
    await tester.pumpWidget(const Vibro2App());

    // Verify that the splash screen or home screen loads.
    expect(find.byType(MaterialApp), findsOneWidget);

    // Optionally check for a widget that should exist on startup
    // For example, SplashScreen text/logo.
    expect(find.text('Vibro'), findsWidgets);
  });
}
