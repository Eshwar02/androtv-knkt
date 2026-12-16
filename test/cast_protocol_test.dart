import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/services/cast_protocol.dart';

void main() {
  test('round-trips a CastMessage through framing and protobuf', () async {
    final message = CastMessage(
      sourceId: 'sender-0',
      destinationId: 'receiver-0',
      namespace: CastProtocol.connectionNamespace,
      payloadUtf8: jsonEncode({'type': 'CONNECT'}),
    );
    final framed = CastProtocol.frame(message);

    final bodyLength = ByteData.sublistView(framed).getUint32(0, Endian.big);
    expect(bodyLength, framed.length - 4);

    final decoded = await CastProtocol.decodeFrames(
      Stream<List<int>>.fromIterable([
        framed.sublist(0, 2),
        framed.sublist(2, 9),
        framed.sublist(9),
      ]),
    ).toList();

    expect(decoded, hasLength(1));
    expect(decoded.single.sourceId, 'sender-0');
    expect(decoded.single.destinationId, 'receiver-0');
    expect(decoded.single.namespace, CastProtocol.connectionNamespace);
    expect(decoded.single.jsonPayload, {'type': 'CONNECT'});
  });

  test('supports binary payloads and multiple frames in one chunk', () async {
    final binary = CastMessage(
      sourceId: 'a',
      destinationId: 'b',
      namespace: CastProtocol.mediaNamespace,
      payloadBinary: Uint8List.fromList([1, 2, 3]),
    );
    final text = const CastMessage(
      sourceId: 'b',
      destinationId: 'a',
      namespace: CastProtocol.heartbeatNamespace,
      payloadUtf8: '{"type":"PONG"}',
    );
    final combined = [
      ...CastProtocol.frame(binary),
      ...CastProtocol.frame(text),
    ];

    final decoded = await CastProtocol.decodeFrames(
      Stream<List<int>>.fromIterable([combined]),
    ).toList();

    expect(decoded, hasLength(2));
    expect(decoded.first.payloadBinary, [1, 2, 3]);
    expect(decoded.first.payloadUtf8, isNull);
    expect(decoded.last.payloadUtf8, '{"type":"PONG"}');
  });

  test('rejects an oversized Cast frame length', () async {
    final invalid = Uint8List.fromList([0xff, 0xff, 0xff, 0xff]);
    await expectLater(
      CastProtocol.decodeFrames(
        Stream<List<int>>.fromIterable([invalid]),
      ).toList(),
      throwsFormatException,
    );
  });
}
