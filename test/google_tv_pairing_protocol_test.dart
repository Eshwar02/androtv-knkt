import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/services/google_tv_pairing_protocol.dart';

void main() {
  test('encodes pairing request as a valid Polo outer message', () {
    final response = GoogleTvPairingProtocol.parseResponse(
      GoogleTvPairingProtocol.pairingRequest('TV Remote'),
    );

    expect(response.status, GoogleTvPairingProtocol.statusOk);
    expect(response.fields, contains(GoogleTvPairingProtocol.pairingRequestField));
  });

  test('encodes the options, configuration, and secret messages', () {
    expect(
      GoogleTvPairingProtocol.parseResponse(GoogleTvPairingProtocol.options())
          .fields,
      contains(GoogleTvPairingProtocol.optionsField),
    );
    expect(
      GoogleTvPairingProtocol.parseResponse(
        GoogleTvPairingProtocol.configuration(),
      ).fields,
      contains(GoogleTvPairingProtocol.configurationField),
    );
    expect(
      GoogleTvPairingProtocol.parseResponse(
        GoogleTvPairingProtocol.secret(Uint8List.fromList([1, 2, 3])),
      ).fields,
      contains(GoogleTvPairingProtocol.secretField),
    );
  });
}