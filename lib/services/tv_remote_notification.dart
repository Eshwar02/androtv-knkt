import 'dart:io';

import 'package:flutter/services.dart';

class TvRemoteNotification {
  static const _channel = MethodChannel('tvremote/notifications');

  static void setActionHandler(Future<void> Function(String action) handler) {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'remoteNotificationAction' &&
          call.arguments is String) {
        await handler(call.arguments as String);
      }
    });
  }

  static Future<void> requestPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('requestPermission');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  static Future<void> start({
    required String name,
    required bool connected,
    bool? power,
    bool? muted,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('start', {
        'name': name,
        'connected': connected,
        if (power != null) 'power': power,
        if (muted != null) 'muted': muted,
      });
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  static Future<void> update({
    String? name,
    bool? connected,
    bool? power,
    bool? muted,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('update', {
        if (name != null) 'name': name,
        if (connected != null) 'connected': connected,
        'power': power,
        'muted': muted,
      });
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }
}
