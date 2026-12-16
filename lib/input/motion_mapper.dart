import '../services/google_tv_protocol.dart';

enum MotionAxis { horizontal, vertical }

/// Turns relative deltas into rate-limited D-pad key presses.
///
/// Touch gestures use [directionLock] so one swipe stays on its dominant axis.
/// Gyroscope input disables it so direction can change without lifting a touch.
class MotionMapper {
  MotionMapper({
    this.threshold = 18,
    this.cooldown = const Duration(milliseconds: 90),
    this.directionLock = true,
  });

  final double threshold;
  final Duration cooldown;
  final bool directionLock;

  double _dx = 0;
  double _dy = 0;
  MotionAxis? _axis;
  Duration? _lastEmit;

  RemoteKey? addDelta(double dx, double dy, Duration now) {
    _dx += dx;
    _dy += dy;
    if (_lastEmit != null && now - _lastEmit! < cooldown) return null;

    var horizontal = _dx.abs() >= _dy.abs();
    if (directionLock && _axis == null) {
      if (_dx.abs() < threshold && _dy.abs() < threshold) return null;
      _axis = _dx.abs() >= _dy.abs()
          ? MotionAxis.horizontal
          : MotionAxis.vertical;
    }
    if (_axis != null) horizontal = _axis == MotionAxis.horizontal;

    final RemoteKey? key;
    if (horizontal) {
      if (_dx.abs() < threshold) return null;
      key = _dx > 0 ? RemoteKey.dpadRight : RemoteKey.dpadLeft;
    } else {
      if (_dy.abs() < threshold) return null;
      key = _dy > 0 ? RemoteKey.dpadDown : RemoteKey.dpadUp;
    }

    _dx = 0;
    _dy = 0;
    _lastEmit = now;
    if (!directionLock) _axis = null;
    return key;
  }

  void endGesture() {
    _dx = 0;
    _dy = 0;
    _axis = null;
    _lastEmit = null;
  }

  void reset() => endGesture();
}

/// Turns two-finger vertical drags into PAGE_UP / PAGE_DOWN presses.
class PageMapper {
  PageMapper({
    this.threshold = 60,
    this.cooldown = const Duration(milliseconds: 180),
  });

  final double threshold;
  final Duration cooldown;

  double _accumulated = 0;
  Duration? _lastEmit;

  RemoteKey? addDelta(double dy, Duration now) {
    _accumulated += dy;
    if (_lastEmit != null && now - _lastEmit! < cooldown) return null;

    if (_accumulated >= threshold) {
      _accumulated = 0;
      _lastEmit = now;
      return RemoteKey.pageDown;
    }
    if (_accumulated <= -threshold) {
      _accumulated = 0;
      _lastEmit = now;
      return RemoteKey.pageUp;
    }
    return null;
  }

  void endGesture() {
    _accumulated = 0;
    _lastEmit = null;
  }
}
