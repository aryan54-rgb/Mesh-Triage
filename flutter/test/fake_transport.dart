import 'dart:async';
import 'package:ble_messenger/services/ble_transport_service.dart';
import 'package:ble_messenger/services/ble_transport_models.dart';

class FakeTransport extends BleTransportService {
  final incoming = StreamController<List<int>>.broadcast();
  final devices = StreamController<DiscoveredBleDevice>.broadcast();
  final connections = StreamController<BleConnectionSnapshot>.broadcast();
  final failures = StreamController<String>.broadcast();
  final List<List<int>> sent = [];
  bool advertising = false, scanning = false;
  bool failSend = false;
  String? startupError;
  @override
  Stream<List<int>> get incomingBytes => incoming.stream;
  @override
  Stream<DiscoveredBleDevice> get discoveredDevices => devices.stream;
  @override
  Stream<BleConnectionSnapshot> get connectionSnapshots => connections.stream;
  @override
  Stream<String> get errors => failures.stream;
  @override
  bool get isAdvertising => advertising;
  @override
  bool get isScanning => scanning;
  @override
  Future<void> initialize() async {
    if (startupError != null) throw StateError(startupError!);
  }

  @override
  Future<void> startAdvertising({required String localName}) async {
    advertising = true;
  }

  @override
  Future<void> startScanning() async {
    scanning = true;
  }

  @override
  Future<void> stopScanning() async {
    scanning = false;
  }

  @override
  Future<void> connect(String deviceId) async {
    connections.add(BleConnectionSnapshot(
        status: 'Connected', rssi: -50, connected: true, deviceId: deviceId));
  }

  @override
  Future<void> disconnect() async {
    connections.add(const BleConnectionSnapshot(
        status: 'Disconnected', rssi: null, connected: false));
  }

  @override
  Future<void> sendBytes(List<int> bytes) async {
    if (failSend) throw StateError('Link lost');
    sent.add(bytes);
  }

  @override
  Future<void> dispose() async {
    await incoming.close();
    await devices.close();
    await connections.close();
    await failures.close();
  }
}
