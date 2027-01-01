import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/screens/apps_screen.dart';
import 'package:tvremote/screens/keyboard_screen.dart';
import 'package:tvremote/services/google_tv_remote_client.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 480),
            textScaler: TextScaler.linear(1.4),
          ),
          child: child,
        ),
      );

  testWidgets('keyboard screen fits small high-text-scale screens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      wrap(KeyboardScreen(remote: GoogleTvRemoteClient())),
    );
    await tester.pump();
    expect(find.text('Phone keyboard'), findsOneWidget);
    expect(
      find.text('Use your phone keyboard to type on the TV.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('apps screen shows suggested apps and app drawer button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(wrap(AppsScreen(remote: GoogleTvRemoteClient())));
    await tester.pump();
    expect(find.text('Apps on TV'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Play Games'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Play Games'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Open TV app drawer'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Open TV app drawer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
