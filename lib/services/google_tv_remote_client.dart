import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/tv_device.dart';
import 'google_tv_protocol.dart';
import 'google_tv_pairing_protocol.dart';
import 'google_tv_identity.dart';

class PairingRequiredException implements Exception {
  const PairingRequiredException();

  @override
  String toString() => 'This TV must be paired before it can be controlled.';
}

class GoogleTvRemoteClient {
  GoogleTvRemoteClient({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  SecureSocket? _socket;
  StreamSubscription<Uint8List>? _framesSub;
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
  int _imeCounter = 0;
  int _imeFieldCounter = 0;

  bool get isConnected => _socket != null;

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

  Future<void> connect(TvDevice device) async {
    await disconnect();
    final tvCertificate = await _storage.read(
      key: _credentialKey(device.host, 'tv_certificate'),
    );
    final clientCertificate = await _storage.read(
      key: _credentialKey(device.host, 'client_certificate'),
    );
    final privateKey = await _storage.read(
      key: _credentialKey(device.host, 'client_private_key'),
    );

    if (tvCertificate == null ||
        clientCertificate == null ||
        privateKey == null) {
      throw const PairingRequiredException();
    }

    final context = SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(utf8.encode(tvCertificate))
      ..useCertificateChainBytes(utf8.encode(clientCertificate))
      ..usePrivateKeyBytes(utf8.encode(privateKey));

    _socket = await SecureSocket.connect(
      device.host,
      device.port,
      context: context,
      onBadCertificate: (certificate) =>
          _matchesStoredCertificate(certificate, tvCertificate),
      timeout: const Duration(seconds: 5),
    );
    final socket = _socket!;
    _activeFeatures = GoogleTvProtocol.activeFeatures;
    final configured = Completer<void>();
    _configured = configured;
    _framesSub = GoogleTvProtocol.decodeFrames(socket).listen(
      _handleIncoming,
      onDone: () {
        if (identical(_socket, socket)) _socket = null;
      },
      onError: (_) {
        if (identical(_socket, socket)) _socket = null;
      },
      cancelOnError: true,
    );
    try {
      await configured.future.timeout(const Duration(milliseconds: 800));
    } on TimeoutException {
      // Some TVs do not require the configure exchange before key injection.
    }
  }

  void _handleIncoming(Uint8List frame) {
    final IncomingTvMessage message;
    try {
      message = GoogleTvProtocol.parseIncoming(frame);
    } catch (_) {
      return;
    }

    if (message.supportedFeatures != null) {
      _activeFeatures &= message.supportedFeatures!;
      _writeMessage(
        GoogleTvProtocol.encodeConfigureResponse(_activeFeatures),
      );
      final configured = _configured;
      if (configured != null && !configured.isCompleted) configured.complete();
    }
    if (message.setActive) {
      _writeMessage(GoogleTvProtocol.encodeSetActiveResponse(_activeFeatures));
    }
    if (message.pingRequest != null) {
      _writeMessage(GoogleTvProtocol.encodePingResponse(message.pingRequest!));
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

  void _writeMessage(Uint8List message) {
    final socket = _socket;
    if (socket == null) return;
    socket.add(GoogleTvProtocol.frame(message));
    unawaited(socket.flush().catchError((_) {}));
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
        6467,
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
        GoogleTvPairingProtocol.pairingRequest('TV Remote'),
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
    final socket = _socket;
    if (socket == null) {
      throw StateError('Connect and pair with a TV before sending commands.');
    }
    socket.add(
      GoogleTvProtocol.frame(
        GoogleTvProtocol.encodeKey(key, direction: direction),
      ),
    );
    await socket.flush();
  }

  /// Sends typed text to the TV's focused IME text field.
  Future<void> sendText(String text) async {
    if (text.isEmpty) return;
    final socket = _socket;
    if (socket == null) {
      throw StateError('Connect and pair with a TV before typing.');
    }
    socket.add(
      GoogleTvProtocol.frame(
        GoogleTvProtocol.encodeText(
          text,
          imeCounter: _imeCounter,
          fieldCounter: _imeFieldCounter,
        ),
      ),
    );
    await socket.flush();
  }

  /// Launches an app on the TV using a deep link or package name.
  Future<void> launchApp(String appLinkOrPackage) async {
    final socket = _socket;
    if (socket == null) {
      throw StateError('Connect and pair with a TV before opening apps.');
    }
    socket.add(
      GoogleTvProtocol.frame(
        GoogleTvProtocol.encodeLaunchApp(appLinkOrPackage),
      ),
    );
    await socket.flush();
  }

  /// Sends KEYCODE_SEARCH to open the TV assistant and waits for the TV to
  /// create a voice session. Returns the session id to stream audio against.
  Future<int> startVoice({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    if (_socket == null) {
      throw StateError('Connect and pair with a TV before sending commands.');
    }
    if (_voiceBegin != null || _voiceSessionId != null) {
      throw StateError('A voice session is already active.');
    }
    final pending = Completer<int>();
    _voiceBegin = pending;
    try {
      await send(RemoteKey.search);
      final sessionId = await pending.future.timeout(timeout);
      _voiceSessionId = sessionId;
      _voiceBuffer.clear();
      _writeMessage(GoogleTvProtocol.encodeVoiceBegin(sessionId));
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
      final socket = _socket;
      if (socket != null) {
        socket.add(
          GoogleTvProtocol.frame(GoogleTvProtocol.encodeVoiceEnd(sessionId)),
        );
        await socket.flush();
      }
    } catch (_) {
      // The connection may already be gone when stopping capture.
    } finally {
      _voiceBuffer.clear();
    }
  }

  Future<void> _sendVoiceSamples(int sessionId, Uint8List samples) async {
    final socket = _socket;
    if (socket == null) {
      throw StateError('Connect and pair with a TV before sending commands.');
    }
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
      socket.add(
        GoogleTvProtocol.frame(
          GoogleTvProtocol.encodeVoicePayload(sessionId, piece),
        ),
      );
    }
    await socket.flush();
  }

  Future<void> disconnect() async {
    if (_voiceSessionId != null) await endVoice();
    final pending = _voiceBegin;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(StateError('Disconnected.'));
    }
    _voiceBegin = null;
    _voiceSessionId = null;
    _voiceBuffer.clear();
    _imeCounter = 0;
    _imeFieldCounter = 0;
    final frames = _framesSub;
    _framesSub = null;
    await frames?.cancel();
    final socket = _socket;
    _socket = null;
    await socket?.close();
    await _closePairingSession();
  }

  Future<void> dispose() async {
    await disconnect();
    await _incomingController.close();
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
