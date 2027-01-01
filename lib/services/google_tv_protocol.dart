import 'dart:typed_data';

import 'package:protobuf/protobuf.dart';

enum RemoteKey {
  home(3),
  back(4),
  digit0(7),
  digit1(8),
  digit2(9),
  digit3(10),
  digit4(11),
  digit5(12),
  digit6(13),
  digit7(14),
  digit8(15),
  digit9(16),

  dpadUp(19),
  dpadDown(20),
  dpadLeft(21),
  dpadRight(22),
  dpadCenter(23),
  volumeUp(24),
  volumeDown(25),
  power(26),
  settings(176),
  menu(82),
  enter(66),
  delete(67),
  search(84),
  playPause(85),
  mediaStop(86),
  mediaNext(87),
  mediaPrevious(88),
  mediaRewind(89),
  mediaFastForward(90),
  pageUp(92),
  pageDown(93),
  mute(164),
  info(165),
  channelUp(166),
  channelDown(167),
  tvInput(178),
  programRed(183),
  programGreen(184),
  programYellow(185),
  programBlue(186),
  lastChannel(229),
  teletext(233),
  buttonA(96),
  buttonB(97),
  buttonC(98),
  buttonX(99),
  buttonY(100),
  buttonZ(101),
  buttonL1(102),
  buttonR1(103),
  buttonL2(104),
  buttonR2(105),
  buttonThumbL(106),
  buttonThumbR(107),
  buttonStart(108),
  buttonSelect(109),
  buttonMode(110),
  exit(111),
  dpadUpLeft(268),
  dpadDownLeft(269),
  dpadUpRight(270),
  dpadDownRight(271),
  allApps(284);

  const RemoteKey(this.code);

  final int code;
}

enum RemoteDirection {
  startLong(1),
  endLong(2),
  short(3);

  const RemoteDirection(this.code);

  final int code;
}

/// A parsed message received from the TV, exposing only fields the app needs.
class IncomingTvMessage {
  const IncomingTvMessage({
    this.supportedFeatures,
    this.setActive = false,
    this.pingRequest,
    this.voiceSessionId,
    this.imeActive = false,
    this.imeShowRequest = false,
    this.imeLabel,
    this.imeValue,
    this.imeCounter,
    this.imeFieldCounter,
    this.currentAppPackage,
    this.powerOn,
    this.volumeMuted,
  });

  final int? supportedFeatures;
  final bool setActive;
  final int? pingRequest;
  final int? voiceSessionId;
  final bool imeActive;
  final bool imeShowRequest;
  final String? imeLabel;
  final String? imeValue;
  final int? imeCounter;
  final int? imeFieldCounter;
  final String? currentAppPackage;
  final bool? powerOn;
  final bool? volumeMuted;
}

class GoogleTvProtocol {
  static const shortPress = RemoteDirection.short;
  static const int featurePing = 1 << 0;
  static const int featureKey = 1 << 1;
  static const int featureIme = 1 << 2;
  static const int featureVoice = 1 << 3;
  static const int featurePower = 1 << 5;
  static const int featureVolume = 1 << 6;
  static const int featureAppLink = 1 << 9;

  static const int activeFeatures = featurePing |
      featureKey |
      featureIme |
      featurePower |
      featureVolume |
      featureAppLink |
      featureVoice;

  static const int voiceChunkSize = 20 * 1024;
  static const int voiceMinChunkSize = 8 * 1024;

  static Uint8List encodeKey(
    RemoteKey key, {
    RemoteDirection direction = shortPress,
  }) {
    final keyInject = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, key.code)
      ..writeField(2, PbFieldType.O3, direction.code);

    final message = CodedBufferWriter()
      ..writeField(10, PbFieldType.OY, keyInject.toBuffer());
    return message.toBuffer();
  }

  static Uint8List encodeConfigureResponse(int features) {
    final deviceInfo = CodedBufferWriter()
      ..writeField(3, PbFieldType.O3, 1)
      ..writeField(4, PbFieldType.OS, '1')
      ..writeField(5, PbFieldType.OS, 'tvremote')
      ..writeField(6, PbFieldType.OS, '0.1.0');
    final configure = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, features)
      ..writeField(2, PbFieldType.OY, deviceInfo.toBuffer());
    return (CodedBufferWriter()
          ..writeField(1, PbFieldType.OY, configure.toBuffer()))
        .toBuffer();
  }

  static Uint8List encodeSetActiveResponse(int features) {
    final setActive = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, features);
    return (CodedBufferWriter()
          ..writeField(2, PbFieldType.OY, setActive.toBuffer()))
        .toBuffer();
  }

  static Uint8List encodePingResponse(int val1) {
    final ping = CodedBufferWriter()..writeField(1, PbFieldType.O3, val1);
    return (CodedBufferWriter()..writeField(9, PbFieldType.OY, ping.toBuffer()))
        .toBuffer();
  }

  static Uint8List encodeVoiceBegin(int sessionId) {
    final begin = CodedBufferWriter()..writeField(1, PbFieldType.O3, sessionId);
    return (CodedBufferWriter()
          ..writeField(30, PbFieldType.OY, begin.toBuffer()))
        .toBuffer();
  }

  static Uint8List encodeVoicePayload(int sessionId, Uint8List samples) {
    final payload = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, sessionId)
      ..writeField(2, PbFieldType.OY, samples);
    return (CodedBufferWriter()
          ..writeField(31, PbFieldType.OY, payload.toBuffer()))
        .toBuffer();
  }

  static Uint8List encodeVoiceEnd(int sessionId) {
    final end = CodedBufferWriter()..writeField(1, PbFieldType.O3, sessionId);
    return (CodedBufferWriter()..writeField(32, PbFieldType.OY, end.toBuffer()))
        .toBuffer();
  }

  /// Inserts [text] into the focused TV text field via the IME batch edit API.
  static Uint8List encodeText(
    String text, {
    required int imeCounter,
    required int fieldCounter,
  }) {
    final imeObject = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, text.length)
      ..writeField(2, PbFieldType.O3, text.length)
      ..writeField(3, PbFieldType.OS, text);
    final editInfo = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, 1)
      ..writeField(2, PbFieldType.OY, imeObject.toBuffer());
    final batchEdit = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, imeCounter)
      ..writeField(2, PbFieldType.O3, fieldCounter)
      ..writeField(3, PbFieldType.OY, editInfo.toBuffer());
    return (CodedBufferWriter()
          ..writeField(21, PbFieldType.OY, batchEdit.toBuffer()))
        .toBuffer();
  }

  /// Launches an app by package name or deep link through Remote v2.
  static Uint8List encodeLaunchApp(String appLinkOrPackage) {
    final request = CodedBufferWriter()
      ..writeField(1, PbFieldType.OS, appLinkOrPackage);
    return (CodedBufferWriter()
          ..writeField(90, PbFieldType.OY, request.toBuffer()))
        .toBuffer();
  }

  /// Parses the handful of server fields used by the remote client.
  static IncomingTvMessage parseIncoming(Uint8List message) {
    int? supportedFeatures;
    var setActive = false;
    int? pingRequest;
    int? voiceSessionId;
    var imeActive = false;
    var imeShowRequest = false;
    String? imeLabel;
    String? imeValue;
    int? imeCounter;
    int? imeFieldCounter;
    String? currentAppPackage;
    bool? powerOn;
    bool? volumeMuted;

    final reader = CodedBufferReader(message);
    while (!reader.isAtEnd()) {
      final tag = reader.readTag();
      final field = getTagFieldNumber(tag);
      if (getTagWireType(tag) != WIRETYPE_LENGTH_DELIMITED) {
        reader.skipField(tag);
        continue;
      }
      final nested = reader.readBytes();
      switch (field) {
        case 1:
          supportedFeatures = _readInt32Field(nested, 1) ?? activeFeatures;
        case 2:
          setActive = true;
        case 8:
          pingRequest = _readInt32Field(nested, 1) ?? 0;
        case 20:
          imeActive = true;
          final appInfo = _readBytesField(nested, 1);
          if (appInfo != null) {
            imeCounter = _readInt32Field(appInfo, 1) ?? imeCounter;
            currentAppPackage =
                _readStringField(appInfo, 12) ?? currentAppPackage;
          }
          final status = _readBytesField(nested, 2);
          if (status != null) {
            final parsed = _parseTextFieldStatus(status);
            imeFieldCounter = parsed.counter ?? imeFieldCounter;
            imeLabel = parsed.label ?? imeLabel;
            imeValue = parsed.value ?? imeValue;
          }
        case 21:
          imeCounter = _readInt32Field(nested, 1) ?? imeCounter;
          imeFieldCounter = _readInt32Field(nested, 2) ?? imeFieldCounter;
        case 22:
          imeActive = true;
          imeShowRequest = true;
          final status =
              _readBytesField(nested, 2) ?? _readBytesField(nested, 1);
          if (status != null) {
            final parsed = _parseTextFieldStatus(status);
            imeFieldCounter = parsed.counter ?? imeFieldCounter;
            imeLabel = parsed.label ?? imeLabel;
            imeValue = parsed.value ?? imeValue;
          }
        case 30:
          voiceSessionId = _readInt32Field(nested, 1);
        case 40:
          // Proto3 may omit an explicit false inside a status message.
          powerOn = (_readInt32Field(nested, 1) ?? 0) != 0;
        case 50:
          volumeMuted = (_readInt32Field(nested, 8) ?? 0) != 0;
      }
    }

    return IncomingTvMessage(
      supportedFeatures: supportedFeatures,
      setActive: setActive,
      pingRequest: pingRequest,
      voiceSessionId: voiceSessionId,
      imeActive: imeActive,
      imeShowRequest: imeShowRequest,
      imeLabel: imeLabel,
      imeValue: imeValue,
      imeCounter: imeCounter,
      imeFieldCounter: imeFieldCounter,
      currentAppPackage: currentAppPackage,
      powerOn: powerOn,
      volumeMuted: volumeMuted,
    );
  }

  static ({int? counter, String? value, String? label}) _parseTextFieldStatus(
    Uint8List status,
  ) {
    return (
      counter: _readInt32Field(status, 1),
      value: _readStringField(status, 2),
      label: _readStringField(status, 6),
    );
  }

  static int? _readInt32Field(Uint8List message, int wantedField) {
    final reader = CodedBufferReader(message);
    while (!reader.isAtEnd()) {
      final tag = reader.readTag();
      if (getTagFieldNumber(tag) == wantedField &&
          getTagWireType(tag) == WIRETYPE_VARINT) {
        return reader.readInt32();
      }
      if (!reader.skipField(tag)) break;
    }
    return null;
  }

  static String? _readStringField(Uint8List message, int wantedField) {
    final reader = CodedBufferReader(message);
    while (!reader.isAtEnd()) {
      final tag = reader.readTag();
      if (getTagFieldNumber(tag) == wantedField &&
          getTagWireType(tag) == WIRETYPE_LENGTH_DELIMITED) {
        return reader.readString();
      }
      if (!reader.skipField(tag)) break;
    }
    return null;
  }

  static Uint8List? _readBytesField(Uint8List message, int wantedField) {
    final reader = CodedBufferReader(message);
    while (!reader.isAtEnd()) {
      final tag = reader.readTag();
      if (getTagFieldNumber(tag) == wantedField &&
          getTagWireType(tag) == WIRETYPE_LENGTH_DELIMITED) {
        return reader.readBytes();
      }
      if (!reader.skipField(tag)) break;
    }
    return null;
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
