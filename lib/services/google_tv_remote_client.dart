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
  SecureSocket? _pairingSocket;
  StreamIterator<Uint8List>? _pairingFrames;
  TvDevice? _pairingDevice;
  String? _pairingClientCertificate;
  String? _pairingServerCertificate;

  bool get isConnected => _socket != null;

  static String _credentialKey(String host, String field) =>
      'google_tv.${Uri.encodeComponent(host)}.$field';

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
      timeout: const Duration(seconds: 5),
    );
    final socket = _socket!;
    socket.listen(
      (_) {},
      onDone: () {
        if (identical(_socket, socket)) _socket = null;
      },
      onError: (_) {
        if (identical(_socket, socket)) _socket = null;
      },
      cancelOnError: true,
    );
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
    if (device == null || clientCertificate == null || serverCertificate == null) {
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

  Future<void> send(RemoteKey key) async {
    final socket = _socket;
    if (socket == null) {
      throw StateError('Connect and pair with a TV before sending commands.');
    }
    socket.add(GoogleTvProtocol.frame(GoogleTvProtocol.encodeKey(key)));
    await socket.flush();
  }

  Future<void> disconnect() async {
    final socket = _socket;
    _socket = null;
    await socket?.close();
    await _closePairingSession();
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
      throw const FormatException('The TV sent an unexpected pairing response.');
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