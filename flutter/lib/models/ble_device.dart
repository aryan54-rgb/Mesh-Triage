class BleDeviceInfo {
  final String deviceId;
  final String name;
  final int rssi;
  final DateTime lastSeen;
  final bool connected;

  const BleDeviceInfo({
    required this.deviceId,
    required this.name,
    required this.rssi,
    required this.lastSeen,
    required this.connected,
  });

  BleDeviceInfo copyWith({
    String? deviceId,
    String? name,
    int? rssi,
    DateTime? lastSeen,
    bool? connected,
  }) {
    return BleDeviceInfo(
      deviceId: deviceId ?? this.deviceId,
      name: name ?? this.name,
      rssi: rssi ?? this.rssi,
      lastSeen: lastSeen ?? this.lastSeen,
      connected: connected ?? this.connected,
    );
  }
}
