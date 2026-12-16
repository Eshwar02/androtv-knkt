import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/tv_device.dart';
import 'google_tv_protocol.dart';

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

  bool get isConnected => _socket != null;

  static String _credentialKey(String host, String field) =>
      'google_tv.${Uri.encodeComponent(host)}.$field';

  Future<void> savePairingMaterial({
    required String host,
    required String tvCertificatePem,
    required String clientCertificatePem,
    required String clientPrivateKeyPem,
  }) async {
    await _storage.write(
      key: _credentialKey(host, 'tv_certificate'),
      value: tvCertificatePem,
    );
    await _storage.write(
      key: _credentialKey(host, 'client_certificate'),
      value: clientCertificatePem,
    );
    await _storage.write(
      key: _credentialKey(host, 'client_private_key'),
      value: clientPrivateKeyPem,
    );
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
  }
}