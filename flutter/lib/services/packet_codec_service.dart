import '../ffi/ble_packet.dart' as ble_packet;

class PacketCodecService {
  ble_packet.BuildPacketResponse buildPacket(
      {required int messageId, required String payload}) {
    return ble_packet.buildPacket(messageId, payload);
  }

  ble_packet.ParsePacketResponse parsePacket(List<int> data) {
    return ble_packet.parsePacket(data);
  }
}
