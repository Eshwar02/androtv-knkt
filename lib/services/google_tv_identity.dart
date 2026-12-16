import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

class InvalidPairingCodeException implements Exception {
  const InvalidPairingCodeException();

  @override
  String toString() => 'Enter the six-character code shown on the TV.';
}

class GoogleTvIdentity {
  const GoogleTvIdentity({required this.certificatePem, required this.privateKeyPem});

  final String certificatePem;
  final String privateKeyPem;

  static Future<GoogleTvIdentity> generate() => compute(_generateIdentity, null);

  static Uint8List createPairingSecret({
    required String clientCertificatePem,
    required String serverCertificatePem,
    required String pairingCode,
  }) {
    if (!RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(pairingCode)) {
      throw const InvalidPairingCodeException();
    }

    final digest = calculatePairingSecret(
      clientCertificatePem: clientCertificatePem,
      serverCertificatePem: serverCertificatePem,
      nonceHex: pairingCode.substring(2),
    );
    final expectedPrefix = int.parse(pairingCode.substring(0, 2), radix: 16);
    if (digest.first != expectedPrefix) {
      throw const InvalidPairingCodeException();
    }
    return digest;
  }

  static Uint8List calculatePairingSecret({
    required String clientCertificatePem,
    required String serverCertificatePem,
    required String nonceHex,
  }) {
    if (!RegExp(r'^[0-9A-Fa-f]{4}$').hasMatch(nonceHex)) {
      throw const FormatException('Pairing nonce must contain four hexadecimal characters.');
    }
    final clientKey = readRsaPublicKey(clientCertificatePem);
    final serverKey = readRsaPublicKey(serverCertificatePem);
    return Uint8List.fromList(sha256.convert([
      ..._bigIntBytes(clientKey.modulus),
      ..._bigIntBytes(BigInt.from(clientKey.exponent)),
      ..._bigIntBytes(serverKey.modulus),
      ..._bigIntBytes(BigInt.from(serverKey.exponent)),
      ..._decodeHex(nonceHex),
    ]).bytes);
  }

  static ({BigInt modulus, int exponent}) readRsaPublicKey(String pem) {
    final certificate = X509Utils.x509CertificateFromPem(pem);
    final exponent = certificate.tbsCertificate?.subjectPublicKeyInfo.exponent;
    if (exponent == null) {
      throw const FormatException('Android TV pairing requires an RSA certificate.');
    }
    return (
      modulus: X509Utils.getModulusFromRSAX509Pem(pem),
      exponent: exponent,
    );
  }

  static List<int> _bigIntBytes(BigInt value) {
    var hex = value.toRadixString(16);
    if (hex.length.isOdd) hex = '0$hex';
    return _decodeHex(hex);
  }

  static List<int> _decodeHex(String value) => [
        for (var index = 0; index < value.length; index += 2)
          int.parse(value.substring(index, index + 2), radix: 16),
      ];
}

GoogleTvIdentity _generateIdentity(Object? _) {
  final keyPair = CryptoUtils.generateRSAKeyPair(keySize: 2048);
  final privateKey = keyPair.privateKey as RSAPrivateKey;
  final publicKey = keyPair.publicKey as RSAPublicKey;
  const clientName = 'atvremote';
  final csr = X509Utils.generateRsaCsrPem(
    {'CN': clientName},
    privateKey,
    publicKey,
    san: [clientName],
  );
  final certificate = X509Utils.generateSelfSignedCertificate(
    privateKey,
    csr,
    3650,
    sans: [clientName],
    cA: true,
  );

  return GoogleTvIdentity(
    certificatePem: certificate,
    privateKeyPem: CryptoUtils.encodeRSAPrivateKeyToPemPkcs1(privateKey),
  );
}