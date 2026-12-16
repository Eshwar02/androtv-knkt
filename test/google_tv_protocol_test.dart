import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/services/google_tv_protocol.dart';

void main() {
  test('encodes a short D-pad up press with varint message framing', () {
    expect(
      GoogleTvProtocol.frame(GoogleTvProtocol.encodeKey(RemoteKey.dpadUp)),
      [6, 0x52, 4, 0x08, 19, 0x10, 3],
    );
  });

  test('decodes messages split across TCP chunks', () async {
    final frame = GoogleTvProtocol.frame(
      GoogleTvProtocol.encodeKey(RemoteKey.dpadUp),
    );
    final decoded = await GoogleTvProtocol.decodeFrames(
      Stream<List<int>>.fromIterable([
        frame.sublist(0, 2),
        frame.sublist(2),
      ]),
    ).toList();

    expect(decoded, [GoogleTvProtocol.encodeKey(RemoteKey.dpadUp)]);
  });
}