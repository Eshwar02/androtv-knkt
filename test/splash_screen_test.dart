import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/app_settings.dart';
import 'package:tvremote/screens/splash_screen.dart';

void main() {
  AppSettings settings() =>
      AppSettings(themeMode: ThemeMode.dark, highContrast: false);

  testWidgets('renders without overflow on a small screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 480),
            textScaler: TextScaler.linear(1.5),
          ),
          child: SplashScreen(settings: settings()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Swipe up'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tap opens the remote and reduced motion skips the loop', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            disableAnimations: true,
          ),
          child: SplashScreen(settings: settings()),
        ),
      ),
    );

    expect(find.text('Swipe up or tap to open the remote'), findsOneWidget);
    await tester.tap(find.text('Tap to open remote'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('TV Remote'), findsOneWidget);
  });
}
