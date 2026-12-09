import 'dart:math';

/// Fits the minimum BLE ATT payload (20 bytes), without MTU negotiation.
/// Header: magic, framing version, transfer ID (BE uint16), index, count.
class PacketFraming {
  // A reserved zero-count frame explicitly closes the application session.
  // Some Android stacks keep the central GATT connection alive after the
  // peripheral cancels its server-side connection.
  static const disconnectFrame = [0xb1, 1, 0, 0, 0, 0, 0];
  static bool isDisconnect(List<int> frame) =>
      frame.length == disconnectFrame.length &&
      List.generate(
        frame.length,
        (i) => i,
      ).every((i) => frame[i] == disconnectFrame[i]);

  static const maxPacketSize = 527;
  static const headerSize = 6;
  static const chunkSize = 14;
  static const maxFrames = 38;

  static List<List<int>> encode(List<int> packet, int transferId) {
    if (packet.isEmpty || packet.length > maxPacketSize) {
      throw const FormatException('Invalid packet size');
    }
    final count = (packet.length / chunkSize).ceil();
    return List.generate(
      count,
      (index) => [
        0xb1,
        1,
        (transferId >> 8) & 0xff,
        transferId & 0xff,
        index,
        count,
        ...packet.sublist(
          index * chunkSize,
          min((index + 1) * chunkSize, packet.length),
        ),
      ],
    );
  }
}

class PacketReassembler {
  final DateTime Function() now;
  PacketReassembler({DateTime Function()? now}) : now = now ?? DateTime.now;
  final List<int> _bytes = [];
  int? _transferId;
  int _count = 0;
  int _nextIndex = 0;
  DateTime? _lastFrame;

  void reset() {
    _bytes.clear();
    _transferId = null;
    _nextIndex = 0;
    _count = 0;
    _lastFrame = null;
  }

  List<int>? add(List<int> frame) {
    try {
      if (frame.length < 7 ||
          frame.length > 20 ||
          frame[0] != 0xb1 ||
          frame[1] != 1) {
        throw const FormatException('Invalid Bluetooth frame');
      }
      final id = frame[2] << 8 | frame[3];
      final index = frame[4];
      final count = frame[5];
      if (count < 1 ||
          count > PacketFraming.maxFrames ||
          index >= count ||
          (index < count - 1 && frame.length != 20)) {
        throw const FormatException('Invalid frame sequence');
      }
      final time = now();
      if (index == 0) {
        reset();
        _transferId = id;
        _count = count;
      } else if (_lastFrame == null ||
          time.difference(_lastFrame!) > const Duration(seconds: 10)) {
        throw const FormatException('Message transfer expired');
      }
      if (id != _transferId || index != _nextIndex || count != _count) {
        throw const FormatException('Missing or out-of-order frame');
      }
      _bytes.addAll(frame.sublist(PacketFraming.headerSize));
      if (_bytes.length > PacketFraming.maxPacketSize) {
        throw const FormatException('Message exceeds packet limit');
      }
      _nextIndex++;
      _lastFrame = time;
      if (_nextIndex == count) {
        final packet = List<int>.of(_bytes);
        reset();
        return packet;
      }
      return null;
    } on FormatException {
      reset();
      rethrow;
    }
  }
}
