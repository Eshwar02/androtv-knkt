import 'dart:async';

import 'package:flutter/services.dart';

class PickedMedia {
  const PickedMedia({
    required this.path,
    required this.name,
    required this.mimeType,
  });

  final String path;
  final String name;
  final String mimeType;
}

/// Opens Android's document picker and copies the selected media to app cache.
class CastMediaPicker {
  static const _channel = MethodChannel('tvremote/cast');

  Future<PickedMedia?> pickMedia() async {
    final result = await _channel.invokeMapMethod<String, dynamic>('pickMedia');
    if (result == null) return null;
    final path = result['path'] as String?;
    if (path == null || path.isEmpty) return null;
    return PickedMedia(
      path: path,
      name: (result['name'] as String?) ?? 'media',
      mimeType: (result['mime'] as String?) ?? 'video/mp4',
    );
  }
}
