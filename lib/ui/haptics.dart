import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Light tactile feedback for remote keys and navigation.
class Haptics {
  const Haptics._();

  static const _system = MethodChannel('tvremote/system');

  static void tap() => unawaited(_tap());

  static Future<void> _tap() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _system.invokeMethod<void>('tapHaptic');
        return;
      } on MissingPluginException {
        // A hot reload cannot install the native channel.
      } on PlatformException {
        // Use Flutter's system feedback if the native pulse is unavailable.
      }
    }
    try {
      await HapticFeedback.lightImpact();
    } on MissingPluginException {
      // Other platforms may not provide haptics.
    } on PlatformException {
      // Feedback must not interrupt the button action.
    }
  }
}
