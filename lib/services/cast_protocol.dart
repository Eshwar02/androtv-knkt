import 'dart:convert';
import 'dart:typed_data';

import 'package:protobuf/protobuf.dart';

class CastMessage {
  const CastMessage({
    required this.sourceId,
    required this.destinationId,
    required this.namespace,
    this.payloadUtf8,
    this.payloadBinary,
  });

  final String sourceId;
  final String destinationId;
  final String namespace;
  final String? payloadUtf8;
  final Uint8List? payloadBinary;

  Map<String, dynamic>? get jsonPayload {
    final payload = payloadUtf8;
    if (payload == null) return null;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Not every Cast namespace uses JSON payloads.
    }
    return null;
  }
}

/// Google Cast v2 message framing and protobuf encoding.
///
/// CastMessage protobuf fields:
/// 1 protocol_version, 2 source_id, 3 destination_id, 4 namespace,
/// 5 payload_type, 6 payload_utf8, 7 payload_binary.
class CastProtocol {
  static const int protocolVersion = 0;
  static const int payloadTypeString = 0;
  static const int payloadTypeBinary = 1;

  static const String connectionNamespace =
      'urn:x-cast:com.google.cast.tp.connection';
  static const String heartbeatNamespace =
      'urn:x-cast:com.google.cast.tp.heartbeat';
  static const String receiverNamespace =
      'urn:x-cast:com.google.cast.receiver';
  static const String mediaNamespace = 'urn:x-cast:com.google.cast.media';
  static const String defaultMediaReceiverAppId = 'CC1AD845';

  static Uint8List encodeMessage(CastMessage message) {
    final writer = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, protocolVersion)
      ..writeField(2, PbFieldType.OS, message.sourceId)
      ..writeField(3, PbFieldType.OS, message.destinationId)
      ..writeField(4, PbFieldType.OS, message.namespace)
      ..writeField(
        5,
        PbFieldType.O3,
        message.payloadBinary != null
            ? payloadTypeBinary
            : payloadTypeString,
      );
    if (message.payloadBinary != null) {
      writer.writeField(7, PbFieldType.OY, message.payloadBinary);
    } else {
      writer.writeField(6, PbFieldType.OS, message.payloadUtf8 ?? '');
    }
    return writer.toBuffer();
  }

  /// Encodes a CastMessage with the 4-byte big-endian length prefix.
  static Uint8List frame(CastMessage message) {
    final body = encodeMessage(message);
    final result = Uint8List(4 + body.length);
    ByteData.sublistView(result).setUint32(0, body.length, Endian.big);
    result.setRange(4, result.length, body);
    return result;
  }

  static CastMessage parseMessage(Uint8List bytes) {
    final reader = CodedBufferReader(bytes);
    var sourceId = '';
    var destinationId = '';
    var namespace = '';
    String? payloadUtf8;
    Uint8List? payloadBinary;

    while (!reader.isAtEnd()) {
      final tag = reader.readTag();
      final field = getTagFieldNumber(tag);
      switch (field) {
        case 2:
          sourceId = reader.readString();
        case 3:
          destinationId = reader.readString();
        case 4:
          namespace = reader.readString();
        case 6:
          payloadUtf8 = reader.readString();
        case 7:
          payloadBinary = reader.readBytes();
        default:
          reader.skipField(tag);
      }
    }

    return CastMessage(
      sourceId: sourceId,
      destinationId: destinationId,
      namespace: namespace,
      payloadUtf8: payloadUtf8,
      payloadBinary: payloadBinary,
    );
  }

  static Stream<CastMessage> decodeFrames(Stream<List<int>> source) async* {
    var buffer = <int>[];

    await for (final chunk in source) {
      buffer.addAll(chunk);
      while (buffer.length >= 4) {
        final length = (buffer[0] << 24) |
            (buffer[1] << 16) |
            (buffer[2] << 8) |
            buffer[3];
        if (length < 0 || length > 1024 * 1024) {
          throw const FormatException('Invalid Cast message length.');
        }
        final frameEnd = 4 + length;
        if (buffer.length < frameEnd) break;
        yield parseMessage(
          Uint8List.fromList(buffer.sublist(4, frameEnd)),
        );
        buffer = buffer.sublist(frameEnd);
      }
    }

    if (buffer.isNotEmpty) {
      throw const FormatException('Cast connection closed mid-message.');
    }
  }
}
