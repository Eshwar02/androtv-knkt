import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/input/gyro_pointer.dart';

void main() {
  test('ignores drift inside the deadzone', () {
    expect(
      GyroPointer.delta(const GyroSample(0.001, 0, 0.001)),
      isNull,
    );
  });

  test('converts rotation around Z and X into pointer deltas', () {
    final delta = GyroPointer.delta(const GyroSample(1, 0, 2))!;
    expect(delta.dx, -140);
    expect(delta.dy, -70);
  });

  test('scales with sensitivity', () {
    final delta = GyroPointer.delta(
      const GyroSample(1, 0, 0),
      sensitivity: 0.5,
    )!;
    expect(delta.dy, -35);
  });
}
