import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/services/google_tv_protocol.dart';

void main() {
  test('encodes a long-press direction byte', () {
    expect(
      GoogleTvProtocol.encodeKey(
        RemoteKey.dpadUp,
        direction: RemoteDirection.startLong,
      ),
      [0x52, 0x04, 0x08, 19, 0x10, 1],
    );
  });

  test('encodes voice begin, payload and end messages', () {
    expect(
      GoogleTvProtocol.encodeVoiceBegin(5),
      [0xf2, 0x01, 0x02, 0x08, 0x05],
    );
    expect(
      GoogleTvProtocol.encodeVoicePayload(5, Uint8List.fromList([1, 2])),
      [0xfa, 0x01, 0x06, 0x08, 0x05, 0x12, 0x02, 0x01, 0x02],
    );
    expect(
      GoogleTvProtocol.encodeVoiceEnd(5),
      [0x82, 0x02, 0x02, 0x08, 0x05],
    );
  });

  test('parses configure, voice session and ping messages from the TV', () {
    final configure = GoogleTvProtocol.parseIncoming(
      Uint8List.fromList([0x0a, 0x03, 0x08, 0xeb, 0x04]),
    );
    expect(configure.supportedFeatures, 619);

    final voice = GoogleTvProtocol.parseIncoming(
      Uint8List.fromList([0xf2, 0x01, 0x02, 0x08, 0x09]),
    );
    expect(voice.voiceSessionId, 9);

    final ping = GoogleTvProtocol.parseIncoming(
      Uint8List.fromList([0x42, 0x02, 0x08, 0x07]),
    );
    expect(ping.pingRequest, 7);
  });

  test('answers configure with all requested active features', () {
    final response = GoogleTvProtocol.parseIncoming(
      GoogleTvProtocol.encodeConfigureResponse(
        GoogleTvProtocol.activeFeatures,
      ),
    );
    expect(response.supportedFeatures, GoogleTvProtocol.activeFeatures);
  });

  test('answers pings with a ping response message', () {
    expect(
      GoogleTvProtocol.encodePingResponse(7),
      [0x4a, 0x02, 0x08, 0x07],
    );
  });
}
