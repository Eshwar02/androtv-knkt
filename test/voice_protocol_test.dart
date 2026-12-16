import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/protobuf.dart';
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

  test('encodes IME text batch edits', () {
    final bytes = GoogleTvProtocol.encodeText(
      'Hi',
      imeCounter: 7,
      fieldCounter: 3,
    );
    final reader = CodedBufferReader(bytes);
    expect(getTagFieldNumber(reader.readTag()), 21);
    final batch = CodedBufferReader(reader.readBytes());
    expect(batch.readTag(), (1 << 3) | WIRETYPE_VARINT);
    expect(batch.readInt32(), 7);
    expect(batch.readTag(), (2 << 3) | WIRETYPE_VARINT);
    expect(batch.readInt32(), 3);
    expect(batch.readTag(), (3 << 3) | WIRETYPE_LENGTH_DELIMITED);
    final edit = CodedBufferReader(batch.readBytes());
    expect(edit.readTag(), (1 << 3) | WIRETYPE_VARINT);
    expect(edit.readInt32(), 1);
    expect(edit.readTag(), (2 << 3) | WIRETYPE_LENGTH_DELIMITED);
    final field = CodedBufferReader(edit.readBytes());
    expect(field.readTag(), (1 << 3) | WIRETYPE_VARINT);
    expect(field.readInt32(), 2);
    expect(field.readTag(), (2 << 3) | WIRETYPE_VARINT);
    expect(field.readInt32(), 2);
    expect(field.readTag(), (3 << 3) | WIRETYPE_LENGTH_DELIMITED);
    expect(field.readString(), 'Hi');
  });

  test('encodes app launch requests by deep link or package', () {
    final bytes = GoogleTvProtocol.encodeLaunchApp('netflix://');
    final reader = CodedBufferReader(bytes);
    expect(getTagFieldNumber(reader.readTag()), 90);
    final request = CodedBufferReader(reader.readBytes());
    expect(request.readTag(), (1 << 3) | WIRETYPE_LENGTH_DELIMITED);
    expect(request.readString(), 'netflix://');
  });

  test('parses incoming IME key inject and show request messages', () {
    final appInfo = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, 9)
      ..writeField(12, PbFieldType.OS, 'com.google.android.youtube.tv');
    final status = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, 4)
      ..writeField(2, PbFieldType.OS, 'jazz')
      ..writeField(6, PbFieldType.OS, 'Search');
    final inject = CodedBufferWriter()
      ..writeField(1, PbFieldType.OY, appInfo.toBuffer())
      ..writeField(2, PbFieldType.OY, status.toBuffer());
    final injectMessage = (CodedBufferWriter()
          ..writeField(20, PbFieldType.OY, inject.toBuffer()))
        .toBuffer();
    final parsedInject = GoogleTvProtocol.parseIncoming(injectMessage);
    expect(parsedInject.imeActive, isTrue);
    expect(parsedInject.imeShowRequest, isFalse);
    expect(parsedInject.imeCounter, 9);
    expect(parsedInject.imeFieldCounter, 4);
    expect(parsedInject.imeLabel, 'Search');
    expect(parsedInject.imeValue, 'jazz');
    expect(parsedInject.currentAppPackage, 'com.google.android.youtube.tv');

    final show = CodedBufferWriter()
      ..writeField(2, PbFieldType.OY, status.toBuffer());
    final showMessage = (CodedBufferWriter()
          ..writeField(22, PbFieldType.OY, show.toBuffer()))
        .toBuffer();
    final parsedShow = GoogleTvProtocol.parseIncoming(showMessage);
    expect(parsedShow.imeActive, isTrue);
    expect(parsedShow.imeShowRequest, isTrue);
    expect(parsedShow.imeFieldCounter, 4);
    expect(parsedShow.imeLabel, 'Search');
  });

  test('requests IME support from the TV when connecting', () {
    expect(GoogleTvProtocol.activeFeatures & GoogleTvProtocol.featureIme,
        isNot(0));
  });
}
