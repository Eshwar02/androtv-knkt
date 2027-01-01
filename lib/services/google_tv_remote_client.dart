import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../app_brand.dart';
import '../models/tv_device.dart';
import 'google_tv_protocol.dart';
import 'google_tv_pairing_protocol.dart';
import 'google_tv_identity.dart';

class PairingRequiredException implements Exception {
  const PairingRequiredException();

  @override
  String toString() => 'This TV must be paired before it can be controlled.';
}

enum RemoteConnectionState { disconnected, connecting, connected }

class RemoteConnectionException implements Exception {
  const RemoteConnectionException(this.message);

  final String message;

  @override
  String toString() => message;
}

class GoogleTvRemoteClient {
  GoogleTvRemoteClient({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _remotePort = 6466;
  static const _pairingPort = 6467;
  static const _connectTimeout = Duration(seconds: 5);
  static const _flushTimeout = Duration(seconds: 4);
  static const _staleAfter = Duration(seconds: 20);
  // Android TV Remote v2 servers send a ping every five seconds while the
  // remote session is active. Three missed pings mean the socket is half-open
  // or no longer being serviced, so surface that promptly to auto-reconnect.
  static const _heartbeatTimeout = Duration(seconds: 16);

  final FlutterSecureStorage _storage;
  SecureSocket? _socket;
  Timer? _heartbeatWatchdog;
  StreamSubscription<Uint8List>? _framesSub;
  TvDevice? _device;
  Future<void>? _connecting;
  bool _closed = false;
  DateTime _lastInboundAt = DateTime.fromMillisecondsSinceEpoch(0);
  Object? _lastConnectionFailure;
  int _activeFeatures = GoogleTvProtocol.activeFeatures;
  Completer<void>? _configured;
  Completer<int>? _voiceBegin;
  int? _voiceSessionId;
  final BytesBuilder _voiceBuffer = BytesBuilder(copy: false);
  SecureSocket? _pairingSocket;
  StreamIterator<Uint8List>? _pairingFrames;
  TvDevice? _pairingDevice;
  String? _pairingClientCertificate;
  String? _pairingServerCertificate;
  final StreamController<IncomingTvMessage> _incomingController =
      StreamController<IncomingTvMessage>.broadcast();
  final StreamController<RemoteConnectionState> _connectionController =
      StreamController<RemoteConnectionState>.broadcast();
  RemoteConnectionState _connectionState = RemoteConnectionState.disconnected;
  String? _lastError;
  int _imeCounter = 0;
  int _imeFieldCounter = 0;

  bool get isConnected => _socket != null;
  RemoteConnectionState get connectionState => _connectionState;
  Stream<RemoteConnectionState> get connectionStream =>
      _connectionController.stream;
  String? get lastConnectionError => _lastError;
  Object? get lastConnectionFailure => _lastConnectionFailure;
  TvDevice? get device => _device;
  bool get canReconnect => _device != null && !_closed;

  /// mDNS can advertise the pairing port (6467), while the live Remote v2
  /// session listens on 6466. Prefer a custom advertised port, then 6466.
  static List<int> remotePortCandidates(int advertisedPort) {
    final ports = <int>[];
    if (advertisedPort > 0 && advertisedPort != _pairingPort) {
      ports.add(advertisedPort);
    }
    if (!ports.contains(_remotePort)) ports.add(_remotePort);
    return ports;
  }

  /// Updates the display name used for reconnect errors and stored state.
  void renameDevice(String name) {
    final device = _device;
    if (device == null) return;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _device = device.copyWith(name: trimmed);
  }

  /// Configure, ping, IME and other control messages received from the TV.
  Stream<IncomingTvMessage> get incomingMessages => _incomingController.stream;

  static String _credentialKey(String host, String field) =>
      'google_tv.${Uri.encodeComponent(host)}.$field';

  /// TVs often present a certificate whose name does not match their IP
  /// address. We already pinned the exact TV certificate during pairing, so
  /// verify that match instead of doing hostname verification.
  static bool _matchesStoredCertificate(
    X509Certificate certificate,
    String storedPem,
  ) {
    String normalize(String pem) => pem.replaceAll('\r\n', '\n').trim();
    return normalize(certificate.pem) == normalize(storedPem);
  }

  Future<({String tvCertificate, String clientCertificate, String privateKey})?>
      _readCredentials(TvDevice device) => _readCredentialsForHost(device.host);

  Future<({String tvCertificate, String clientCertificate, String privateKey})?>
      _readCredentialsForHost(String host) async {
    final tvCertificate = await _storage.read(
      key: _credentialKey(host, 'tv_certificate'),
    );
    final clientCertificate = await _storage.read(
      key: _credentialKey(host, 'client_certificate'),
    );
    final privateKey = await _storage.read(
      key: _credentialKey(host, 'client_private_key'),
    );
    if (tvCertificate == null ||
        clientCertificate == null ||
        privateKey == null) {
      return null;
    }
    return (
      tvCertificate: tvCertificate,
      clientCertificate: clientCertificate,
      privateKey: privateKey,
    );
  }

  /// Whether this phone already has complete pairing credentials for [host].
  Future<bool> isPaired(String host) async {
    return await _readCredentialsForHost(host) != null;
  }

  /// Re-keys stored credentials when DHCP moves a paired TV to a new IP.
  Future<void> adoptCredentials({
    required String fromHost,
    required String toHost,
  }) async {
    if (fromHost == toHost) return;
    final credentials = await _readCredentialsForHost(fromHost);
    if (credentials == null) return;
    final targetHasCredentials = await _readCredentialsForHost(toHost) != null;
    if (!targetHasCredentials) {
      await _storage.write(
        key: _credentialKey(toHost, 'tv_certificate'),
        value: credentials.tvCertificate,
      );
      await _storage.write(
        key: _credentialKey(toHost, 'client_certificate'),
        value: credentials.clientCertificate,
      );
      await _storage.write(
        key: _credentialKey(toHost, 'client_private_key'),
        value: credentials.privateKey,
      );
    }
    // Remove stale pinning for the old address so a different device later
    // assigned that IP cannot be mistaken for an already-paired TV.
    for (final field in const [
      'tv_certificate',
      'client_certificate',
      'client_private_key',
    ]) {
      await _storage.delete(key: _credentialKey(fromHost, field));
    }
  }

  Future<void> connect(TvDevice device) async {
    if (_closed) throw StateError('The TV remote client is closed.');
    _device = device;
    final inFlight = _connecting;
    if (inFlight != null) {
      try {
        await inFlight;
      } catch (_) {
        // A previous automatic reconnect attempt has finished.
      }
    }
    await _closeSocket();
    await _startConnection(device);
  }

  Future<void> _startConnection(TvDevice device) {
    final future = _openSocket(device);
    _connecting = future;
    return future.whenComplete(() {
      if (identical(_connecting, future)) _connecting = null;
    });
  }

  Future<void> _openSocket(TvDevice device) async {
    _setConnectionState(RemoteConnectionState.connecting);
    try {
      final credentials = await _readCredentials(device);
      if (credentials == null) throw const PairingRequiredException();

      final context = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificatesBytes(utf8.encode(credentials.tvCertificate))
        ..useCertificateChainBytes(
          utf8.encode(credentials.clientCertificate),
        )
        ..usePrivateKeyBytes(utf8.encode(credentials.privateKey));

      SecureSocket? connected;
      Object? lastConnectError;
      for (final port in remotePortCandidates(device.port)) {
        try {
          connected = await SecureSocket.connect(
            device.host,
            port,
            context: context,
            onBadCertificate: (certificate) => _matchesStoredCertificate(
              certificate,
              credentials.tvCertificate,
            ),
            timeout: _connectTimeout,
          );
          break;
        } catch (error) {
          lastConnectError = error;
        }
      }
      if (connected == null) {
        if (lastConnectError is HandshakeException ||
            lastConnectError is TlsException) {
          // The TV answered but rejected our stored certificate/identity.
          // Clearing its pairing data means it must be paired again.
          throw const PairingRequiredException();
        }
        throw lastConnectError ?? const SocketException('TV did not answer.');
      }
      final socket = connected;
      try {
        socket.setOption(SocketOption.tcpNoDelay, true);
      } catch (_) {
        // Optional socket tuning.
      }
      if (_closed) {
        socket.destroy();
        throw StateError('The TV remote client is closed.');
      }

      _activeFeatures = GoogleTvProtocol.activeFeatures;
      _lastInboundAt = DateTime.now();
      _imeCounter = 0;
      _imeFieldCounter = 0;
      final configured = Completer<void>();
      _configured = configured;
      _socket = socket;
      _framesSub = GoogleTvProtocol.decodeFrames(socket).listen(
        (frame) => _handleIncoming(socket, frame),
        onDone: () => _handleSocketClosed(
          socket,
          'The TV closed the remote connection.',
        ),
        onError: (Object error) => _handleSocketClosed(socket, error),
        cancelOnError: true,
      );
      try {
        await configured.future.timeout(const Duration(milliseconds: 800));
      } on TimeoutException {
        // Some TVs do not require the configure exchange before key injection.
      }
      if (!identical(_socket, socket) || _closed) {
        throw RemoteConnectionException(
          _lastError ?? 'The TV closed the connection during setup.',
        );
      }
      _lastConnectionFailure = null;
      _setConnectionState(RemoteConnectionState.connected);
      _startHeartbeatWatchdog(socket);
    } catch (error) {
      _lastConnectionFailure = error;
      if (_socket != null) await _closeSocket(error: '$error');
      if (identical(_connectionState, RemoteConnectionState.connecting)) {
        _setConnectionState(
          RemoteConnectionState.disconnected,
          error: '$error',
        );
      }
      rethrow;
    }
  }

  void _handleIncoming(SecureSocket socket, Uint8List frame) {
    if (!identical(_socket, socket)) return;
    _lastInboundAt = DateTime.now();
    final IncomingTvMessage message;
    try {
      message = GoogleTvProtocol.parseIncoming(frame);
    } catch (_) {
      return;
    }

    if (message.supportedFeatures != null) {
      _activeFeatures &= message.supportedFeatures!;
      _writeUnsolicited(
        socket,
        GoogleTvProtocol.encodeConfigureResponse(_activeFeatures),
      );
      final configured = _configured;
      if (configured != null && !configured.isCompleted) configured.complete();
    }
    if (message.setActive) {
      _writeUnsolicited(
        socket,
        GoogleTvProtocol.encodeSetActiveResponse(_activeFeatures),
      );
    }
    if (message.pingRequest != null) {
      _writeUnsolicited(
        socket,
        GoogleTvProtocol.encodePingResponse(message.pingRequest!),
      );
    }
    if (message.imeCounter != null) _imeCounter = message.imeCounter!;
    if (message.imeFieldCounter != null) {
      _imeFieldCounter = message.imeFieldCounter!;
    }
    if (!_incomingController.isClosed) _incomingController.add(message);
    if (message.voiceSessionId != null) {
      final pending = _voiceBegin;
      if (pending != null && !pending.isCompleted) {
        pending.complete(message.voiceSessionId!);
      }
    }
  }

  void _writeUnsolicited(SecureSocket socket, Uint8List message) {
    if (!identical(_socket, socket)) return;
    try {
      socket.add(GoogleTvProtocol.frame(message));
    } catch (error) {
      _handleSocketClosed(socket, error);
      return;
    }
    unawaited(_flushSocket(socket));
  }

  Future<void> _flushSocket(SecureSocket socket) async {
    try {
      await socket.flush().timeout(_flushTimeout);
    } catch (error) {
      _handleSocketClosed(socket, error);
    }
  }

  void _handleSocketClosed(SecureSocket socket, Object error) {
    if (!identical(_socket, socket)) return;
    unawaited(_closeSocket(error: '$error'));
  }

  Future<void> _closeSocket({String? error}) async {
    _heartbeatWatchdog?.cancel();
    _heartbeatWatchdog = null;
    final socket = _socket;
    _socket = null;
    final subscription = _framesSub;
    _framesSub = null;
    if (socket != null) {
      try {
        socket.destroy();
      } catch (_) {
        // Socket may already be closed.
      }
    }
    try {
      await subscription?.cancel();
    } catch (_) {
      // Subscription may already be done.
    }
    final configured = _configured;
    _configured = null;
    if (configured != null && !configured.isCompleted) configured.complete();
    final pendingVoice = _voiceBegin;
    _voiceBegin = null;
    if (pendingVoice != null && !pendingVoice.isCompleted) {
      pendingVoice.completeError(StateError('TV connection closed.'));
    }
    _voiceSessionId = null;
    _voiceBuffer.clear();
    _imeCounter = 0;
    _imeFieldCounter = 0;
    _setConnectionState(RemoteConnectionState.disconnected, error: error);
  }

  void _startHeartbeatWatchdog(SecureSocket socket) {
    _heartbeatWatchdog?.cancel();
    if ((_activeFeatures & GoogleTvProtocol.featurePing) == 0) return;
    _heartbeatWatchdog = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!identical(_socket, socket)) {
        _heartbeatWatchdog?.cancel();
        _heartbeatWatchdog = null;
        return;
      }
      if (DateTime.now().difference(_lastInboundAt) > _heartbeatTimeout) {
        unawaited(_closeSocket(error: 'The TV heartbeat timed out.'));
      }
    });
  }

  void _setConnectionState(RemoteConnectionState state, {String? error}) {
    _connectionState = state;
    if (error != null) {
      _lastError = error;
    } else if (state == RemoteConnectionState.connected ||
        state == RemoteConnectionState.connecting ||
        state == RemoteConnectionState.disconnected) {
      _lastError = null;
    }
    if (!_connectionController.isClosed) _connectionController.add(state);
  }

  /// Reconnects to the last TV when the saved credentials are still valid.
  Future<bool> ensureConnected() async {
    if (_closed) return false;
    if (_socket != null) return true;
    final device = _device;
    if (device == null) return false;
    final inFlight = _connecting;
    if (inFlight != null) {
      try {
        await inFlight;
      } catch (_) {
        // Fall through and inspect the resulting socket state.
      }
      return _socket != null;
    }
    try {
      await _startConnection(device);
      return _socket != null;
    } catch (_) {
      return false;
    }
  }

  /// Replaces a half-open socket after the app returns from the background.
  Future<bool> validateConnection({
    Duration staleAfter = const Duration(seconds: 45),
  }) async {
    if (_closed) return false;
    final socket = _socket;
    if (socket != null) {
      if (DateTime.now().difference(_lastInboundAt) <= staleAfter) {
        return true;
      }
      await _closeSocket(error: 'The remote connection went stale.');
    }
    return ensureConnected();
  }

  Future<SecureSocket> _preparedSocket() async {
    var socket = _socket;
    // The TV pings every few seconds while awake. If nothing has arrived for
    // a while, replace the socket before sending so a half-open connection
    // (sleeping TV, Wi-Fi handoff) cannot swallow the command silently.
    if (socket != null &&
        DateTime.now().difference(_lastInboundAt) > _staleAfter) {
      await _closeSocket(error: 'The remote connection went stale.');
      socket = null;
    }
    if (socket == null) {
      final device = _device;
      if (device == null) {
        throw StateError('Connect and pair with a TV before sending commands.');
      }
      final reconnected = await ensureConnected();
      socket = _socket;
      if (!reconnected || socket == null) {
        final failure = _lastConnectionFailure;
        if (failure is PairingRequiredException) throw failure;
        throw RemoteConnectionException(
          'Could not reach ${device.name}. Make sure the TV is on and on the same Wi-Fi.',
        );
      }
    }
    return socket;
  }

  Future<void> _writeAndFlush(SecureSocket socket, Uint8List message) async {
    if (!identical(_socket, socket)) {
      throw const SocketException('Remote connection closed.');
    }
    socket.add(GoogleTvProtocol.frame(message));
    await socket.flush().timeout(_flushTimeout);
  }

  Future<void> _sendEncoded(Uint8List message, {bool retry = true}) async {
    final socket = await _preparedSocket();
    try {
      await _writeAndFlush(socket, message);
    } catch (error) {
      await _closeSocket(error: '$error');
      if (!retry) rethrow;
      final reconnected = await ensureConnected();
      final replacement = _socket;
      if (!reconnected || replacement == null) {
        final failure = _lastConnectionFailure;
        if (failure is PairingRequiredException) throw failure;
        final device = _device;
        throw RemoteConnectionException(
          'Could not reach ${device?.name ?? 'the TV'}. Make sure it is on and on the same Wi-Fi.',
        );
      }
      try {
        await _writeAndFlush(replacement, message);
      } catch (retryError) {
        await _closeSocket(error: '$retryError');
        rethrow;
      }
    }
  }

  Future<void> startPairing(TvDevice device) async {
    await _closePairingSession();
    final identity = await _loadOrCreateIdentity(device.host);
    final context = SecurityContext(withTrustedRoots: false)
      ..useCertificateChainBytes(utf8.encode(identity.certificatePem))
      ..usePrivateKeyBytes(utf8.encode(identity.privateKeyPem));

    try {
      final socket = await SecureSocket.connect(
        device.host,
        _pairingPort,
        context: context,
        onBadCertificate: (_) => true,
        timeout: const Duration(seconds: 8),
      );
      final serverCertificate = socket.peerCertificate?.pem;
      if (serverCertificate == null) {
        await socket.close();
        throw const FormatException('TV did not provide a TLS certificate.');
      }

      _pairingSocket = socket;
      _pairingFrames = StreamIterator<Uint8List>(
        GoogleTvProtocol.decodeFrames(socket),
      );
      _pairingDevice = device;
      _pairingClientCertificate = identity.certificatePem;
      _pairingServerCertificate = serverCertificate;

      await _sendPairingMessage(
        GoogleTvPairingProtocol.pairingRequest(appName),
      );
      await _expectPairingField(GoogleTvPairingProtocol.pairingRequestAckField);
      await _sendPairingMessage(GoogleTvPairingProtocol.options());
      await _expectPairingField(GoogleTvPairingProtocol.optionsField);
      await _sendPairingMessage(GoogleTvPairingProtocol.configuration());
      await _expectPairingField(
        GoogleTvPairingProtocol.configurationAckField,
      );
    } catch (_) {
      await _closePairingSession();
      rethrow;
    }
  }

  Future<void> finishPairing(String pairingCode) async {
    final device = _pairingDevice;
    final clientCertificate = _pairingClientCertificate;
    final serverCertificate = _pairingServerCertificate;
    if (device == null ||
        clientCertificate == null ||
        serverCertificate == null) {
      throw StateError('Start TV pairing before entering the pairing code.');
    }

    final secret = GoogleTvIdentity.createPairingSecret(
      clientCertificatePem: clientCertificate,
      serverCertificatePem: serverCertificate,
      pairingCode: pairingCode,
    );
    await _sendPairingMessage(GoogleTvPairingProtocol.secret(secret));
    await _expectPairingField(GoogleTvPairingProtocol.secretAckField);

    await _storage.write(
      key: _credentialKey(device.host, 'tv_certificate'),
      value: serverCertificate,
    );
    await _closePairingSession();
    await connect(device);
  }

  Future<void> cancelPairing() => _closePairingSession();

  Future<void> send(
    RemoteKey key, {
    RemoteDirection direction = GoogleTvProtocol.shortPress,
  }) async {
    await _sendEncoded(
      GoogleTvProtocol.encodeKey(key, direction: direction),
    );
  }

  /// Sends typed text to the TV's focused IME text field.
  Future<void> sendText(String text) async {
    if (text.isEmpty) return;
    await _sendEncoded(
      GoogleTvProtocol.encodeText(
        text,
        imeCounter: _imeCounter,
        fieldCounter: _imeFieldCounter,
      ),
    );
  }

  /// Launches an app on the TV using a deep link or package name.
  Future<void> launchApp(String appLinkOrPackage) async {
    await _sendEncoded(GoogleTvProtocol.encodeLaunchApp(appLinkOrPackage));
  }

  /// Sends KEYCODE_SEARCH to open the TV assistant and waits for the TV to
  /// create a voice session. Returns the session id to stream audio against.
  Future<int> startVoice({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (_socket == null && _device == null) {
      throw StateError('Connect and pair with a TV before sending commands.');
    }
    await _preparedSocket();
    if (_activeFeatures & GoogleTvProtocol.featureVoice == 0) {
      throw const RemoteConnectionException(
        'This TV does not support voice over the remote connection.',
      );
    }
    if (_voiceBegin != null || _voiceSessionId != null) {
      throw StateError('A voice session is already active.');
    }
    final pending = Completer<int>();
    _voiceBegin = pending;
    try {
      final results = await Future.wait<Object?>([
        pending.future.timeout(timeout),
        _sendEncoded(GoogleTvProtocol.encodeKey(RemoteKey.search), retry: false)
            .then<Object?>((_) => null),
      ], eagerError: true);
      final sessionId = results.first as int;
      await _sendEncoded(
        GoogleTvProtocol.encodeVoiceBegin(sessionId),
        retry: false,
      );
      _voiceSessionId = sessionId;
      _voiceBuffer.clear();
      return sessionId;
    } on TimeoutException {
      throw TimeoutException(
        'The TV did not open a voice session.',
        timeout,
      );
    } finally {
      if (identical(_voiceBegin, pending)) _voiceBegin = null;
    }
  }

  /// Buffers captured PCM (16-bit, 8 kHz, mono) and sends protocol-sized chunks.
  Future<void> sendVoiceChunk(Uint8List pcm) async {
    final sessionId = _voiceSessionId;
    if (sessionId == null) return;
    _voiceBuffer.add(pcm);
    if (_voiceBuffer.length < GoogleTvProtocol.voiceMinChunkSize) return;

    final bytes = _voiceBuffer.takeBytes();
    var offset = 0;
    while (bytes.length - offset >= GoogleTvProtocol.voiceMinChunkSize) {
      final remaining = bytes.length - offset;
      final take = remaining > GoogleTvProtocol.voiceChunkSize
          ? GoogleTvProtocol.voiceChunkSize
          : remaining;
      final piece = Uint8List.sublistView(bytes, offset, offset + take);
      await _sendVoiceSamples(sessionId, piece);
      offset += take;
    }
    if (offset < bytes.length) {
      _voiceBuffer.add(bytes.sublist(offset));
    }
  }

  Future<void> endVoice() async {
    final sessionId = _voiceSessionId;
    if (sessionId == null) return;
    _voiceSessionId = null;
    try {
      if (_voiceBuffer.isNotEmpty) {
        final remaining = _voiceBuffer.takeBytes();
        final padded = Uint8List(
          remaining.length < GoogleTvProtocol.voiceMinChunkSize
              ? GoogleTvProtocol.voiceMinChunkSize
              : remaining.length,
        )..setRange(0, remaining.length, remaining);
        await _sendVoiceSamples(sessionId, padded);
      }
      await _sendEncoded(
        GoogleTvProtocol.encodeVoiceEnd(sessionId),
        retry: false,
      );
    } catch (_) {
      // The connection may already be gone when stopping capture.
    } finally {
      _voiceBuffer.clear();
    }
  }

  Future<void> _sendVoiceSamples(int sessionId, Uint8List samples) async {
    for (var offset = 0;
        offset < samples.length;
        offset += GoogleTvProtocol.voiceChunkSize) {
      final end = offset + GoogleTvProtocol.voiceChunkSize;
      var piece = Uint8List.sublistView(
        samples,
        offset,
        end < samples.length ? end : samples.length,
      );
      if (piece.length < GoogleTvProtocol.voiceMinChunkSize) {
        final padded = Uint8List(GoogleTvProtocol.voiceMinChunkSize)
          ..setRange(0, piece.length, piece);
        piece = padded;
      }
      await _sendEncoded(
        GoogleTvProtocol.encodeVoicePayload(sessionId, piece),
        retry: false,
      );
    }
  }

  Future<void> disconnect() async {
    _device = null;
    if (_voiceSessionId != null) await endVoice();
    await _closeSocket();
    await _closePairingSession();
  }

  Future<void> dispose() async {
    _closed = true;
    await disconnect();
    await _incomingController.close();
    await _connectionController.close();
  }

  Future<GoogleTvIdentity> _loadOrCreateIdentity(String host) async {
    final certificate = await _storage.read(
      key: _credentialKey(host, 'client_certificate'),
    );
    final privateKey = await _storage.read(
      key: _credentialKey(host, 'client_private_key'),
    );
    if (certificate != null && privateKey != null) {
      return GoogleTvIdentity(
        certificatePem: certificate,
        privateKeyPem: privateKey,
      );
    }

    final identity = await GoogleTvIdentity.generate();
    await _storage.write(
      key: _credentialKey(host, 'client_certificate'),
      value: identity.certificatePem,
    );
    await _storage.write(
      key: _credentialKey(host, 'client_private_key'),
      value: identity.privateKeyPem,
    );
    return identity;
  }

  Future<void> _sendPairingMessage(Uint8List message) async {
    final socket = _pairingSocket;
    if (socket == null) throw StateError('The pairing connection is closed.');
    socket.add(GoogleTvProtocol.frame(message));
    await socket.flush();
  }

  Future<void> _expectPairingField(int expectedField) async {
    final frames = _pairingFrames;
    if (frames == null) throw StateError('The pairing connection is closed.');
    if (!await frames.moveNext().timeout(const Duration(seconds: 10))) {
      throw const SocketException('The TV closed the pairing connection.');
    }

    final response = GoogleTvPairingProtocol.parseResponse(frames.current);
    if (response.status != GoogleTvPairingProtocol.statusOk) {
      throw FormatException(
        'The TV rejected pairing (status ${response.status}).',
      );
    }
    if (!response.fields.contains(expectedField)) {
      throw const FormatException(
          'The TV sent an unexpected pairing response.');
    }
  }

  Future<void> _closePairingSession() async {
    final frames = _pairingFrames;
    _pairingFrames = null;
    await frames?.cancel();

    final socket = _pairingSocket;
    _pairingSocket = null;
    await socket?.close();
    _pairingDevice = null;
    _pairingClientCertificate = null;
    _pairingServerCertificate = null;
  }
}
