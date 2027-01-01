import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/app_settings.dart';
import 'package:tvremote/models/tv_device.dart';
import 'package:tvremote/screens/splash_screen.dart';
import 'package:tvremote/services/tv_discovery.dart';

class _PendingDiscovery extends TvDiscovery {
  final result = Completer<List<TvDevice>>();
  int calls = 0;

  @override
  Future<List<TvDevice>> discover({
    Duration scanDuration = const Duration(seconds: 4),
  }) {
    calls++;
    return result.future;
  }
}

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

    expect(find.text('Get Started'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Get Started shows search until discovery completes', (
    tester,
  ) async {
    final discovery = _PendingDiscovery();
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            disableAnimations: true,
          ),
          child: SplashScreen(settings: settings(), discovery: discovery),
        ),
      ),
    );

    await tester.tap(find.text('Get Started'));
    await tester.pump();
    expect(find.text('Searching your network for smart TVs…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('TV Remote'), findsNothing);

    discovery.result.complete([]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('TV Remote'), findsOneWidget);
    expect(discovery.calls, 1);
  });
}
