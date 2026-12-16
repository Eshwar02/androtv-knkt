import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/services/google_tv_identity.dart';

void main() {
  test('generates a valid self-signed RSA client identity', () async {
    final identity = await GoogleTvIdentity.generate();

    expect(identity.certificatePem, contains('BEGIN CERTIFICATE'));
    expect(identity.privateKeyPem, contains('BEGIN RSA PRIVATE KEY'));
    final publicKey = GoogleTvIdentity.readRsaPublicKey(identity.certificatePem);
    expect(publicKey.modulus.bitLength, greaterThanOrEqualTo(2048));
    expect(publicKey.exponent, 65537);

    final digest = GoogleTvIdentity.calculatePairingSecret(
      clientCertificatePem: identity.certificatePem,
      serverCertificatePem: identity.certificatePem,
      nonceHex: '0000',
    );
    final pairingCode = '${digest.first.toRadixString(16).padLeft(2, '0')}0000';
    expect(
      GoogleTvIdentity.createPairingSecret(
        clientCertificatePem: identity.certificatePem,
        serverCertificatePem: identity.certificatePem,
        pairingCode: pairingCode,
      ),
      digest,
    );
    expect(
      () => GoogleTvIdentity.createPairingSecret(
        clientCertificatePem: identity.certificatePem,
        serverCertificatePem: identity.certificatePem,
        pairingCode: 'nothex',
      ),
      throwsA(isA<InvalidPairingCodeException>()),
    );
  });
}