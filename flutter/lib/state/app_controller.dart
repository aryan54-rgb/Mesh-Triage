import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/ble_device.dart';
import '../models/chat_message.dart';
import '../models/diagnostics_stats.dart';
import '../services/ble_transport_models.dart';
import '../services/ble_transport_service.dart';
import '../services/packet_codec_service.dart';

class AppController extends ChangeNotifier {
  final BleTransportService _bleTransportService;
  final PacketCodecService _packetCodecService;

  final List<BleDeviceInfo> _nearbyDevices = [];
  final List<ChatMessage> _messages = [];
  DiagnosticsStats _diagnostics = DiagnosticsStats.initial();
  String? _selectedDeviceId;
  bool _initialized = false;

  StreamSubscription<DiscoveredBleDevice>? _deviceSubscription;
  StreamSubscription<List<int>>? _incomingBytesSubscription;
  StreamSubscription<BleConnectionSnapshot>? _connectionSubscription;

  AppController({
    BleTransportService? bleTransportService,
    PacketCodecService? packetCodecService,
  })  : _bleTransportService = bleTransportService ?? BleTransportService(),
        _packetCodecService = packetCodecService ?? PacketCodecService();

  List<BleDeviceInfo> get nearbyDevices => List.unmodifiable(_nearbyDevices);
  List<ChatMessage> get messages => List.unmodifiable(_messages);
  DiagnosticsStats get diagnostics => _diagnostics;
  String? get selectedDeviceId => _selectedDeviceId;
  bool get initialized => _initialized;

  Future<void> initialize() async {
    if (_initialized) {
      return;
    }

    await _bleTransportService.initialize();

    _deviceSubscription = _bleTransportService.discoveredDevices.listen((device) {
      final index = _nearbyDevices.indexWhere((item) => item.deviceId == device.deviceId);
      final updated = BleDeviceInfo(
        deviceId: device.deviceId,
        name: device.name,
        rssi: device.rssi,
        lastSeen: device.lastSeen,
        connected: device.deviceId == _selectedDeviceId,
      );
      if (index >= 0) {
        _nearbyDevices[index] = updated;
      } else {
        _nearbyDevices.insert(0, updated);
      }
      notifyListeners();
    });

    _incomingBytesSubscription = _bleTransportService.incomingBytes.listen(_handleIncomingBytes);
    _connectionSubscription = _bleTransportService.connectionSnapshots.listen((snapshot) {
      _diagnostics = _diagnostics.copyWith(
        connectionStatus: snapshot.status,
        rssi: snapshot.rssi,
        advertising: _bleTransportService.isAdvertising,
        scanning: _bleTransportService.isScanning,
      );
      notifyListeners();
    });

    await _bleTransportService.startAdvertising(localName: 'BLE Messenger');
    await startScanning();

    _initialized = true;
    _messages.add(
      ChatMessage(
        id: 'system-init',
        direction: ChatMessageDirection.system,
        text: 'BLE Messenger ready. Advertising and scanning started.',
        timestamp: DateTime.now(),
      ),
    );
    notifyListeners();
  }

  Future<void> startScanning() async {
    await _bleTransportService.startScanning();
    _diagnostics = _diagnostics.copyWith(scanning: true);
    notifyListeners();
  }

  Future<void> connectToDevice(BleDeviceInfo device) async {
    _selectedDeviceId = device.deviceId;
    _messages.add(
      ChatMessage(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        direction: ChatMessageDirection.system,
        text: 'Connecting to ${device.name}...',
        timestamp: DateTime.now(),
      ),
    );
    notifyListeners();

    await _bleTransportService.connect(device.deviceId);

    for (var index = 0; index < _nearbyDevices.length; index++) {
      _nearbyDevices[index] = _nearbyDevices[index].copyWith(
        connected: _nearbyDevices[index].deviceId == device.deviceId,
      );
    }

    _diagnostics = _diagnostics.copyWith(
      connectionStatus: 'Connected',
      rssi: device.rssi,
    );
    _messages.add(
      ChatMessage(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        direction: ChatMessageDirection.system,
        text: 'Connected to ${device.name}.',
        timestamp: DateTime.now(),
        senderId: device.deviceId,
      ),
    );
    notifyListeners();
  }

  Future<void> disconnect() async {
    await _bleTransportService.disconnect();
    _selectedDeviceId = null;
    _diagnostics = _diagnostics.copyWith(connectionStatus: 'Disconnected', rssi: null);
    notifyListeners();
  }

  Future<void> sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return;
    }

    final response = _packetCodecService.buildPacket(messageId: DateTime.now().millisecondsSinceEpoch & 0xffffffff, payload: trimmed);
    if (!response.success || response.data == null) {
      _messages.add(
        ChatMessage(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          direction: ChatMessageDirection.system,
          text: 'FFI build failed: ${response.error}',
          timestamp: DateTime.now(),
        ),
      );
      notifyListeners();
      return;
    }

    await _bleTransportService.sendBytes(response.data!);

    _diagnostics = _diagnostics.copyWith(
      packetsSent: _diagnostics.packetsSent + 1,
      bytesSent: _diagnostics.bytesSent + response.data!.length,
    );
    _messages.add(
      ChatMessage(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        direction: ChatMessageDirection.sent,
        text: trimmed,
        timestamp: DateTime.now(),
        rawBytes: response.data,
      ),
    );
    notifyListeners();
  }

  void _handleIncomingBytes(List<int> bytes) {
    final response = _packetCodecService.parsePacket(bytes);
    if (!response.success) {
      _messages.add(
        ChatMessage(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          direction: ChatMessageDirection.system,
          text: 'FFI parse failed: ${response.error}',
          timestamp: DateTime.now(),
          rawBytes: bytes,
        ),
      );
      notifyListeners();
      return;
    }

    _diagnostics = _diagnostics.copyWith(
      packetsReceived: _diagnostics.packetsReceived + 1,
      bytesReceived: _diagnostics.bytesReceived + bytes.length,
    );

    _messages.add(
      ChatMessage(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        direction: ChatMessageDirection.received,
        text: response.payload ?? '',
        timestamp: DateTime.fromMillisecondsSinceEpoch((response.timestamp ?? DateTime.now().millisecondsSinceEpoch) * 1000),
        messageId: response.messageId,
        rawBytes: bytes,
      ),
    );
    notifyListeners();
  }

  String get rssiLabel => _diagnostics.rssi == null ? '--' : '${_diagnostics.rssi} dBm';

  @override
  void dispose() {
    _deviceSubscription?.cancel();
    _incomingBytesSubscription?.cancel();
    _connectionSubscription?.cancel();
    _bleTransportService.dispose();
    super.dispose();
  }
}
