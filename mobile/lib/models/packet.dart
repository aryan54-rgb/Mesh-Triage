import 'dart:typed_data';
import 'dart:convert';
import 'dart:math';

/// Packet types — extensible for future mesh features.
enum PacketType {
  chat(1),
  sos(2),
  medical(3),
  ack(4);

  final int value;
  const PacketType(this.value);

  static PacketType fromValue(int v) {
    return PacketType.values.firstWhere(
      (e) => e.value == v,
      orElse: () => PacketType.chat,
    );
  }
}

/// BLE Messenger packet — mesh-ready binary protocol.
///
/// Byte layout:
/// ```
/// | Version (1) | PacketID (4) | Timestamp (8) | TTL (1) | Type (1) | Payload (N) |
/// ```
///
/// Header = 15 bytes. Payload = UTF-8 encoded text, max 100 characters.
class Packet {
  static const int headerSize = 15;
  static const int maxPayloadChars = 100;
  static const int currentVersion = 1;
  static const int defaultTtl = 3;

  final int version;
  final int packetId;
  final int timestamp; // Unix milliseconds
  final int ttl;
  final PacketType type;
  final String payload;

  Packet({
    this.version = currentVersion,
    int? packetId,
    int? timestamp,
    this.ttl = defaultTtl,
    this.type = PacketType.chat,
    required this.payload,
  })  : packetId = packetId ?? _generatePacketId(),
        timestamp = timestamp ?? DateTime.now().millisecondsSinceEpoch;

  static int _generatePacketId() {
    return Random().nextInt(0xFFFFFFFF);
  }

  /// Serializes this packet to raw bytes for BLE transmission.
  Uint8List serialize() {
    final payloadBytes = utf8.encode(payload);
    final totalSize = headerSize + payloadBytes.length;
    final buffer = ByteData(totalSize);

    buffer.setUint8(0, version);
    buffer.setUint32(1, packetId, Endian.big);
    buffer.setInt64(5, timestamp, Endian.big);
    buffer.setUint8(13, ttl);
    buffer.setUint8(14, type.value);

    final bytes = buffer.buffer.asUint8List();
    bytes.setRange(headerSize, totalSize, payloadBytes);

    return bytes;
  }

  /// Deserializes raw bytes received over BLE into a Packet.
  static Packet deserialize(Uint8List data) {
    if (data.length < headerSize) {
      throw FormatException(
        'Packet too short: ${data.length} bytes, minimum is $headerSize',
      );
    }

    final buffer = ByteData.sublistView(data);

    final version = buffer.getUint8(0);
    if (version != currentVersion) {
      throw FormatException(
        'Unknown packet version: $version, expected $currentVersion',
      );
    }

    final packetId = buffer.getUint32(1, Endian.big);
    final timestamp = buffer.getInt64(5, Endian.big);
    final ttl = buffer.getUint8(13);
    final type = PacketType.fromValue(buffer.getUint8(14));

    final payloadBytes = data.sublist(headerSize);
    final payload = utf8.decode(payloadBytes);

    return Packet(
      version: version,
      packetId: packetId,
      timestamp: timestamp,
      ttl: ttl,
      type: type,
      payload: payload,
    );
  }

  @override
  String toString() =>
      'Packet(v$version, id=$packetId, ts=$timestamp, ttl=$ttl, type=${type.name}, payload="$payload")';
}
