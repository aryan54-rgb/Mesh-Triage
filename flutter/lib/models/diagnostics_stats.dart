class DiagnosticsStats {
  final int packetsSent;
  final int packetsReceived;
  final int bytesSent;
  final int bytesReceived;
  final String connectionStatus;
  final int? rssi;
  final bool advertising;
  final bool scanning;

  const DiagnosticsStats({
    required this.packetsSent,
    required this.packetsReceived,
    required this.bytesSent,
    required this.bytesReceived,
    required this.connectionStatus,
    required this.rssi,
    required this.advertising,
    required this.scanning,
  });

  factory DiagnosticsStats.initial() {
    return const DiagnosticsStats(
      packetsSent: 0,
      packetsReceived: 0,
      bytesSent: 0,
      bytesReceived: 0,
      connectionStatus: 'Idle',
      rssi: null,
      advertising: false,
      scanning: false,
    );
  }

  DiagnosticsStats copyWith({
    int? packetsSent,
    int? packetsReceived,
    int? bytesSent,
    int? bytesReceived,
    String? connectionStatus,
    int? rssi,
    bool clearRssi = false,
    bool? advertising,
    bool? scanning,
  }) {
    return DiagnosticsStats(
      packetsSent: packetsSent ?? this.packetsSent,
      packetsReceived: packetsReceived ?? this.packetsReceived,
      bytesSent: bytesSent ?? this.bytesSent,
      bytesReceived: bytesReceived ?? this.bytesReceived,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      rssi: clearRssi ? null : rssi ?? this.rssi,
      advertising: advertising ?? this.advertising,
      scanning: scanning ?? this.scanning,
    );
  }
}
