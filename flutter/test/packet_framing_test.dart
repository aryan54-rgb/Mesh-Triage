import 'package:flutter_test/flutter_test.dart';
import 'package:ble_messenger/services/packet_framing.dart';

void main() {
  test('disconnect control is distinct from data and malformed frames', () {
    expect(PacketFraming.isDisconnect(PacketFraming.disconnectFrame), isTrue);
    expect(PacketFraming.isDisconnect([0xb1, 1, 0, 0, 0, 0]), isFalse);
    expect(PacketFraming.isDisconnect([0xb1, 1, 0, 0, 0, 0, 1]), isFalse);
    expect(
      PacketFraming.isDisconnect(PacketFraming.encode([1], 0).single),
      isFalse,
    );
  });
  for (final size in [15, 20, 28, 29, 512, 527]) {
    test('reassembles $size bytes using minimum BLE MTU', () {
      final bytes = List.generate(size, (i) => i & 0xff);
      final frames = PacketFraming.encode(bytes, 65535);
      final assembler = PacketReassembler();
      expect(frames.every((frame) => frame.length <= 20), isTrue);
      for (final frame in frames.take(frames.length - 1)) {
        expect(assembler.add(frame), isNull);
      }
      expect(assembler.add(frames.last), bytes);
    });
  }
  test('rejects missing frames and recovers on a new transfer', () {
    final frames = PacketFraming.encode(List.filled(100, 42), 7);
    final assembler = PacketReassembler();
    assembler.add(frames[0]);
    expect(() => assembler.add(frames[2]), throwsFormatException);
    final next = PacketFraming.encode([1, 2, 3], 8);
    expect(assembler.add(next.single), [1, 2, 3]);
  });
  test('rejects stale, malformed and oversized transfers', () {
    var time = DateTime.utc(2026);
    final assembler = PacketReassembler(now: () => time);
    final frames = PacketFraming.encode(List.filled(527, 1), 1);
    assembler.add(frames.first);
    time = time.add(const Duration(seconds: 11));
    expect(() => assembler.add(frames[1]), throwsFormatException);
    expect(() => assembler.add([0, 1, 0, 1, 0, 1, 1]), throwsFormatException);
    expect(
      () => assembler.add([0xb1, 1, 0, 1, 0, 39, 1]),
      throwsFormatException,
    );
    expect(
      () => PacketFraming.encode(List.filled(528, 0), 1),
      throwsFormatException,
    );
  });
  test('rejects another transfer ID halfway through a message', () {
    final frames = PacketFraming.encode(List.filled(30, 1), 1);
    final assembler = PacketReassembler();
    assembler.add(frames.first);
    frames[1][3] = 2;
    expect(() => assembler.add(frames[1]), throwsFormatException);
  });
}
