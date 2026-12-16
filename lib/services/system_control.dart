import 'dart:io';

import 'package:flutter/services.dart';

class SystemControl {
  static const _channel = MethodChannel('tvremote/system');

  static Future<void> setKeepScreenOn(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setKeepScreenOn', enabled);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }
}
