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

  static PickedMedia? fromPayload(Map<Object?, Object?> payload) {
    final path = payload['path'] as String?;
    if (path == null || path.isEmpty) return null;
    return PickedMedia(
      path: path,
      name: (payload['name'] as String?) ?? 'media',
      mimeType: (payload['mime'] as String?) ?? 'video/mp4',
    );
  }
}

class SharedCastMedia {
  const SharedCastMedia({required this.request, this.media, this.error});

  final String request;
  final PickedMedia? media;
  final String? error;
}

/// Opens Android's document picker and copies the selected media to app cache.
class CastMediaPicker {
  static const _channel = MethodChannel('tvremote/cast');

  Future<PickedMedia?> pickMedia() async {
    final result = await _channel.invokeMapMethod<String, dynamic>('pickMedia');
    if (result == null) return null;
    return PickedMedia.fromPayload(result);
  }

  static Future<void> listenForSharedMedia(
    void Function(SharedCastMedia) onShare,
  ) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'sharedMedia') return;
      final payload = call.arguments as Map<Object?, Object?>;
      onShare(SharedCastMedia(
        request: payload['request'] as String,
        media: PickedMedia.fromPayload(payload),
        error: payload['error'] as String?,
      ));
    });
    await _channel.invokeMethod<void>('listenForSharedMedia');
  }
}
