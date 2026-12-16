import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/input/motion_mapper.dart';
import 'package:tvremote/services/google_tv_protocol.dart';

void main() {
  test('emits a D-pad key once the threshold is crossed', () {
    final mapper = MotionMapper();
    expect(mapper.addDelta(10, 2, Duration.zero), isNull);
    expect(
      mapper.addDelta(10, 0, const Duration(milliseconds: 10)),
      RemoteKey.dpadRight,
    );
  });

  test('locks direction until the gesture ends', () {
    final mapper = MotionMapper();
    expect(mapper.addDelta(30, 0, Duration.zero), RemoteKey.dpadRight);
    expect(
      mapper.addDelta(0, 100, const Duration(milliseconds: 100)),
      isNull,
    );
    mapper.endGesture();
    expect(
      mapper.addDelta(0, 30, const Duration(milliseconds: 110)),
      RemoteKey.dpadDown,
    );
  });

  test('cooldown prevents key spam but keeps accumulated motion', () {
    final mapper = MotionMapper();
    expect(mapper.addDelta(30, 0, Duration.zero), RemoteKey.dpadRight);
    expect(
      mapper.addDelta(30, 0, const Duration(milliseconds: 20)),
      isNull,
    );
    expect(
      mapper.addDelta(0, 0, const Duration(milliseconds: 100)),
      RemoteKey.dpadRight,
    );
  });

  test('two-finger scroll maps to page keys', () {
    final mapper = PageMapper();
    expect(mapper.addDelta(40, Duration.zero), isNull);
    expect(
      mapper.addDelta(30, const Duration(milliseconds: 10)),
      RemoteKey.pageDown,
    );
    expect(
      mapper.addDelta(-70, const Duration(milliseconds: 200)),
      RemoteKey.pageUp,
    );
  });
}
