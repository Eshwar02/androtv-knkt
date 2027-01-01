import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tvremote/app_settings.dart';
import 'package:tvremote/models/tv_device.dart';
import 'package:tvremote/screens/remote_screen.dart';
import 'package:tvremote/services/google_tv_protocol.dart';
import 'package:tvremote/services/google_tv_remote_client.dart';
import 'package:tvremote/services/tv_discovery.dart';
import 'package:tvremote/ui/liquid_glass.dart';

class _FakeDiscovery extends TvDiscovery {
  _FakeDiscovery(this.devices);

  final List<TvDevice> devices;
  int scanCalls = 0;

  @override
  Future<List<TvDevice>> discover({
    Duration scanDuration = const Duration(seconds: 4),
  }) async {
    scanCalls++;
    return devices;
  }
}

class _FakeRemote extends GoogleTvRemoteClient {
  _FakeRemote({this.paired = true, this.connectionError});

  final bool paired;
  final SocketException? connectionError;
  int connectCalls = 0;
  bool connected = false;
  final renamed = <String>[];

  @override
  Stream<IncomingTvMessage> get incomingMessages =>
      const Stream<IncomingTvMessage>.empty();

  @override
  Stream<RemoteConnectionState> get connectionStream =>
      const Stream<RemoteConnectionState>.empty();

  @override
  bool get isConnected => connected;

  @override
  RemoteConnectionState get connectionState => connected
      ? RemoteConnectionState.connected
      : RemoteConnectionState.disconnected;

  @override
  Future<bool> isPaired(String host) async => paired;

  @override
  Future<void> connect(TvDevice device) async {
    connectCalls++;
    if (connectionError case final error?) throw error;
    if (!paired) throw const PairingRequiredException();
    connected = true;
  }

  @override
  void renameDevice(String name) {
    renamed.add(name);
  }

  @override
  Future<void> send(
    RemoteKey key, {
    RemoteDirection direction = GoogleTvProtocol.shortPress,
  }) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  AppSettings settings() =>
      AppSettings(themeMode: ThemeMode.dark, highContrast: false);

  Widget app(Widget home, {Brightness brightness = Brightness.dark}) =>
      MaterialApp(
        theme: ThemeData(
          brightness: brightness,
          extensions: const [LiquidGlassTheme()],
        ),
        home: home,
      );

  testWidgets('remote soft controls fit small screens without clipped text', (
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

    expect(find.text('Taprol'), findsOneWidget);
    expect(find.text('Phone keyboard'), findsNothing);
    expect(find.byKey(const Key('remote-voice')), findsOneWidget);
    expect(find.byKey(const Key('remote-power')), findsOneWidget);
    expect(find.byKey(const Key('vol-up')), findsOneWidget);
    expect(find.byKey(const Key('vol-down')), findsOneWidget);
    expect(find.byKey(const Key('dpad-up')), findsOneWidget);
    expect(find.byKey(const Key('dpad-ok')), findsOneWidget);
    expect(find.textContaining('Type on TV'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('remote controls render in both light and dark themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        app(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(1.3),
            ),
            child: RemoteScreen(settings: settings()),
          ),
          brightness: brightness,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Taprol'), findsOneWidget);
      expect(find.byKey(const Key('remote-power')), findsOneWidget);
      expect(find.byKey(const Key('remote-voice')), findsOneWidget);
      final dock = find.byKey(const Key('remote-dock'));
      expect(
          tester.getSize(dock).height, brightness == Brightness.dark ? 76 : 56);
      expect(tester.getBottomLeft(dock).dy, greaterThan(620));
      expect(find.byKey(const Key('dpad-ok')).hitTestable(), findsOneWidget);
      expect(find.text('Control'), findsNothing);
      await tester.tap(find.text('Apps'));
      await tester.pumpAndSettle();
      expect(find.text('Netflix').hitTestable(), findsOneWidget);
      expect(find.text('Remote').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Remote'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dpad-ok')).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('remote button taps show connection guidance without throwing', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        MediaQuery(
          data: const MediaQueryData(size: Size(400, 700)),
          child: RemoteScreen(settings: settings()),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('remote-power')));
    await tester.pump();
    expect(
      find.text('Find and pair with a TV before using the remote.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('presenter controls render cleanly', (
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

    expect(find.text('Games'), findsNothing);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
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

  testWidgets('background is pure black or pure white without a gradient', (
    tester,
  ) async {
    for (final (brightness, expected) in [
      (Brightness.dark, Colors.black),
      (Brightness.light, Colors.white),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: brightness,
            extensions: const [LiquidGlassTheme()],
          ),
          home: const LiquidGlassBackground(child: SizedBox.expand()),
        ),
      );
      await tester.pumpAndSettle();
      final colored = find.descendant(
        of: find.byType(LiquidGlassBackground),
        matching: find.byType(ColoredBox),
      );
      expect(tester.widget<ColoredBox>(colored.first).color, expected);
      expect(
        find.descendant(
          of: find.byType(LiquidGlassBackground),
          matching: find.byType(DecoratedBox),
        ),
        findsNothing,
      );
    }
  });

  testWidgets('launch auto-discovers and connects to an already-paired TV', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final discovery = _FakeDiscovery(const [
      TvDevice(
        name: 'moto',
        host: '192.168.1.20',
        port: 6467,
        serviceName: 'moto',
      ),
    ]);
    final remote = _FakeRemote();
    await tester.pumpWidget(
      app(
        MediaQuery(
          data: const MediaQueryData(size: Size(400, 700)),
          child: RemoteScreen(
            settings: settings(),
            discovery: discovery,
            remote: remote,
            autoDiscover: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(discovery.scanCalls, 1);
    expect(remote.connectCalls, 1);
    expect(find.text('moto'), findsOneWidget);
    expect(remote.isConnected, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('never-paired TVs are listed instead of auto-connected', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final discovery = _FakeDiscovery(const [
      TvDevice(
        name: 'moto',
        host: '192.168.1.20',
        port: 6467,
        serviceName: 'moto',
      ),
    ]);
    final remote = _FakeRemote(paired: false);
    await tester.pumpWidget(
      app(
        MediaQuery(
          data: const MediaQueryData(size: Size(400, 700)),
          child: RemoteScreen(
            settings: settings(),
            discovery: discovery,
            remote: remote,
            autoDiscover: true,
          ),
        ),
      ),
    );
    // The scan spinner keeps animating behind the chooser, so pump fixed
    // frames instead of waiting for all animations to settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 500));

    expect(remote.connectCalls, 0);
    expect(find.text('Choose a TV'), findsOneWidget);
    expect(find.text('moto'), findsOneWidget);
    expect(find.text('192.168.1.20'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unreachable TV shows short Wi-Fi guidance', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final discovery = _FakeDiscovery(const [
      TvDevice(name: 'moto', host: '192.0.2.4', port: 6466),
    ]);
    final remote = _FakeRemote(
      connectionError: const SocketException('No route to host', port: 55956),
    );
    await tester.pumpWidget(app(RemoteScreen(
      settings: settings(),
      discovery: discovery,
      remote: remote,
      autoDiscover: true,
    )));
    await tester.pumpAndSettle();

    expect(find.text('TV unreachable. Check Wi-Fi.'), findsOneWidget);
    expect(find.textContaining('SocketException'), findsNothing);
    expect(find.textContaining('55956'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('rename dialog saves a new name and disposes cleanly', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final discovery = _FakeDiscovery(const [
      TvDevice(
        name: 'moto',
        host: '192.168.1.20',
        port: 6467,
        serviceName: 'moto',
      ),
    ]);
    final remote = _FakeRemote();
    await tester.pumpWidget(
      app(
        MediaQuery(
          data: const MediaQueryData(size: Size(400, 700)),
          child: RemoteScreen(
            settings: settings(),
            discovery: discovery,
            remote: remote,
            autoDiscover: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename TV'));
    await tester.pumpAndSettle();
    expect(find.text('Rename TV'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Living room');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Living room'), findsOneWidget);
    expect(remote.renamed, ['Living room']);
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
