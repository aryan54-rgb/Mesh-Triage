class DiscoveredBleDevice {
  final String deviceId;
  final String name;
  final int rssi;
  final DateTime lastSeen;

  const DiscoveredBleDevice({
    required this.deviceId,
    required this.name,
    required this.rssi,
    required this.lastSeen,
  });
}

class BleConnectionSnapshot {
  final String status;
  final int? rssi;
  final bool connected;
  final String? deviceId;

  const BleConnectionSnapshot({
    required this.status,
    required this.rssi,
    required this.connected,
    this.deviceId,
  });
}
