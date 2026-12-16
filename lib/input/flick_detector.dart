import '../services/google_tv_protocol.dart';

/// Detects deliberate left/right gyroscope flicks and turns them into
/// previous/next slide keys. Slow rotation and drift are ignored.
class FlickDetector {
  FlickDetector({
    this.threshold = 0.45,
    this.activation = 1.2,
    this.cooldown = const Duration(milliseconds: 700),
  });

  final double threshold;
  final double activation;
  final Duration cooldown;

  double _angle = 0;
  Duration? _lastSample;
  Duration? _lastEmit;

  RemoteKey? addSample(double angularVelocityZ, Duration now) {
    final last = _lastSample;
    _lastSample = now;
    if (last == null) return null;
    if (_lastEmit != null && now - _lastEmit! < cooldown) {
      _angle = 0;
      return null;
    }
    final dt = (now - last).inMicroseconds / 1000000;
    if (dt <= 0 || dt > 0.1) {
      _angle = 0;
      return null;
    }
    if (angularVelocityZ.abs() < activation) {
      _angle *= 0.8;
      if (_angle.abs() < 0.02) _angle = 0;
      return null;
    }
    _angle += angularVelocityZ * dt;
    if (_angle >= threshold) {
      _angle = 0;
      _lastEmit = now;
      return RemoteKey.pageDown;
    }
    if (_angle <= -threshold) {
      _angle = 0;
      _lastEmit = now;
      return RemoteKey.pageUp;
    }
    return null;
  }

  void reset() {
    _angle = 0;
    _lastSample = null;
    _lastEmit = null;
  }
}
