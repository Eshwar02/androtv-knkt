import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/input/game_joystick.dart';
import 'package:tvremote/services/google_tv_protocol.dart';

void main() {
  testWidgets('maps drag direction to diagonal D-pad keys and releases', (
    tester,
  ) async {
    final events = <RemoteKey?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GameJoystick(
              size: 200,
              onDirectionChanged: events.add,
            ),
          ),
        ),
      ),
    );

    final center = tester.getCenter(find.byType(GameJoystick));
    final gesture = await tester.startGesture(center);
    await gesture.moveBy(const Offset(70, 0));
    await tester.pump();
    expect(events.last, RemoteKey.dpadRight);

    await gesture.moveBy(const Offset(-140, 70));
    await tester.pump();
    expect(events.last, RemoteKey.dpadDownLeft);

    await gesture.up();
    await tester.pump();
    expect(events.last, isNull);
  });

  testWidgets('does not emit a direction inside the center deadzone', (
    tester,
  ) async {
    final events = <RemoteKey?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GameJoystick(
              size: 200,
              onDirectionChanged: events.add,
            ),
          ),
        ),
      ),
    );

    final center = tester.getCenter(find.byType(GameJoystick));
    await tester.dragFrom(center, const Offset(12, 0));
    await tester.pump();
    expect(events, isEmpty);
  });
}
