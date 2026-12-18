import 'package:flutter_test/flutter_test.dart';
import 'package:tvremote/services/google_tv_protocol.dart';
import 'package:tvremote/services/google_tv_remote_client.dart';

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

  test('includes remote keys for TV settings, inputs and media', () {
    expect(RemoteKey.settings.code, 176);
    expect(RemoteKey.tvInput.code, 178);
    expect(RemoteKey.menu.code, 82);
    expect(RemoteKey.channelUp.code, 166);
    expect(RemoteKey.channelDown.code, 167);
    expect(RemoteKey.mediaNext.code, 87);
    expect(RemoteKey.mediaPrevious.code, 88);

    expect(
      GoogleTvProtocol.frame(GoogleTvProtocol.encodeKey(RemoteKey.settings)),
      [7, 0x52, 5, 0x08, 0xB0, 0x01, 0x10, 3],
    );
    expect(
      GoogleTvProtocol.frame(GoogleTvProtocol.encodeKey(RemoteKey.mediaNext)),
      [6, 0x52, 4, 0x08, 87, 0x10, 3],
    );
  });

  test('prefers the live remote port over an advertised pairing port', () {
    expect(GoogleTvRemoteClient.remotePortCandidates(6467), [6466]);
    expect(GoogleTvRemoteClient.remotePortCandidates(0), [6466]);
    expect(GoogleTvRemoteClient.remotePortCandidates(6466), [6466]);
    expect(GoogleTvRemoteClient.remotePortCandidates(7777), [7777, 6466]);
  });
}
