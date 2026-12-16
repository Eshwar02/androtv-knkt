import 'dart:typed_data';

import 'package:protobuf/protobuf.dart';

class GoogleTvPairingProtocol {
  static const protocolVersion = 2;
  static const statusOk = 200;
  static const pairingRequestField = 10;
  static const pairingRequestAckField = 11;
  static const optionsField = 20;
  static const configurationField = 30;
  static const configurationAckField = 31;
  static const secretField = 40;
  static const secretAckField = 41;

  static Uint8List pairingRequest(String clientName) {
    final request = CodedBufferWriter()
      ..writeField(1, PbFieldType.OS, 'atvremote')
      ..writeField(2, PbFieldType.OS, clientName);
    return _outerMessage(pairingRequestField, request.toBuffer());
  }

  static Uint8List options() {
    final encoding = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, 3)
      ..writeField(2, PbFieldType.OU3, 6);
    final options = CodedBufferWriter()
      ..writeField(1, PbFieldType.PY, [encoding.toBuffer()])
      ..writeField(3, PbFieldType.O3, 1);
    return _outerMessage(optionsField, options.toBuffer());
  }

  static Uint8List configuration() {
    final encoding = CodedBufferWriter()
      ..writeField(1, PbFieldType.O3, 3)
      ..writeField(2, PbFieldType.OU3, 6);
    final configuration = CodedBufferWriter()
      ..writeField(1, PbFieldType.OY, encoding.toBuffer())
      ..writeField(2, PbFieldType.O3, 1);
    return _outerMessage(configurationField, configuration.toBuffer());
  }

  static Uint8List secret(Uint8List value) {
    final secret = CodedBufferWriter()..writeField(1, PbFieldType.OY, value);
    return _outerMessage(secretField, secret.toBuffer());
  }

  static PairingResponse parseResponse(Uint8List message) {
    final reader = CodedBufferReader(message);
    var status = statusOk;
    final fields = <int>{};

    while (!reader.isAtEnd()) {
      final tag = reader.readTag();
      final fieldNumber = tag >> 3;
      if (fieldNumber == 2) {
        status = reader.readEnum();
      } else {
        fields.add(fieldNumber);
        reader.skipField(tag);
      }
    }

    return PairingResponse(status: status, fields: fields);
  }

  static Uint8List _outerMessage(int fieldNumber, Uint8List payload) {
    final message = CodedBufferWriter()
      ..writeField(1, PbFieldType.OU3, protocolVersion)
      ..writeField(2, PbFieldType.O3, statusOk)
      ..writeField(fieldNumber, PbFieldType.OY, payload);
    return message.toBuffer();
  }
}

class PairingResponse {
  const PairingResponse({required this.status, required this.fields});

  final int status;
  final Set<int> fields;
}