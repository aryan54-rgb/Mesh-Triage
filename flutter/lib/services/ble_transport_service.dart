import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../config/ble_constants.dart';
import 'ble_transport_models.dart';
import 'packet_framing.dart';

class BleTransportService {
  static const _native = MethodChannel('ble_messenger/peripheral');
  static const _events = EventChannel('ble_messenger/peripheral_events');
  final _incoming = StreamController<List<int>>.broadcast();
  final _devices = StreamController<DiscoveredBleDevice>.broadcast();
  final _connections = StreamController<BleConnectionSnapshot>.broadcast();
  final _errors = StreamController<String>.broadcast();
  final _reassembler = PacketReassembler();
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  BluetoothDevice? _central;
  BluetoothCharacteristic? _characteristic;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  StreamSubscription<List<int>>? _notificationSubscription;
  Timer? _rssiTimer;
  String? _peerId;
  String _status = 'Idle';
  int? _rssi;
  bool _ready = false, _advertising = false, _scanning = false;
  bool _connecting = false,
      _sending = false,
      _disposed = false,
      _initialized = false;
  int _transferId = 0;
  Future<void>? _disconnecting;

  Stream<List<int>> get incomingBytes => _incoming.stream;
  Stream<DiscoveredBleDevice> get discoveredDevices => _devices.stream;
  Stream<BleConnectionSnapshot> get connectionSnapshots => _connections.stream;
  Stream<String> get errors => _errors.stream;
  bool get isAdvertising => _advertising;
  bool get isScanning => _scanning;
  bool get isConnected => _ready;

  void _snapshot() {
    if (!_disposed) {
      _connections.add(
        BleConnectionSnapshot(
          status: _status,
          rssi: _rssi,
          connected: _ready,
          deviceId: _peerId,
        ),
      );
    }
  }

  void _error(Object error) {
    if (!_disposed) {
      _errors.add(
        error is PlatformException
            ? error.message ?? error.code
            : error.toString(),
      );
    }
  }

  Future<void> initialize() async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Bluetooth messaging requires an Android phone.');
    }
    if (_initialized) return;
    await _native.invokeMethod<void>('prepare');
    await FlutterBluePlus.setLogLevel(LogLevel.warning, color: false);
    _subscriptions.add(
      _events.receiveBroadcastStream().listen(
        _handleNativeEvent,
        onError: _error,
      ),
    );
    _subscriptions.add(
      FlutterBluePlus.isScanning.listen((active) {
        _scanning = active;
        _snapshot();
      }),
    );
    _subscriptions.add(
      FlutterBluePlus.onScanResults.listen((results) {
        for (final result in results) {
          final name = result.advertisementData.advName.isNotEmpty
              ? result.advertisementData.advName
              : result.device.platformName;
          _devices.add(
            DiscoveredBleDevice(
              deviceId: result.device.remoteId.str,
              name: name.isEmpty
                  ? 'BLE Messenger (${result.device.remoteId.str})'
                  : name,
              rssi: result.rssi,
              lastSeen: DateTime.now(),
            ),
          );
        }
      }, onError: _error),
    );
    _subscriptions.add(
      FlutterBluePlus.adapterState.listen((state) {
        if (state == BluetoothAdapterState.off) {
          _advertising = false;
          _scanning = false;
          _error('Bluetooth is off. Turn it on and tap Retry.');
          unawaited(disconnect().catchError(_error));
        }
      }),
    );
    _initialized = true;
  }

  Future<void> startAdvertising({required String localName}) async {
    await _native.invokeMethod<void>('prepare');
    await _native.invokeMethod<void>('start');
    if (!_ready) _status = 'Ready';
    _snapshot();
  }

  void _handleNativeEvent(dynamic raw) {
    if (_disposed) return;
    final event = Map<String, dynamic>.from(raw as Map);
    switch (event['type']) {
      case 'advertising':
        _advertising = event['active'] == true;
        _snapshot();
      case 'connection':
        if (_central != null || _connecting) return;
        if (event['connected'] == true) {
          _peerId = event['deviceId'] as String;
          _ready = true;
          _status = 'Connected';
          _reassembler.reset();
          unawaited(stopScanning().catchError(_error));
        } else {
          _clearLink();
        }
        _snapshot();
      case 'frame':
        if (_central == null && _ready && event['deviceId'] == _peerId) {
          _receive(List<int>.from(event['bytes'] as List));
        }
      case 'error':
        _error(event['message'] as String);
    }
  }

  void _receive(List<int> frame) {
    if (PacketFraming.isDisconnect(frame)) {
      unawaited(_beginDisconnect(notifyPeer: false).catchError(_error));
      return;
    }
    try {
      final packet = _reassembler.add(frame);
      if (packet != null) _incoming.add(packet);
    } on FormatException catch (error) {
      _error(error.message);
    }
  }

  Future<void> startScanning() async {
    if (_scanning || _ready || _connecting) return;
    await FlutterBluePlus.startScan(
      timeout: const Duration(seconds: 10),
      withServices: [Guid(BleConstants.serviceUuid)],
    );
  }

  Future<void> stopScanning() async {
    await FlutterBluePlus.stopScan();
    _scanning = false;
    _snapshot();
  }

  Future<void> connect(String deviceId) async {
    if (_connecting || _ready) {
      throw StateError('Disconnect the current peer first.');
    }
    _connecting = true;
    _status = 'Connecting';
    _snapshot();
    try {
      await stopScanning();
      await _native.invokeMethod<void>('centralMode', {'enabled': true});
      final device = BluetoothDevice.fromId(deviceId);
      _central = device;
      await device.connect(
        license: License.nonprofit,
        autoConnect: false,
        mtu: null,
        timeout: const Duration(seconds: 15),
      );
      _connectionSubscription = device.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected &&
            _central == device) {
          unawaited(disconnect().catchError(_error));
        }
      });
      final services = await device.discoverServices();
      for (final service in services) {
        if (service.uuid.str.toLowerCase() != BleConstants.serviceUuid) {
          continue;
        }
        for (final value in service.characteristics) {
          if (value.uuid.str.toLowerCase() == BleConstants.characteristicUuid &&
              value.properties.write &&
              value.properties.indicate) {
            _characteristic = value;
          }
        }
      }
      final characteristic = _characteristic;
      if (characteristic == null) {
        throw StateError('Peer does not provide the BLE Messenger service.');
      }
      _notificationSubscription = characteristic.onValueReceived.listen(
        _receive,
        onError: _error,
      );
      await characteristic.setNotifyValue(true);
      if (_central != device || !device.isConnected) {
        throw StateError('Peer disconnected during setup.');
      }
      _peerId = deviceId;
      _ready = true;
      _status = 'Connected';
      _rssiTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
        try {
          final rssi = await device.readRssi();
          if (_central == device && _ready) {
            _rssi = rssi;
            _snapshot();
          }
        } catch (_) {
          /* Connection stream handles link loss. */
        }
      });
    } catch (_) {
      await disconnect();
      rethrow;
    } finally {
      _connecting = false;
      _snapshot();
    }
  }

  void _clearLink() {
    _ready = false;
    _peerId = null;
    _rssi = null;
    _status = 'Disconnected';
    _reassembler.reset();
  }

  Future<void> disconnect() => _beginDisconnect(notifyPeer: true);

  Future<void> _beginDisconnect({required bool notifyPeer}) =>
      _disconnecting ??= _disconnect(
        notifyPeer: notifyPeer,
      ).whenComplete(() => _disconnecting = null);

  Future<void> _disconnect({required bool notifyPeer}) async {
    if (notifyPeer && _ready && !_sending) {
      try {
        if (_central != null && _characteristic != null) {
          await _characteristic!.write(
            PacketFraming.disconnectFrame,
            withoutResponse: false,
            timeout: 2,
          );
        } else if (_peerId != null) {
          await _native
              .invokeMethod<void>('sendFrame', {
                'deviceId': _peerId,
                'bytes': Uint8List.fromList(PacketFraming.disconnectFrame),
              })
              .timeout(const Duration(seconds: 2));
        }
      } catch (_) {
        // Link loss must never prevent local cleanup.
      }
    }
    _rssiTimer?.cancel();
    _rssiTimer = null;
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    await _notificationSubscription?.cancel();
    _notificationSubscription = null;
    final device = _central;
    _central = null;
    _characteristic = null;
    _clearLink();
    _snapshot();
    try {
      await device?.disconnect();
    } catch (error) {
      _error(error);
    }
    try {
      await _native.invokeMethod<void>('disconnect');
      await _native.invokeMethod<void>('centralMode', {'enabled': false});
    } catch (error) {
      _error(error);
    }
  }

  Future<void> sendBytes(List<int> bytes) async {
    if (!_ready) throw StateError('Connect to a nearby phone first.');
    if (_sending) throw StateError('A message is already being sent.');
    _sending = true;
    final peer = _peerId;
    try {
      for (final frame in PacketFraming.encode(bytes, _transferId++ & 0xffff)) {
        if (!_ready || peer != _peerId) {
          throw StateError('Peer disconnected during sending.');
        }
        if (_central != null) {
          await _characteristic!.write(
            frame,
            withoutResponse: false,
            timeout: 10,
          );
        } else {
          await _native.invokeMethod<void>('sendFrame', {
            'deviceId': peer,
            'bytes': Uint8List.fromList(frame),
          });
        }
      }
    } catch (_) {
      // Disconnect after an incomplete transfer so late ACKs cannot acknowledge a new message.
      await disconnect();
      rethrow;
    } finally {
      _sending = false;
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    await disconnect();
    if (_initialized) {
      await stopScanning();
      await _native.invokeMethod<void>('stop');
    }
    _disposed = true;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _incoming.close();
    await _devices.close();
    await _connections.close();
    await _errors.close();
  }
}
