import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:ble_messenger/models/packet.dart';

void main() {
  group('Packet serialization', () {
    test('round-trip serialize/deserialize preserves all fields', () {
      final original = Packet(
        packetId: 42,
        timestamp: 1718500000000,
        ttl: 3,
        type: PacketType.chat,
        payload: 'Hello World',
      );

      final bytes = original.serialize();
      final decoded = Packet.deserialize(bytes);

      expect(decoded.version, equals(1));
      expect(decoded.packetId, equals(42));
      expect(decoded.timestamp, equals(1718500000000));
      expect(decoded.ttl, equals(3));
      expect(decoded.type, equals(PacketType.chat));
      expect(decoded.payload, equals('Hello World'));
    });

    test('header size is 15 bytes', () {
      final packet = Packet(payload: '');
      final bytes = packet.serialize();
      expect(bytes.length, equals(Packet.headerSize));
    });

    test('payload is UTF-8 encoded after header', () {
      final packet = Packet(payload: 'Hi');
      final bytes = packet.serialize();
      // 'H' = 0x48, 'i' = 0x69
      expect(bytes[Packet.headerSize], equals(0x48));
      expect(bytes[Packet.headerSize + 1], equals(0x69));
    });

    test('throws on truncated data', () {
      expect(
        () => Packet.deserialize(Uint8List(5)),
        throwsFormatException,
      );
    });

    test('throws on wrong version', () {
      final bytes = Uint8List(15);
      bytes[0] = 99; // bad version
      expect(
        () => Packet.deserialize(bytes),
        throwsFormatException,
      );
    });
  });
}
