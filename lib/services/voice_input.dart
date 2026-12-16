import 'dart:io';

import 'package:flutter/services.dart';

class VoiceInput {
  static const _methods = MethodChannel('tvremote/audio');
  static const _events = EventChannel('tvremote/voice');

  Future<bool> hasMicrophone() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _methods.invokeMethod<bool>('hasMicrophone') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _methods.invokeMethod<bool>('requestMicPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> startCapture() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _methods.invokeMethod<bool>('startCapture') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stopCapture() async {
    if (!Platform.isAndroid) return;
    try {
      await _methods.invokeMethod<void>('stopCapture');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Stream<Uint8List> pcmChunks() {
    return _events.receiveBroadcastStream().map((event) {
      if (event is Uint8List) return event;
      if (event is List<int>) return Uint8List.fromList(event);
      return Uint8List(0);
    });
  }
}
