import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/input/flick_detector.dart';
import 'package:tvremote/services/google_tv_protocol.dart';

void main() {
  test('detects deliberate right and left flicks with cooldown', () {
    final detector = FlickDetector();
    expect(detector.addSample(5, Duration.zero), isNull);
    expect(
      detector.addSample(5, const Duration(milliseconds: 100)),
      RemoteKey.pageDown,
    );
    expect(
      detector.addSample(-5, const Duration(milliseconds: 200)),
      isNull,
    );
    expect(
      detector.addSample(-5, const Duration(milliseconds: 800)),
      isNull,
    );
    expect(
      detector.addSample(-5, const Duration(milliseconds: 900)),
      RemoteKey.pageUp,
    );
  });

  test('ignores slow drift below activation threshold', () {
    final detector = FlickDetector();
    expect(detector.addSample(0.5, Duration.zero), isNull);
    expect(
      detector.addSample(0.5, const Duration(milliseconds: 100)),
      isNull,
    );
    expect(
      detector.addSample(0.5, const Duration(milliseconds: 200)),
      isNull,
    );
  });

  test('ignores stale samples after a pause', () {
    final detector = FlickDetector();
    expect(detector.addSample(5, Duration.zero), isNull);
    expect(
      detector.addSample(5, const Duration(seconds: 1)),
      isNull,
    );
  });
}
