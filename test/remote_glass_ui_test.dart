import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/app_settings.dart';
import 'package:tvremote/screens/remote_screen.dart';
import 'package:tvremote/ui/liquid_glass.dart';

void main() {
  AppSettings settings() =>
      AppSettings(themeMode: ThemeMode.dark, highContrast: false);

  Widget app(Widget home) => MaterialApp(
        theme: ThemeData(
          brightness: Brightness.dark,
          extensions: const [LiquidGlassTheme()],
        ),
        home: home,
      );

  testWidgets('remote glass controls fit small screens without clipped text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      app(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 480),
            textScaler: TextScaler.linear(2.0),
          ),
          child: RemoteScreen(settings: settings()),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('TV Remote'), findsOneWidget);
    expect(find.text('Power'), findsOneWidget);
    expect(find.text('Vol−'), findsOneWidget);
    expect(find.text('Vol+'), findsOneWidget);
    expect(find.text('Voice'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('game and presenter glass controls render cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      app(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: RemoteScreen(settings: settings()),
        ),
      ),
    );
    await tester.pump();

    await tester.ensureVisible(find.text('Games'));
    await tester.tap(find.text('Games'));
    await tester.pump();
    expect(find.text('Sel'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Presenter'));
    await tester.tap(find.text('Presenter'));
    await tester.pump();
    expect(find.text('Prev'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('glass buttons render in high contrast mode', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: Brightness.dark,
          colorScheme: const ColorScheme.dark(
            primary: Colors.yellow,
            onPrimary: Colors.black,
            surface: Colors.black,
            onSurface: Colors.white,
            outline: Colors.white,
          ),
          extensions: const [LiquidGlassTheme(highContrast: true)],
        ),
        home: Scaffold(
          body: Center(
            child: GlassButton(
              onPressed: () {},
              tone: GlassTone.purple,
              child: const Text('Voice'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Voice'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
