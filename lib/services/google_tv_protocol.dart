import 'dart:typed_data';

import 'package:protobuf/protobuf.dart';

enum RemoteKey {
  home(3),
  back(4),
  dpadUp(19),
  dpadDown(20),
  dpadLeft(21),
  dpadRight(22),
  dpadCenter(23),
  volumeUp(24),
  volumeDown(25),
  power(26),
  playPause(85),
  mute(91);

  const RemoteKey(this.code);

  final int code;
}

class GoogleTvProtocol {
  static const shortPress = 3;

  static Uint8List encodeKey(RemoteKey key) {
    final keyInject = CodedBufferWriter()
      ..writeField(1, PbFieldType.OPTIONAL_ENUM, key.code)
      ..writeField(2, PbFieldType.OPTIONAL_ENUM, shortPress);

    final message = CodedBufferWriter()
      ..writeField(10, PbFieldType.OPTIONAL_BYTES, keyInject.toBuffer());
    return message.toBuffer();
  }

  static Uint8List frame(Uint8List message) {
    final frame = Uint8List(4 + message.length);
    ByteData.sublistView(frame).setUint32(0, message.length, Endian.big);
    frame.setRange(4, frame.length, message);
    return frame;
  }
}