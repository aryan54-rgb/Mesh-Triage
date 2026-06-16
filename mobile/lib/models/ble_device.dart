/// Represents a discovered BLE device advertising the messenger service.
class BleDevice {
  final String name;
  final String address;
  final int rssi;
  final DateTime lastSeen;

  BleDevice({
    required this.name,
    required this.address,
    required this.rssi,
    DateTime? lastSeen,
  }) : lastSeen = lastSeen ?? DateTime.now();

  String get signalStrength {
    if (rssi >= -50) return 'Excellent';
    if (rssi >= -70) return 'Good';
    if (rssi >= -85) return 'Fair';
    return 'Weak';
  }

  int get signalBars {
    if (rssi >= -50) return 4;
    if (rssi >= -65) return 3;
    if (rssi >= -80) return 2;
    if (rssi >= -90) return 1;
    return 0;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BleDevice &&
          runtimeType == other.runtimeType &&
          address == other.address;

  @override
  int get hashCode => address.hashCode;
}
