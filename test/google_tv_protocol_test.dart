import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/services/google_tv_protocol.dart';

void main() {
  test('encodes a short D-pad up press as a framed protobuf message', () {
    expect(
      GoogleTvProtocol.frame(GoogleTvProtocol.encodeKey(RemoteKey.dpadUp)),
      [0, 0, 0, 6, 0x52, 4, 0x08, 19, 0x10, 3],
    );
  });
}