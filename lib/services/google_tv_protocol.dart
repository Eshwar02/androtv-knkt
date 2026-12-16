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
  mute(91),
  pageUp(92),
  pageDown(93);

  const RemoteKey(this.code);

  final int code;
}

class GoogleTvProtocol {
  static const shortPress = 3;

  static Uint8List encodeKey(RemoteKey key) {
    final keyInject = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, key.code)
      ..writeField(2, PbFieldType.O3, shortPress);

    final message = CodedBufferWriter()
      ..writeField(10, PbFieldType.OY, keyInject.toBuffer());
    return message.toBuffer();
  }

  static Uint8List frame(Uint8List message) {
    final writer = CodedBufferWriter()
      ..writeInt32NoTag(message.length)
      ..writeRawBytes(message);
    return writer.toBuffer();
  }

  static Stream<Uint8List> decodeFrames(Stream<List<int>> source) async* {
    var buffer = <int>[];

    await for (final chunk in source) {
      buffer.addAll(chunk);
      while (buffer.isNotEmpty) {
        final header = _readFrameLength(buffer);
        if (header == null) break;
        if (header.length > 1024 * 1024) {
          throw const FormatException('TV message exceeds the frame limit.');
        }

        final frameEnd = header.bytes + header.length;
        if (buffer.length < frameEnd) break;
        yield Uint8List.fromList(buffer.sublist(header.bytes, frameEnd));
        buffer = buffer.sublist(frameEnd);
      }
    }

    if (buffer.isNotEmpty) {
      throw const FormatException('TV connection closed mid-message.');
    }
  }

  static ({int length, int bytes})? _readFrameLength(List<int> buffer) {
    var value = 0;
    for (var index = 0; index < buffer.length && index < 5; index++) {
      final byte = buffer[index];
      value |= (byte & 0x7f) << (index * 7);
      if ((byte & 0x80) == 0) return (length: value, bytes: index + 1);
    }
    if (buffer.length >= 5) {
      throw const FormatException('Invalid TV message length prefix.');
    }
    return null;
  }
}