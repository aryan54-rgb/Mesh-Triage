import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';

import '../config/ble_constants.dart';
import 'ble_transport_models.dart';

class BleTransportService {
  static const String serviceUuid = '12345678-1234-1234-1234-1234567890ab';
  static const String characteristicUuid = '87654321-4321-4321-4321-ba0987654321';

  final FlutterBlePeripheral _peripheral = FlutterBlePeripheral();

  final StreamController<List<int>> _incomingBytesController = StreamController<List<int>>.broadcast();
  final StreamController<DiscoveredBleDevice> _discoveredDeviceController = StreamController<DiscoveredBleDevice>.broadcast();
  final StreamController<BleConnectionSnapshot> _connectionController = StreamController<BleConnectionSnapshot>.broadcast();

  BluetoothDevice? _connectedDevice;
  BluetoothCharacteristic? _writeCharacteristic;
  StreamSubscription<List<ScanResult>>? _scanSubscription;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  Timer? _rssiTimer;
  StreamSubscription<List<int>>? _notificationSubscription;

  bool _advertising = false;
  bool _scanning = false;

  Stream<List<int>> get incomingBytes => _incomingBytesController.stream;
  Stream<DiscoveredBleDevice> get discoveredDevices => _discoveredDeviceController.stream;
  Stream<BleConnectionSnapshot> get connectionSnapshots => _connectionController.stream;

  bool get isAdvertising => _advertising;
  bool get isScanning => _scanning;

  Future<void> initialize() async {
    await FlutterBluePlus.setLogLevel(LogLevel.warning, color: false);
  }

  Future<void> startAdvertising({required String localName}) async {
    try {
      await _peripheral.start(
        advertiseData: AdvertiseData(
          includeDeviceName: true,
          localName: localName,
          serviceUuids: const [BleConstants.serviceUuid],
        ),
        advertiseSettings: AdvertiseSettings(
          advertiseMode: AdvertiseMode.advertiseModeBalanced,
          txPowerLevel: AdvertiseTxPower.advertiseTxPowerMedium,
          connectable: true,
          timeout: 0,
        ),
      );
      _advertising = true;
      _connectionController.add(const BleConnectionSnapshot(status: 'Advertising', rssi: null, connected: false));
    } catch (error) {
      debugPrint('Failed to start advertising: $error');
      _advertising = false;
      rethrow;
    }
  }

  Future<void> stopAdvertising() async {
    try {
      await _peripheral.stop();
    } catch (_) {
      // Ignore stop failures so teardown stays safe.
    } finally {
      _advertising = false;
    }
  }

  Future<void> startScanning() async {
    if (_scanning) {
      return;
    }
    _scanning = true;
    await FlutterBluePlus.startScan(
      timeout: const Duration(seconds: 8),
      withServices: [Guid(BleConstants.serviceUuid)],
    );
    _scanSubscription ??= FlutterBluePlus.scanResults.listen((results) {
      for (final result in results) {
        final deviceName = result.device.platformName.isNotEmpty ? result.device.platformName : result.device.remoteId.str;
        _discoveredDeviceController.add(
          DiscoveredBleDevice(
            deviceId: result.device.remoteId.str,
            name: deviceName,
            rssi: result.rssi,
            lastSeen: DateTime.now(),
          ),
        );
      }
    });
  }

  Future<void> stopScanning() async {
    if (!_scanning) {
      return;
    }
    _scanning = false;
    await FlutterBluePlus.stopScan();
    await _scanSubscription?.cancel();
    _scanSubscription = null;
  }

  Future<void> connect(String deviceId) async {
    final device = BluetoothDevice.fromId(deviceId);
    _connectedDevice = device;
    _connectionSubscription?.cancel();
    _rssiTimer?.cancel();
    _notificationSubscription?.cancel();

    await device.connect(
      license: License.nonprofit,
      autoConnect: false,
      timeout: const Duration(seconds: 12),
    );
    _connectionSubscription = device.connectionState.listen((state) {
      _connectionController.add(
        BleConnectionSnapshot(
          status: state == BluetoothConnectionState.connected ? 'Connected' : state.toString(),
          rssi: null,
          connected: state == BluetoothConnectionState.connected,
        ),
      );
    });

    _rssiTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      try {
        final rssi = await device.readRssi();
        _connectionController.add(
          BleConnectionSnapshot(
            status: 'Connected',
            rssi: rssi,
            connected: true,
          ),
        );
      } catch (error) {
        debugPrint('RSSI refresh failed: $error');
      }
    });

    final services = await device.discoverServices();
    for (final service in services) {
      if (service.uuid.str.toLowerCase() != BleConstants.serviceUuid) {
        continue;
      }
      for (final characteristic in service.characteristics) {
        if (characteristic.uuid.str.toLowerCase() != BleConstants.characteristicUuid) {
          continue;
        }
        _writeCharacteristic = characteristic;
        await characteristic.setNotifyValue(true);
        _notificationSubscription = characteristic.lastValueStream.listen((value) {
          _incomingBytesController.add(value);
        });
      }
    }
  }

  Future<void> disconnect() async {
    await _notificationSubscription?.cancel();
    _notificationSubscription = null;
    _rssiTimer?.cancel();
    _rssiTimer = null;
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    if (_connectedDevice != null) {
      await _connectedDevice!.disconnect();
      _connectedDevice = null;
    }
    _writeCharacteristic = null;
    _connectionController.add(const BleConnectionSnapshot(status: 'Disconnected', rssi: null, connected: false));
  }

  Future<void> sendBytes(List<int> bytes) async {
    final characteristic = _writeCharacteristic;
    if (characteristic == null) {
      throw StateError('No writable characteristic is available. Connect to a device first.');
    }
    await characteristic.write(bytes, withoutResponse: false);
  }

  Future<void> dispose() async {
    await stopScanning();
    await stopAdvertising();
    await disconnect();
    await _incomingBytesController.close();
    await _discoveredDeviceController.close();
    await _connectionController.close();
  }
}
