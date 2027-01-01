import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/app_settings.dart';
import 'package:tvremote/main.dart';
import 'package:tvremote/models/tv_device.dart';
import 'package:tvremote/screens/cast_screen.dart';
import 'package:tvremote/screens/remote_screen.dart';
import 'package:tvremote/services/cast_controller.dart';
import 'package:tvremote/services/cast_media_picker.dart';

class _RecordingCastController extends CastController {
  ({String host, String path, String name, String mimeType})? cast;

  @override
  Future<void> castLocalFile({
    required String host,
    int port = 8009,
    required File file,
    required String name,
    required String mimeType,
  }) async {
    cast = (host: host, path: file.path, name: name, mimeType: mimeType);
  }
}

void main() {
  testWidgets('opens Cast for a cold share and a new share over another route',
      (tester) async {
    const channel = MethodChannel('tvremote/cast');
    final messenger = tester.binding.defaultBinaryMessenger;
    final shares = ValueNotifier<SharedCastMedia?>(null);
    addTearDown(shares.dispose);
    addTearDown(() {
      channel.setMethodCallHandler(null);
      messenger.setMockMethodCallHandler(channel, null);
    });

    Future<void> deliverShare(Map<String, String> payload) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('sharedMedia', payload)),
        (_) {},
      );
    }

    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'listenForSharedMedia');
      await deliverShare({
        'request': '1',
        'path': '/cache/holiday.jpg',
        'name': 'holiday.jpg',
        'mime': 'image/jpeg',
      });
      return null;
    });
    await CastMediaPicker.listenForSharedMedia((share) => shares.value = share);
    await tester.pumpWidget(TvRemoteApp(
      settings: AppSettings(themeMode: ThemeMode.light, highContrast: false),
      sharedMedia: shares,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(CastScreen), findsOneWidget);
    expect(find.text('Get Started'), findsNothing);
    expect(find.text('holiday.jpg'), findsOneWidget);
    final cast = find.descendant(
      of: find.byType(CastScreen),
      matching: find.widgetWithText(FilledButton, 'Cast'),
    );
    expect(tester.widget<FilledButton>(cast).onPressed, isNull);

    final navigator = Navigator.of(tester.element(find.byType(RemoteScreen)));
    navigator.push(PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) =>
          const Scaffold(body: Text('Another screen')),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Another screen'), findsOneWidget);

    await deliverShare({'request': '2', 'loading': 'true'});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Another screen'), findsNothing);
    expect(find.text('Opening shared media…'), findsOneWidget);
    await deliverShare({
      'request': '2',
      'path': '/cache/clip.mp4',
      'name': 'clip.mp4',
      'mime': 'video/mp4',
    });
    await tester.pump();
    expect(find.text('clip.mp4'), findsOneWidget);
    expect(find.text('holiday.jpg'), findsNothing);
  });

  testWidgets('shared file casts only after choosing a TV and tapping Cast',
      (tester) async {
    final controller = _RecordingCastController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: CastScreen(
        controller: controller,
        connectedDevice: const TvDevice(
          name: 'Living room',
          host: '192.0.2.1',
          port: 6466,
        ),
        sharedMedia: const SharedCastMedia(
          request: '1',
          media: PickedMedia(
            path: '/cache/clip.mp4',
            name: 'clip.mp4',
            mimeType: 'video/mp4',
          ),
        ),
      ),
    ));

    final cast = find.widgetWithText(FilledButton, 'Cast');
    expect(tester.widget<FilledButton>(cast).onPressed, isNull);
    await tester
        .tap(find.widgetWithText(ChoiceChip, 'Living room · connected TV'));
    await tester.pump();
    expect(controller.cast, isNull);

    await tester.tap(cast);
    await tester.pump();
    expect(controller.cast, (
      host: '192.0.2.1',
      path: '/cache/clip.mp4',
      name: 'clip.mp4',
      mimeType: 'video/mp4',
    ));
  });
}
