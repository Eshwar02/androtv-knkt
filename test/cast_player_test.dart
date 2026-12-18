import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/screens/cast_player_screen.dart';
import 'package:tvremote/services/cast_client.dart';
import 'package:tvremote/services/cast_controller.dart';
import 'package:tvremote/services/google_tv_protocol.dart';
import 'package:tvremote/services/google_tv_remote_client.dart';
import 'package:tvremote/ui/liquid_glass.dart';

class _FakeCastClient extends CastClient {
  _FakeCastClient(this._status);

  CastStatus _status;
  final _statuses = StreamController<CastStatus>.broadcast();
  final calls = <String>[];

  @override
  CastStatus get status => _status;

  @override
  Stream<CastStatus> get statusStream => _statuses.stream;

  @override
  bool get isConnected => true;

  void _emit() {
    if (!_statuses.isClosed) _statuses.add(_status);
  }

  @override
  Future<void> togglePlayback() async {
    calls.add('toggle');
    final next = _status.playbackState == CastPlaybackState.playing
        ? CastPlaybackState.paused
        : CastPlaybackState.playing;
    _status = _status.copyWith(playbackState: next);
    _emit();
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inSeconds}');
    _status = _status.copyWith(currentTime: position);
    _emit();
  }

  @override
  Future<void> stopMedia() async {
    calls.add('stopMedia');
    _status = _status.copyWith(
      clearMedia: true,
      playbackState: CastPlaybackState.idle,
    );
    _emit();
  }

  @override
  Future<void> setVolume(double level, {bool? muted}) async {
    calls.add('volume:${level.toStringAsFixed(1)}:${muted ?? ''}');
    _status = _status.copyWith(volume: level, muted: muted);
    _emit();
  }

  @override
  Future<void> toggleMute() async {
    calls.add('mute');
    _status = _status.copyWith(muted: !_status.muted);
    _emit();
  }

  @override
  Future<void> stopCasting() async {
    calls.add('stopCasting');
    _status = const CastStatus();
    _emit();
  }

  @override
  Future<void> dispose() async {
    if (!_statuses.isClosed) await _statuses.close();
  }
}

class _FakeRemote extends GoogleTvRemoteClient {
  final keys = <RemoteKey>[];

  @override
  Future<void> send(
    RemoteKey key, {
    RemoteDirection direction = GoogleTvProtocol.shortPress,
  }) async {
    keys.add(key);
  }
}

CastStatus playingStatus() => const CastStatus(
      connected: true,
      transportId: 'transport-1',
      mediaSessionId: 7,
      title: 'Demo movie',
      contentType: 'video/mp4',
      playbackState: CastPlaybackState.playing,
      currentTime: Duration(seconds: 30),
      duration: Duration(minutes: 2),
      volume: 0.5,
    );

Widget wrap(Widget child, {Brightness brightness = Brightness.dark}) =>
    MaterialApp(
      theme: ThemeData(
        brightness: brightness,
        extensions: const [LiquidGlassTheme()],
      ),
      home: MediaQuery(
        data: const MediaQueryData(size: Size(430, 900)),
        child: child,
      ),
    );

void main() {
  testWidgets('full-screen cast controls drive media and TV actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = _FakeCastClient(playingStatus());
    final controller = CastController(client: client);
    final remote = _FakeRemote();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      wrap(
        CastPlayerScreen(
          controller: controller,
          remote: remote,
          targetName: 'Living room',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Demo movie'), findsOneWidget);
    expect(find.text('Playing on Living room'), findsOneWidget);
    expect(find.text('Playing'), findsOneWidget);

    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    expect(client.calls, contains('toggle'));
    expect(find.text('Paused'), findsOneWidget);

    await tester.tap(find.byTooltip('Forward 10 seconds'));
    await tester.pump();
    expect(client.calls, contains('seek:40'));

    await tester.tap(find.byTooltip('Back 10 seconds'));
    await tester.pump();
    expect(client.calls, contains('seek:30'));

    await tester.tap(find.byTooltip('Volume up'));
    await tester.pump();
    expect(client.calls, contains('volume:0.6:false'));

    await tester.tap(find.byTooltip('Mute'));
    await tester.pump();
    expect(client.calls, contains('mute'));

    await tester.tap(find.byTooltip('Stop playback'));
    await tester.pump();
    expect(client.calls, contains('stopMedia'));

    await tester.tap(find.byTooltip('Open TV settings'));
    await tester.pump();
    expect(remote.keys, contains(RemoteKey.settings));

    await tester.tap(find.byTooltip('Go to TV home screen'));
    await tester.pump();
    expect(remote.keys, contains(RemoteKey.home));

    await tester.tap(find.byTooltip('Stop casting and exit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(client.calls, contains('stopCasting'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('full-screen cast controller fits small screens in both themes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final brightness in Brightness.values) {
      final client = _FakeCastClient(
        playingStatus().copyWith(
          title:
              'A very long media title that should stay neatly inside the card',
        ),
      );
      final controller = CastController(client: client);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: brightness,
            extensions: const [LiquidGlassTheme()],
          ),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 480),
              textScaler: TextScaler.linear(1.7),
            ),
            child: CastPlayerScreen(
              controller: controller,
              remote: _FakeRemote(),
              targetName: 'A very long TV name in the bedroom',
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Cast controls'), findsOneWidget);
      expect(find.text('Exit'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      controller.dispose();
    }
  });
}
