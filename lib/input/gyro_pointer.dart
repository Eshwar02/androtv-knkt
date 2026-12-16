class GyroSample {
  const GyroSample(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;
}

/// Converts gyroscope angular velocity into relative pointer deltas.
///
/// Mirrors KDE Connect's MousePadActivity: X comes from rotation around Z,
/// Y from rotation around X, with a small deadzone to suppress drift.
class GyroPointer {
  static const double deadzone = 0.25;
  static const double scale = 70.0;

  static ({double dx, double dy})? delta(
    GyroSample sample, {
    double sensitivity = 1.0,
  }) {
    var dx = -sample.z * scale * sensitivity;
    var dy = -sample.x * scale * sensitivity;
    if (dx.abs() < deadzone) dx = 0;
    if (dy.abs() < deadzone) dy = 0;
    if (dx == 0 && dy == 0) return null;
    return (dx: dx, dy: dy);
  }
}
