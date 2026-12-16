import 'dart:io';

import 'package:flutter/services.dart';

import 'gyro_pointer.dart';

export 'gyro_pointer.dart' show GyroSample;

class SensorInput {
  static const _methods = MethodChannel('tvremote/sensors');
  static const _gyroEvents = EventChannel('tvremote/gyroscope');

  Future<bool> hasGyroscope() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _methods.invokeMethod<bool>('hasGyroscope') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Stream<GyroSample> gyroscope() {
    return _gyroEvents.receiveBroadcastStream().map((event) {
      final values = Map<String, dynamic>.from(event as Map);
      return GyroSample(
        (values['x'] as num).toDouble(),
        (values['y'] as num).toDouble(),
        (values['z'] as num).toDouble(),
      );
    });
  }
}
