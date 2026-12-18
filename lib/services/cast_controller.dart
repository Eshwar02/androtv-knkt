import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'cast_client.dart';
import 'cast_media_server.dart';

/// Keeps the Cast connection and local media server alive while the app is open.
class CastController extends ChangeNotifier {
  CastController({CastClient? client}) : _client = client ?? CastClient() {
    _statusSubscription = _client.statusStream.listen((status) {
      if (status.error != null) _lastError = status.error;
      notifyListeners();
    });
  }

  final CastClient _client;
  final CastMediaServer _server = CastMediaServer();
  StreamSubscription<CastStatus>? _statusSubscription;
  String? _targetKey;
  String? _localMediaName;
  String? _lastError;
  bool _busy = false;

  CastStatus get status => _client.status;
  bool get isConnected => _client.isConnected;
  bool get busy => _busy;
  String? get lastError => _lastError;
  bool get isServingLocalFile => _server.isRunning;
  String? get localMediaName => _localMediaName;
  String? get targetKey => _targetKey;
  bool get hasCastSession =>
      _client.isConnected || _server.isRunning || status.hasMedia;

  String? get activeHost => _client.isConnected ? _client.host : null;

  Future<void> _ensureConnected(String host, int port) async {
    final key = '$host:$port';
    if (_targetKey != key) {
      await _server.stop();
      _localMediaName = null;
      await _client.disconnect();
      _targetKey = key;
    }
    if (!_client.isConnected) {
      await _client.connect(host, port: port);
    }
  }

  Future<void> castUrl({
    required String host,
    int port = CastClient.defaultPort,
    required String url,
    String? title,
    String? contentType,
  }) async {
    if (url.trim().isEmpty) throw const CastException('Enter a media URL.');
    await _runBusy(() async {
      await _ensureConnected(host, port);
      await _server.stop();
      _localMediaName = null;
      await _client.loadMedia(
        url: url.trim(),
        contentType: contentType ?? inferMediaContentType(url.trim()),
        title: title ?? _titleFromUrl(url.trim()),
      );
    });
  }

  Future<void> castLocalFile({
    required String host,
    int port = CastClient.defaultPort,
    required File file,
    required String name,
    required String mimeType,
  }) async {
    await _runBusy(() async {
      await _ensureConnected(host, port);
      final localHost = await localAddressForHost(host);
      final effectiveMime = mimeType.trim().isEmpty ||
              mimeType == 'application/octet-stream' ||
              !mimeType.contains('/')
          ? inferMediaContentType(name)
          : mimeType;
      final url = await _server.serve(
        file: file,
        name: name,
        contentType: effectiveMime,
        host: localHost,
      );
      _localMediaName = name;
      try {
        await _client.loadMedia(
          url: url,
          contentType: effectiveMime,
          title: name,
        );
      } catch (error) {
        await _server.stop();
        _localMediaName = null;
        rethrow;
      }
    });
  }

  Future<void> togglePlayback() async {
    await _runBusy(_client.togglePlayback);
  }

  Future<void> seek(Duration position) async {
    await _runBusy(() => _client.seek(position));
  }

  Future<void> seekBy(Duration offset) async {
    final current = _client.status;
    if (!current.hasMedia) {
      throw const CastException('Nothing is playing on the TV.');
    }
    var target = current.currentTime + offset;
    if (target < Duration.zero) target = Duration.zero;
    if (current.duration > Duration.zero && target > current.duration) {
      target = current.duration;
    }
    await seek(target);
  }

  Future<void> stopPlayback() async {
    await _runBusy(_client.stopMedia);
  }

  Future<void> setVolume(double level, {bool? muted}) async {
    try {
      await _client.setVolume(level, muted: muted);
    } catch (error) {
      _lastError = '$error';
      notifyListeners();
      rethrow;
    }
  }

  Future<void> toggleMute() async {
    try {
      await _client.toggleMute();
    } catch (error) {
      _lastError = '$error';
      notifyListeners();
      rethrow;
    }
  }

  Future<void> stopCasting() async {
    await _runBusy(() async {
      try {
        await _client.stopCasting();
      } finally {
        await _server.stop();
        _localMediaName = null;
        _targetKey = null;
      }
    });
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      await action();
    } catch (error) {
      _lastError = '$error';
      rethrow;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  static String _titleFromUrl(String url) {
    try {
      final uri = Uri.parse(url);
      if (uri.pathSegments.isNotEmpty) return uri.pathSegments.last;
    } catch (_) {
      // Fall back to the raw URL below.
    }
    return url;
  }

  @override
  void dispose() {
    unawaited(_statusSubscription?.cancel());
    unawaited(_server.stop());
    unawaited(_client.dispose());
    super.dispose();
  }
}
