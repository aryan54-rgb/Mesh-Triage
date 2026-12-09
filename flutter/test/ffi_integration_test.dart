import 'package:flutter_test/flutter_test.dart';
import 'package:ble_messenger/ffi/ble_packet.dart';

// Set BLE_PACKET_LIBRARY to the desktop shared library before running this test.
void main() {
  test('real Go library round-trips Unicode, empty payloads, and max ID', () {
    for (final payload in ['', 'Hello', 'नमस्ते 🌍', 'a' * 512]) {
      final built = buildPacket(0xffffffff, payload);
      expect(built.success, isTrue, reason: built.error);
      final parsed = parsePacket(built.data!);
      expect(parsed.success, isTrue, reason: parsed.error);
      expect(parsed.payload ?? '', payload);
      expect(parsed.messageId, 0xffffffff);
      expect(parsed.version, 1);
    }
  });
  test('real bridge rejects oversized UTF-8 and malformed packets', () {
    expect(buildPacket(1, '🌍' * 129).success, isFalse);
    expect(buildPacket(1, 'a' * 513).success, isFalse);
    expect(parsePacket([1, 2]).success, isFalse);
    final bytes = buildPacket(1, 'hello').data!;
    bytes[14] = 100;
    expect(parsePacket(bytes).success, isFalse);
  });
}
