import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'cast_protocol.dart';

enum CastPlaybackState { idle, buffering, playing, paused, unknown }

class CastStatus {
  const CastStatus({
    this.connected = false,
    this.transportId,
    this.mediaSessionId,
    this.title,
    this.contentId,
    this.contentType,
    this.playbackState = CastPlaybackState.idle,
    this.currentTime = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 1.0,
    this.muted = false,
    this.error,
  });

  final bool connected;
  final String? transportId;
  final int? mediaSessionId;
  final String? title;
  final String? contentId;
  final String? contentType;
  final CastPlaybackState playbackState;
  final Duration currentTime;
  final Duration duration;
  final double volume;
  final bool muted;
  final String? error;

  bool get hasMedia =>
      mediaSessionId != null && playbackState != CastPlaybackState.idle;

  CastStatus copyWith({
    bool? connected,
    String? transportId,
    bool clearTransport = false,
    int? mediaSessionId,
    bool clearMedia = false,
    String? title,
    String? contentId,
    String? contentType,
    CastPlaybackState? playbackState,
    Duration? currentTime,
    Duration? duration,
    double? volume,
    bool? muted,
    String? error,
    bool clearError = false,
  }) {
    return CastStatus(
      connected: connected ?? this.connected,
      transportId: clearTransport ? null : (transportId ?? this.transportId),
      mediaSessionId:
          clearMedia ? null : (mediaSessionId ?? this.mediaSessionId),
      title: clearMedia ? null : (title ?? this.title),
      contentId: clearMedia ? null : (contentId ?? this.contentId),
      contentType: clearMedia ? null : (contentType ?? this.contentType),
      playbackState: playbackState ??
          (clearMedia ? CastPlaybackState.idle : this.playbackState),
      currentTime:
          clearMedia ? Duration.zero : (currentTime ?? this.currentTime),
      duration: clearMedia ? Duration.zero : (duration ?? this.duration),
      volume: volume ?? this.volume,
      muted: clearMedia ? false : (muted ?? this.muted),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class CastException implements Exception {
  const CastException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Google Cast v2 client for Android TV / Google TV built-in Chromecast.
class CastClient {
  static const int defaultPort = 8009;

  final _statusController = StreamController<CastStatus>.broadcast();
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  final _random = Random.secure();

  SecureSocket? _socket;
  StreamSubscription<CastMessage>? _subscription;
  Timer? _heartbeat;
  String _sourceId = 'sender-0';
  String? _host;
  int _port = defaultPort;
  String? _receiverSessionId;
  int _requestId = 0;
  CastStatus _status = const CastStatus();

  Stream<CastStatus> get statusStream => _statusController.stream;
  CastStatus get status => _status;
  bool get isConnected => _socket != null && _status.connected;
  String? get host => _host;
  int get port => _port;

  Future<void> connect(String host, {int port = defaultPort}) async {
    if (_socket != null && _host == host && _port == port) return;
    await disconnect();

    final socket = await SecureSocket.connect(
      host,
      port,
      timeout: const Duration(seconds: 5),
      // Cast v2 devices present self-signed certificates and offer no pairing
      // step. The connection is scoped to the user's local Wi-Fi network.
      onBadCertificate: (_) => true,
    );
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {
      // Optional socket tuning.
    }

    _host = host;
    _port = port;
    _sourceId = 'sender-${_random.nextInt(1 << 30)}';
    _socket = socket;
    _status = const CastStatus(connected: true);
    _emitStatus();

    _subscription = CastProtocol.decodeFrames(socket).listen(
      _handleMessage,
      onError: (Object error) => _handleConnectionLoss(error),
      onDone: () => _handleConnectionLoss('Cast connection closed.'),
      cancelOnError: false,
    );

    _sendJson('receiver-0', CastProtocol.connectionNamespace, {
      'type': 'CONNECT',
    });

    _heartbeat = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_socket != null) {
        _sendJson('receiver-0', CastProtocol.heartbeatNamespace, {
          'type': 'PING',
        });
      }
    });

    try {
      await _request(
        'receiver-0',
        CastProtocol.receiverNamespace,
        {'type': 'GET_STATUS'},
        timeout: const Duration(seconds: 4),
      );
    } on TimeoutException {
      await disconnect();
      throw const CastException(
        'The TV did not answer Cast. Make sure Chromecast built-in is enabled.',
      );
    } catch (error) {
      await disconnect();
      throw CastException('Could not start Cast on this TV: $error');
    }
  }

  Future<void> loadMedia({
    required String url,
    required String contentType,
    String? title,
    bool autoplay = true,
    Duration startAt = Duration.zero,
  }) async {
    final transport = await _ensureMediaReceiver();
    final mediaTitle = (title == null || title.trim().isEmpty)
        ? 'Shared from phone'
        : title.trim();
    final response = await _request(
      transport,
      CastProtocol.mediaNamespace,
      {
        'type': 'LOAD',
        'autoplay': autoplay,
        'currentTime': startAt.inMilliseconds / 1000,
        'media': {
          'contentId': url,
          'contentType': contentType,
          'streamType': 'BUFFERED',
          'metadata': {
            'type': 0,
            'metadataType': 0,
            'title': mediaTitle,
          },
        },
      },
      timeout: const Duration(seconds: 12),
    );
    _throwIfCastError(response, 'The TV could not load this media');
    final statuses = response['status'];
    if (statuses is List && statuses.isEmpty) {
      throw const CastException(
        'The TV rejected this media. Try a direct MP4/WebM/MP3/AAC/image URL or file.',
      );
    }
    _emitStatus();
  }

  Future<void> play() => _mediaCommand('PLAY');

  Future<void> pause() => _mediaCommand('PAUSE');

  Future<void> togglePlayback() async {
    if (_status.playbackState == CastPlaybackState.playing) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> stopMedia() async {
    final session = _status.mediaSessionId;
    final transport = _status.transportId;
    if (session == null || transport == null || _socket == null) return;
    try {
      await _request(transport, CastProtocol.mediaNamespace, {
        'type': 'STOP',
        'mediaSessionId': session,
      });
    } catch (_) {
      // The receiver may already be idle.
    }
    _status = _status.copyWith(
      clearMedia: true,
      playbackState: CastPlaybackState.idle,
    );
    _emitStatus();
  }

  Future<void> seek(Duration position) async {
    final session = _status.mediaSessionId;
    final transport = _status.transportId;
    if (session == null || transport == null || _socket == null) {
      throw const CastException('Nothing is playing on the TV.');
    }
    final seconds = position.inMilliseconds / 1000;
    final response = await _request(transport, CastProtocol.mediaNamespace, {
      'type': 'SEEK',
      'mediaSessionId': session,
      'currentTime': seconds,
    });
    _throwIfCastError(response, 'Could not seek');
    _emitStatus();
  }

  Future<void> setVolume(double level, {bool? muted}) async {
    final clamped = level.clamp(0.0, 1.0).toDouble();
    final volume = <String, dynamic>{'level': clamped};
    if (muted != null) volume['muted'] = muted;
    final response = await _request(
      'receiver-0',
      CastProtocol.receiverNamespace,
      {
        'type': 'SET_VOLUME',
        'volume': volume,
      },
    );
    _throwIfCastError(response, 'Could not change Cast volume');
    _status = _status.copyWith(volume: clamped, muted: muted);
    _emitStatus();
  }

  Future<void> toggleMute() async {
    final nextMuted = !_status.muted;
    final level = nextMuted && _status.volume <= 0.01 ? 0.5 : _status.volume;
    await setVolume(level, muted: nextMuted);
  }

  /// Stops the media and closes the cast receiver session if one was launched.
  Future<void> stopCasting() async {
    final sessionId = _receiverSessionId;
    await stopMedia();
    if (_socket != null && sessionId != null) {
      try {
        await _request(
          'receiver-0',
          CastProtocol.receiverNamespace,
          {'type': 'STOP', 'sessionId': sessionId},
          timeout: const Duration(seconds: 2),
        );
      } catch (_) {
        // Receiver might already have stopped.
      }
    }
    await disconnect();
  }

  Future<void> disconnect() async {
    _heartbeat?.cancel();
    _heartbeat = null;
    final socket = _socket;
    if (socket != null) {
      try {
        _sendJson('receiver-0', CastProtocol.connectionNamespace, {
          'type': 'CLOSE',
        });
      } catch (_) {
        // Socket may already be closed.
      }
    }
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    _socket = null;
    if (socket != null) {
      try {
        await socket.close();
      } catch (_) {
        // Ignore close errors.
      }
    }
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(const CastException('Cast disconnected.'));
      }
    }
    _pending.clear();
    _host = null;
    _receiverSessionId = null;
    _status = const CastStatus();
    _emitStatus();
  }

  Future<void> dispose() async {
    await disconnect();
    await _statusController.close();
  }

  Future<String> _ensureMediaReceiver() async {
    if (_socket == null) throw const CastException('Not connected to Cast.');
    if (_status.transportId != null) return _status.transportId!;

    var response = await _request(
      'receiver-0',
      CastProtocol.receiverNamespace,
      {'type': 'GET_STATUS'},
    );
    _throwIfCastError(response, 'Could not read TV cast status');
    _updateReceiver(response);
    if (_status.transportId != null) {
      _connectToTransport(_status.transportId!);
      return _status.transportId!;
    }

    response = await _request(
      'receiver-0',
      CastProtocol.receiverNamespace,
      {'type': 'LAUNCH', 'appId': CastProtocol.defaultMediaReceiverAppId},
      timeout: const Duration(seconds: 8),
    );
    _throwIfCastError(response, 'Could not launch the TV media player');
    _updateReceiver(response);
    final transport = _status.transportId;
    if (transport == null) {
      throw const CastException(
        'The TV did not start its media receiver. Open an input and try again.',
      );
    }
    _connectToTransport(transport);
    return transport;
  }

  void _connectToTransport(String transport) {
    _sendJson(transport, CastProtocol.connectionNamespace, {'type': 'CONNECT'});
  }

  Future<void> _mediaCommand(String type) async {
    final session = _status.mediaSessionId;
    final transport = _status.transportId;
    if (session == null || transport == null || _socket == null) {
      throw const CastException('Nothing is playing on the TV.');
    }
    final response = await _request(transport, CastProtocol.mediaNamespace, {
      'type': type,
      'mediaSessionId': session,
    });
    _throwIfCastError(response, 'Could not $type playback');
    _emitStatus();
  }

  Future<Map<String, dynamic>> _request(
    String destination,
    String namespace,
    Map<String, dynamic> payload, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (_socket == null) throw const CastException('Not connected to Cast.');
    final id = ++_requestId;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    try {
      _sendJson(destination, namespace, {...payload, 'requestId': id});
      return await completer.future.timeout(timeout);
    } finally {
      _pending.remove(id);
    }
  }

  void _sendJson(
      String destination, String namespace, Map<String, dynamic> payload) {
    final socket = _socket;
    if (socket == null) throw const CastException('Not connected to Cast.');
    socket.add(
      CastProtocol.frame(
        CastMessage(
          sourceId: _sourceId,
          destinationId: destination,
          namespace: namespace,
          payloadUtf8: jsonEncode(payload),
        ),
      ),
    );
  }

  void _handleMessage(CastMessage message) {
    final payload = message.jsonPayload;
    if (payload == null) return;

    if (message.namespace == CastProtocol.heartbeatNamespace &&
        payload['type'] == 'PING') {
      _sendJson(message.sourceId, CastProtocol.heartbeatNamespace, {
        'type': 'PONG',
      });
      return;
    }

    if (message.namespace == CastProtocol.receiverNamespace) {
      if (payload['type'] == 'RECEIVER_STATUS') {
        _updateReceiver(payload);
      }
    } else if (message.namespace == CastProtocol.mediaNamespace) {
      if (payload['type'] == 'MEDIA_STATUS') {
        _updateMedia(payload);
      }
    }

    if (payload['type'] == 'CLOSE') {
      _handleConnectionLoss('The TV closed the Cast session.');
      return;
    }

    final requestId = payload['requestId'];
    if (requestId is int) {
      final completer = _pending.remove(requestId);
      if (completer != null && !completer.isCompleted) {
        completer.complete(payload);
      }
    }
    _throwableSetError(payload);
  }

  void _updateReceiver(Map<String, dynamic> payload) {
    final status = payload['status'];
    if (status is! Map) return;
    final map = Map<String, dynamic>.from(status);
    String? transport;
    String? sessionId;
    final applications = map['applications'];
    if (applications is List) {
      for (final app in applications) {
        if (app is! Map) continue;
        if (app['appId'] == CastProtocol.defaultMediaReceiverAppId ||
            app['displayName'] == 'Default Media Receiver') {
          sessionId = app['sessionId']?.toString() ?? sessionId;
          transport =
              (app['transportId'] ?? app['sessionId'])?.toString() ?? transport;
        }
      }
    }
    if (sessionId != null) _receiverSessionId = sessionId;
    final volume = map['volume'];
    double? level;
    bool? muted;
    if (volume is Map) {
      if (volume['level'] is num) {
        level = (volume['level'] as num).toDouble().clamp(0.0, 1.0);
      }
      if (volume['muted'] is bool) muted = volume['muted'] as bool;
    }
    _status = _status.copyWith(
      transportId: transport,
      clearTransport: transport == null,
      volume: level,
      muted: muted,
      connected: true,
    );
    _emitStatus();
  }

  void _updateMedia(Map<String, dynamic> payload) {
    final statuses = payload['status'];
    if (statuses is! List || statuses.isEmpty) {
      _status = _status.copyWith(
        clearMedia: true,
        playbackState: CastPlaybackState.idle,
      );
      _emitStatus();
      return;
    }
    final first = statuses.first;
    if (first is! Map) return;
    final status = Map<String, dynamic>.from(first);
    final media = status['media'] is Map
        ? Map<String, dynamic>.from(status['media'] as Map)
        : const <String, dynamic>{};
    final metadata = media['metadata'] is Map
        ? Map<String, dynamic>.from(media['metadata'] as Map)
        : const <String, dynamic>{};
    final session = status['mediaSessionId'];
    final state = switch ('${status['playerState']}'.toUpperCase()) {
      'PLAYING' => CastPlaybackState.playing,
      'PAUSED' => CastPlaybackState.paused,
      'BUFFERING' => CastPlaybackState.buffering,
      'IDLE' => CastPlaybackState.idle,
      _ => CastPlaybackState.unknown,
    };
    final current = status['currentTime'];
    final duration = media['duration'];
    _status = _status.copyWith(
      connected: true,
      mediaSessionId: session is num ? session.toInt() : null,
      title: (metadata['title'] ?? media['contentId'])?.toString(),
      contentId: media['contentId']?.toString(),
      contentType: media['contentType']?.toString(),
      playbackState: state,
      currentTime: Duration(
        milliseconds: current is num ? (current * 1000).round() : 0,
      ),
      duration: Duration(
        milliseconds: duration is num ? (duration * 1000).round() : 0,
      ),
    );
    _emitStatus();
  }

  void _throwIfCastError(Map<String, dynamic> payload, String fallback) {
    final type = '${payload['type'] ?? ''}';
    final reason = payload['reason']?.toString();
    if (type.contains('ERROR') ||
        type.contains('INVALID') ||
        type.contains('FAILED') ||
        reason != null) {
      throw CastException(reason == null ? fallback : '$fallback: $reason');
    }
  }

  void _throwableSetError(Map<String, dynamic> payload) {
    final type = '${payload['type'] ?? ''}';
    if (type.contains('ERROR') ||
        type.contains('INVALID') ||
        type.contains('FAILED')) {
      final reason = payload['reason']?.toString() ?? type;
      _status = _status.copyWith(error: reason);
      _emitStatus();
    }
  }

  void _handleConnectionLoss(Object error) {
    if (_socket == null) return;
    _heartbeat?.cancel();
    _heartbeat = null;
    _subscription?.cancel();
    _subscription = null;
    final socket = _socket;
    _socket = null;
    socket?.destroy();
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(CastException('Cast connection lost: $error'));
      }
    }
    _pending.clear();
    _host = null;
    _receiverSessionId = null;
    _status = CastStatus(error: error.toString());
    _emitStatus();
  }

  void _emitStatus() {
    if (!_statusController.isClosed) _statusController.add(_status);
  }
}
